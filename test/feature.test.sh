#!/usr/bin/env bash
# The dev container feature's install.sh against a local stand-in for the DBA repository.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
fail() { echo "FAIL: $*"; exit 1; }
repo="$work/repo"
mkdir -p "$repo/packages/cli" "$repo/packages/verify" "$repo/other"
cat > "$repo/packages/cli/dba.js" <<'JS'
import verify from '@devicebasedauth/verify';
console.log(`dba stub ${verify} ${process.argv.slice(2).join(' ')}`);
JS
echo '{"name":"@devicebasedauth/verify","type":"module","main":"index.js"}' > "$repo/packages/verify/package.json"
echo 'export default "verify-ok";' > "$repo/packages/verify/index.js"
echo secret > "$repo/other/not-installed"
git -C "$repo" init -q && git -C "$repo" add . && git -C "$repo" -c user.name=t -c user.email=t@t commit -qm init
git -C "$repo" config uploadpack.allowFilter true
git -C "$repo" config uploadpack.allowAnySHA1InWant true
sha="$(git -C "$repo" rev-parse HEAD)"
run() { env DBA_FEATURE_PREFIX="$work/prefix" DBA_FEATURE_REPO="file://$repo" "$@" bash "$here/../features/src/dba/install.sh"; }

run DBAREF="$sha" > "$work/log" 2>&1 || fail "install: $(cat "$work/log")"
grep -q "dba installed from devicebasedauth.org@${sha:0:12}" "$work/log" || fail "install message"
[[ "$("$work/prefix/bin/dba" status)" == "dba stub verify-ok status" ]] || fail "dba does not run"
[[ ! -e "$work/prefix/share/dba-cli/other" ]] || fail "installed more than packages/cli and packages/verify"
[[ ! -e "$work/prefix/share/dba-cli/.git" ]] || fail "left the checkout's .git"
run DBAREF=main > "$work/log" 2>&1 && fail "accepted a branch name as dbaRef"
grep -q 'full commit SHA' "$work/log" || fail "bad ref message"
python3 -c 'import json,sys; f=json.load(open(sys.argv[1])); assert f["id"]=="dba" and f["containerEnv"]["DBA_KEY_STORE"]=="file"' "$here/../features/src/dba/devcontainer-feature.json" || fail "feature metadata"
echo "feature install.sh: all checks passed"
