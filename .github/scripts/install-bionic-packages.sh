#!/usr/bin/env bash
# Installs the Bionic (Android) packages that are not on npm, from the forks'
# releases, into node_modules with their real scoped paths.
#
# Why a directory overwrite instead of `bun add`:
#   - the tarballs are built by the forks and published as release assets, not
#     to the npm registry, so there is no specifier to resolve;
#   - the bundler reads node_modules/@opentui/core and the runtime resolves
#     node_modules/@opentui/core-android-arm64, both by exact path.
#
# @opentui/core itself has to be replaced, not just its asset package: the npm
# build's asset resolver has no "android" case and throws
# "Unsupported OpenTUI Node asset target: android-arm64" from the TUI. The fork
# adds the Bionic branch, and the folder also carries the android variant in
# optionalDependencies.
set -euo pipefail

ROOT="${GITHUB_WORKSPACE:?}"
PKG_DIR="${RUNNER_TEMP:?}/bionic-pkg"
rm -rf "$PKG_DIR"
mkdir -p "$PKG_DIR"

# Copy a packed tarball into node_modules under the name in its package.json.
install_tarball() {
  local tgz="$1" unpack name dest replaced
  unpack="$PKG_DIR/unpack-$(basename "$tgz" .tgz)"
  rm -rf "$unpack"
  mkdir -p "$unpack"
  tar xzf "$tgz" -C "$unpack"

  name="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["name"])' "$unpack/package/package.json")"

  # Bun keeps two copies: a top-level entry and the real files in
  # node_modules/.bun/<pkg>@<ver>+<hash>/node_modules/<pkg>. The bundler reads
  # the store copy, so replacing only the top-level path changes nothing in the
  # output binary.
  replaced=0
  dest="$ROOT/node_modules/$name"
  rm -rf "$dest"
  mkdir -p "$(dirname "$dest")"
  cp -a "$unpack/package" "$dest"
  replaced=$((replaced + 1))

  for dest in "$ROOT"/node_modules/.bun/*/node_modules/"$name"; do
    [ -d "$dest" ] || continue
    rm -rf "$dest"
    cp -a "$unpack/package" "$dest"
    replaced=$((replaced + 1))
  done

  echo "  $name -> $replaced location(s)"
}

download() {
  local repo="$1" pattern="$2"
  # --clobber: two patterns can match the same asset (opentui-core-* matches the
  # android tarball too), and gh refuses to overwrite without it.
  gh release download "$TAG" --repo "$repo" --pattern "$pattern" --clobber --dir "$PKG_DIR"
}

# Any recent android release works: the tag only decides which build is used,
# and the binary and the native packages are always built from the same commit
# line.
TAG=""
if [ -z "${OPENCODE_ANDROID_TAG:-}" ]; then
  TAG="$(gh release list --repo eduardo191-star/opentui --limit 50 --json tagName \
    --jq '[.[].tagName | select(startswith("android-"))] | sort | last')"
fi
[ -n "$TAG" ] || { echo "::error::no android release in the opentui fork"; exit 1; }
echo "opentui release: $TAG"

download eduardo191-star/opentui 'opentui-core*.tgz'
for tgz in "$PKG_DIR"/opentui-core*.tgz; do
  install_tarball "$tgz"
done

# @parcel/watcher's index.js falls back to the unscoped "watcher-android-<arch>"
# package on Android (there is no @parcel/watcher-android-arm64 on npm, and the
# scope cannot be published to from a fork).
WATCHER_TAG="$(gh release list --repo eduardo191-star/watcher --limit 50 --json tagName \
  --jq '[.[].tagName | select(startswith("android-"))] | sort | last')"
[ -n "$WATCHER_TAG" ] || { echo "::error::no android release in the watcher fork"; exit 1; }
gh release download "$WATCHER_TAG" --repo eduardo191-star/watcher \
  --pattern 'watcher-android-arm64-*.tgz' --dir "$PKG_DIR"
rm -rf "$PKG_DIR/watcher"
mkdir -p "$PKG_DIR/watcher"
tar xzf "$PKG_DIR"/watcher-android-arm64-*.tgz -C "$PKG_DIR/watcher"
WATCHER_NAME="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["name"])' "$PKG_DIR/watcher/package/package.json")"
rm -rf "$ROOT/node_modules/$WATCHER_NAME"
mkdir -p "$ROOT/node_modules/$WATCHER_NAME"
cp -a "$PKG_DIR/watcher/package" "$ROOT/node_modules/$WATCHER_NAME"
echo "  $WATCHER_NAME -> node_modules/$WATCHER_NAME"

# Prove the three paths the runtime looks up really exist.
for p in '@opentui/core' '@opentui/core-android-arm64' 'watcher-android-arm64'; do
  test -d "$ROOT/node_modules/$p" || { echo "::error::missing node_modules/$p"; exit 1; }
done

# The fork's resolver must contain the Bionic branch; the npm build does not.
if ! grep -rq "android" "$ROOT/node_modules/@opentui/core" --include=*.js 2>/dev/null; then
  echo "::error::@opentui/core does not look like the fork build (no android references)"
  exit 1
fi
echo "bionic packages installed"
