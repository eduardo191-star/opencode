#!/usr/bin/env bash
# Installs the Bionic (Android) native packages that opencode needs.
#
# Source of truth: the npm registry, under the @eduardo191labs org. The forks
# publish there:
#   @eduardo191labs/opentui-core               (the forked @opentui/core dist)
#   @eduardo191labs/opentui-core-android-<a>   (libopentui.so per arch)
#   @eduardo191labs/watcher                    (forked @parcel/watcher)
#   @eduardo191labs/watcher-android-<arch>     (the addon)
#
# The packages are installed under their upstream names (@opentui/core,
# @opentui/core-android-arm64, ...) because that is what the bundler and the
# runtime resolve. Each tarball is therefore unpacked, renamed back to the
# upstream specifier (including the optionalDependencies of the core package)
# and written into node_modules.
#
# Bun keeps two copies of every package: a top-level entry and the real files in
# node_modules/.bun/<pkg>@<ver>+<hash>/node_modules/<pkg>. The bundler reads the
# store copy, so both are replaced.
set -euo pipefail

ROOT="${GITHUB_WORKSPACE:?}"
PKG_DIR="${RUNNER_TEMP:?}/bionic-pkg"
REGISTRY="${NPM_REGISTRY:-https://registry.npmjs.org/}"
ORG="@eduardo191labs"

rm -rf "$PKG_DIR"
mkdir -p "$PKG_DIR"

# resolve <org-package> -> version from the registry's latest tag, unless the
# caller pinned one through OPENCODE_<NAME>_VERSION.
resolve() {
  local pkg="$1" override="$2"
  if [ -n "$override" ]; then
    printf '%s' "$override"
  else
    npm view "$pkg" version --registry "$REGISTRY"
  fi
}

OPENTUI_VERSION="$(resolve "$ORG/opentui-core" "${OPENCODE_OPENTUI_VERSION:-}")"
WATCHER_VERSION="$(resolve "$ORG/watcher" "${OPENCODE_WATCHER_VERSION:-}")"
echo "opentui $OPENTUI_VERSION, watcher $WATCHER_VERSION"

# install_package <org-spec-with-version> <upstream-name>
install_package() {
  local spec="$1" upstream="$2" tgz unpack replaced dest

  npm pack "$spec" --registry "$REGISTRY" --pack-destination "$PKG_DIR" >/dev/null
  tgz="$(ls -t "$PKG_DIR"/*.tgz | head -1)"

  unpack="$PKG_DIR/unpack-$(python3 -c 'import sys,os;print(os.path.basename(sys.argv[1])[:-4])' "$tgz")"
  rm -rf "$unpack"
  mkdir -p "$unpack"
  tar xzf "$tgz" -C "$unpack"

  # The tarballs carry the org name; the code resolves the upstream one. Map
  # both the package and any @eduardo191labs dependency back.
  python3 - "$unpack/package/package.json" "$upstream" <<'PY'
import json, sys
path, upstream = sys.argv[1], sys.argv[2]
pkg = json.load(open(path))

def map_name(name):
    if name == "@eduardo191labs/opentui-core":
        return "@opentui/core"
    if name.startswith("@eduardo191labs/opentui-"):
        return "@opentui/" + name[len("@eduardo191labs/opentui-"):]
    if name == "@eduardo191labs/watcher":
        return "@parcel/watcher"
    if name.startswith("@eduardo191labs/watcher-"):
        return name[len("@eduardo191labs/"):]
    return name

pkg["name"] = upstream
for field in ("dependencies", "optionalDependencies", "peerDependencies"):
    deps = pkg.get(field)
    if not isinstance(deps, dict):
        continue
    for key in list(deps):
        mapped = map_name(key)
        if mapped != key:
            deps[mapped] = deps.pop(key)
pkg.pop("publishConfig", None)
json.dump(pkg, open(path, "w"), indent=2)
PY

  replaced=0
  dest="$ROOT/node_modules/$upstream"
  rm -rf "$dest"
  mkdir -p "$(dirname "$dest")"
  cp -a "$unpack/package" "$dest"
  replaced=$((replaced + 1))

  for dest in "$ROOT"/node_modules/.bun/*/node_modules/"$upstream"; do
    [ -d "$dest" ] || continue
    rm -rf "$dest"
    cp -a "$unpack/package" "$dest"
    replaced=$((replaced + 1))
  done

  published="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["version"])' "$unpack/package/package.json")"
  echo "  $upstream@$published -> $replaced location(s)"
  rm -f "$tgz"
}

install_package "$ORG/opentui-core@$OPENTUI_VERSION" "@opentui/core"
install_package "$ORG/opentui-core-android-arm64@$OPENTUI_VERSION" "@opentui/core-android-arm64"
install_package "$ORG/watcher@$WATCHER_VERSION" "@parcel/watcher"
install_package "$ORG/watcher-android-arm64@$WATCHER_VERSION" "watcher-android-arm64"

# Prove the paths the runtime looks up really exist.
for p in '@opentui/core' '@opentui/core-android-arm64' 'watcher-android-arm64'; do
  test -d "$ROOT/node_modules/$p" || { echo "::error::missing node_modules/$p"; exit 1; }
done

# The fork's resolver must contain the Bionic branch; upstream does not.
if ! grep -rq "android" "$ROOT/node_modules/@opentui/core" --include=*.js 2>/dev/null; then
  echo "::error::@opentui/core does not look like the fork build (no android references)"
  exit 1
fi

# The addon has to be an aarch64 Bionic image, not a desktop build.
python3 - "$ROOT/node_modules/@opentui/core-android-arm64/libopentui.so" <<'PY'
import struct, sys
path = sys.argv[1]
h = open(path, "rb").read(20)
assert h[:4] == b"\x7fELF", f"{path}: not an ELF"
assert h[4] == 2, f"{path}: not 64-bit"
machine = struct.unpack_from("<H", h, 18)[0]
assert machine == 183, f"{path}: e_machine={machine}, expected aarch64"
print(f"  libopentui.so ok (aarch64): {path}")
PY

echo "bionic packages installed from $REGISTRY"
