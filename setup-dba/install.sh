#!/usr/bin/env bash
# Install the dba CLI from a pinned devicebasedauth.org commit (packages/cli and its one
# dependency, the zero-dependency packages/verify) and put `dba` on PATH for later steps.
# Profiles live in $RUNNER_TEMP, which the runner deletes with the job, key included.
set -euo pipefail

: "${DBA_REF:?dba-ref is required}"
[[ "$DBA_REF" =~ ^[0-9a-f]{40}$ ]] || { echo "::error::dba-ref must be a full commit SHA"; exit 1; }
src="$RUNNER_TEMP/dba-cli"
rm -rf "$src"
git init -q "$src"
git -C "$src" remote add origin https://github.com/curtcox/device-based-auth.git
git -C "$src" sparse-checkout set packages/cli packages/verify
git -C "$src" fetch -q --depth 1 --filter=blob:none origin "$DBA_REF"
git -C "$src" checkout -q FETCH_HEAD

mkdir -p "$src/packages/cli/node_modules/@devicebasedauth"
ln -sfn "$src/packages/verify" "$src/packages/cli/node_modules/@devicebasedauth/verify"

bin="$RUNNER_TEMP/dba-bin"
mkdir -p "$bin"
printf '#!/usr/bin/env bash\nexec node "%s/packages/cli/dba.js" "$@"\n' "$src" > "$bin/dba"
chmod +x "$bin/dba"
echo "$bin" >> "$GITHUB_PATH"

home="$RUNNER_TEMP/dba-home"
mkdir -p "$home" && chmod 700 "$home"
# Workload credentials are never renewed (the job exchanges a fresh token instead).
{ echo "DBA_HOME=$home"; echo "DBA_KEY_STORE=file"; echo "DBA_AUTO_RENEW=0"; } >> "$GITHUB_ENV"
"$bin/dba" --help > /dev/null
echo "dba installed from devicebasedauth.org@${DBA_REF:0:12}"
