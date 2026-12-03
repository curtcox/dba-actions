#!/usr/bin/env bash
# Dev container feature: install the dba CLI from a pinned devicebasedauth.org commit
# (packages/cli and the zero-dependency packages/verify), as setup-dba does on a runner.
# Codespaces have no OIDC token for DBA, so the container is enrolled as a device instead
# (`dba enroll ... --lifetime 86400`); DBA_KEY_STORE=file keeps the key in a 0600 file in the
# container, gone when the container is deleted.
set -euo pipefail

ref="${DBAREF:-342b0f5c5feff68346a7e1db7dc9f5d2dbf60652}"
[[ "$ref" =~ ^[0-9a-f]{40}$ ]] || { echo "dba feature: dbaRef must be a full commit SHA" >&2; exit 1; }
prefix="${DBA_FEATURE_PREFIX:-/usr/local}"
repo="${DBA_FEATURE_REPO:-https://github.com/curtcox/device-based-auth.git}"
command -v git > /dev/null || { echo "dba feature: needs git (add ghcr.io/devcontainers/features/git)" >&2; exit 1; }
command -v node > /dev/null || { echo "dba feature: needs Node 22+ (add ghcr.io/devcontainers/features/node)" >&2; exit 1; }
major="$(node -p 'process.versions.node.split(".")[0]')"
(( major >= 22 )) || { echo "dba feature: needs Node 22+, found $(node --version)" >&2; exit 1; }

src="$prefix/share/dba-cli"
rm -rf "$src"
mkdir -p "$src" "$prefix/bin"
git init -q "$src"
git -C "$src" remote add origin "$repo"
git -C "$src" sparse-checkout set packages/cli packages/verify
git -C "$src" fetch -q --depth 1 --filter=blob:none origin "$ref"
git -C "$src" checkout -q FETCH_HEAD
rm -rf "$src/.git"

mkdir -p "$src/packages/cli/node_modules/@devicebasedauth"
ln -sfn "$src/packages/verify" "$src/packages/cli/node_modules/@devicebasedauth/verify"
printf '#!/usr/bin/env bash\nexec node "%s/packages/cli/dba.js" "$@"\n' "$src" > "$prefix/bin/dba"
chmod 755 "$prefix/bin/dba"
"$prefix/bin/dba" --help > /dev/null
echo "dba installed from devicebasedauth.org@${ref:0:12}"
