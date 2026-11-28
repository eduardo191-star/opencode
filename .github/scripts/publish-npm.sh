#!/usr/bin/env bash
# Publishes the Android/Bionic opencode binary to the @eduardo191labs npm org.
#
# The package is `@eduardo191labs/opencode-android-arm64` and it is a real
# installable CLI, not just an artifact:
#
#   bin/opencode            the compiled aarch64 Bionic binary
#   package.json            "bin": { "opencode": "bin/opencode" }, os/cpu set
#
# so `npm i -g @eduardo191labs/opencode-android-arm64` gives a working
# `opencode` on Termux without any wrapper or musl shim.
#
# Requires NODE_AUTH_TOKEN (the org token) in the environment.

set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
BIN="${1:-$ROOT/dist/android-arm64/cli-android-arm64/bin/opencode}"
STAGE="$ROOT/artifacts/npm"
REGISTRY="${NPM_REGISTRY:-https://registry.npmjs.org/}"

: "${NODE_AUTH_TOKEN:=${NPM_TOKEN:-}}"
: "${NODE_AUTH_TOKEN:?NODE_AUTH_TOKEN (or NPM_TOKEN) is required to publish}"
test -f "$BIN" || { echo "error: binary not found at $BIN" >&2; exit 1; }

version="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["version"])' "$ROOT/packages/cli/package.json")"
target="@eduardo191labs/opencode-android-arm64"

# Re-running the workflow for the same commit must not fail with E403.
if npm view "$target@$version" version --registry "$REGISTRY" >/dev/null 2>&1; then
  echo "already published $target@$version, skipping"
  exit 0
fi

rm -rf "$STAGE"
mkdir -p "$STAGE/package/bin"

cp "$BIN" "$STAGE/package/bin/opencode"
chmod 755 "$STAGE/package/bin/opencode"

cat > "$STAGE/package/package.json" <<JSON
{
  "name": "$target",
  "version": "$version",
  "description": "opencode for Termux (aarch64 Bionic), built with the NDK",
  "license": "MIT",
  "repository": {
    "type": "git",
    "url": "git+https://github.com/eduardo191-star/opencode.git"
  },
  "bin": {
    "opencode": "bin/opencode"
  },
  "os": [
    "android"
  ],
  "cpu": [
    "arm64"
  ],
  "publishConfig": {
    "access": "public"
  }
}
JSON

cat > "$STAGE/package/README.md" <<MD
# $target

opencode $version compiled for aarch64 Android (Bionic), the ABI Termux uses.

\`\`\`sh
npm i -g $target
opencode
\`\`\`

Built with Bun's \`bun-linux-aarch64-android\` target and the Android NDK; the
binary needs only the Bionic system libraries Termux already ships.
MD

( cd "$STAGE/package" && npm pack --pack-destination "$STAGE" >/dev/null )

echo "publishing $target@$version"
npm publish "$STAGE"/*.tgz --registry "$REGISTRY" --access public
echo "→ published $target@$version to $REGISTRY"
