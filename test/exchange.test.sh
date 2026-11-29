#!/usr/bin/env bash
# exchange.sh against a stub dba: outputs, masking, the job summary and input checks.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin"
b64() { printf '%s' "$1" | base64 | tr '+/' '-_' | tr -d '=\n'; }
cred="$(b64 '{"typ":"dba-device+jwt"}').$(b64 '{"cid":"crd_TEST00000001","exp":1800000000,"aud":["hashbin.org"]}').sig"
bearer="$(b64 '{"typ":"dba-access+jwt"}').$(b64 '{"cid":"crd_TEST00000002","exp":1800000300,"aud":["subetha.us"]}').sig"
cat > "$work/bin/dba" <<STUB
#!/usr/bin/env bash
echo "\$*" >> "$work/calls"
echo "Workload credential saved (cost 100 µ\$, charged to the policy owner)." >&2
if [[ " \$* " == *" --bearer "* ]]; then echo "$bearer"; else echo "$cred"; fi
STUB
chmod +x "$work/bin/dba"
run() { env PATH="$work/bin:$PATH" GITHUB_OUTPUT="$work/out" GITHUB_STEP_SUMMARY="$work/summary" ACTIONS_ID_TOKEN_REQUEST_URL=https://x "$@" bash "$here/../setup-dba/exchange.sh"; }
fail() { echo "FAIL: $*"; exit 1; }

: > "$work/out"; : > "$work/summary"
run INPUT_POLICY=wtp_0123456789ABCDEF INPUT_LIFETIME=600 > "$work/log" 2>&1 || fail "credential exchange: $(cat "$work/log")"
grep -qx 'cid=crd_TEST00000001' "$work/out" || fail "cid output"
grep -qx 'expires_at=1800000000' "$work/out" || fail "expires_at output"
grep -q -- '--policy wtp_0123456789ABCDEF --source github --lifetime 600 --print' "$work/calls" || fail "dba arguments: $(cat "$work/calls")"
grep -q 'workload credential crd_TEST00000001 for \*\*hashbin.org\*\*' "$work/summary" || fail "summary: $(cat "$work/summary")"
grep -q 'cost 100 µ\$' "$work/summary" || fail "summary cost"

: > "$work/out"; : > "$work/summary"
run INPUT_POLICY=wtp_0123456789ABCDEF INPUT_BEARER=true INPUT_AUDIENCE=subetha.us > "$work/log" 2>&1 || fail "bearer exchange: $(cat "$work/log")"
grep -qx "token=$bearer" "$work/out" || fail "token output"
grep -qx "::add-mask::$bearer" "$work/log" || fail "token not masked"
grep -q -- '--bearer --audience subetha.us' "$work/calls" || fail "bearer arguments"
grep -q 'bearer token for \*\*subetha.us\*\*' "$work/summary" || fail "bearer summary"

run INPUT_POLICY=nope > "$work/log" 2>&1 && fail "accepted a bad policy id"
grep -q '::error::policy must be' "$work/log" || fail "bad policy message"
run INPUT_POLICY=wtp_0123456789ABCDEF INPUT_AUDIENCE=x > "$work/log" 2>&1 && fail "accepted audience without bearer"
env -u ACTIONS_ID_TOKEN_REQUEST_URL PATH="$work/bin:$PATH" GITHUB_OUTPUT="$work/out" GITHUB_STEP_SUMMARY="$work/summary" INPUT_POLICY=wtp_0123456789ABCDEF bash "$here/../setup-dba/exchange.sh" > "$work/log" 2>&1 && fail "ran without an OIDC token"
grep -q 'id-token: write' "$work/log" || fail "missing permission message"
echo "exchange.sh: all checks passed"
