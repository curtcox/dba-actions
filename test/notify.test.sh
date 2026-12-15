#!/usr/bin/env bash
# subetha-notify/notify.sh against a stub dba: the envelope, outputs, summary and checks.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin"
cat > "$work/bin/dba" <<STUB
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$work/calls"
url="\${@: -1}"; headers=""
while (( \$# )); do [[ "\$1" == "-D" ]] && headers="\$2"; shift; done
[[ -f "$work/refuse" ]] && { echo '{"error":"forbidden","message":"no grant"}'; exit 22; }
case "\$url" in
  *dry_run=1) printf 'HTTP/2 200\r\nx-cost-micros: 600\r\n\r\n' > "\$headers"; echo '{"dry_run":true,"operation":"publish","price_microdollars":600,"plan":[]}' ;;
  *) printf 'HTTP/2 200\r\nX-Cost-Micros: 650\r\nx-message-id: 01JMSG\r\n\r\n' > "\$headers"; echo '{"id":"01JMSG","topic":"@me/builds"}' ;;
esac
STUB
chmod +x "$work/bin/dba"
run() { env PATH="$work/bin:$PATH" GITHUB_OUTPUT="$work/out" GITHUB_STEP_SUMMARY="$work/summary" GITHUB_SERVER_URL=https://github.com GITHUB_REPOSITORY=sample-org/site GITHUB_REPOSITORY_ID=77 GITHUB_RUN_ID=9 GITHUB_RUN_ATTEMPT=1 GITHUB_JOB=build SUBETHA_ORIGIN=https://subetha.us/ INPUT_TOPIC=@me/builds INPUT_MESSAGE='Build 42 passed' "$@" bash "$here/../subetha-notify/notify.sh"; }
fail() { echo "FAIL: $*"; exit 1; }
fresh() { : > "$work/out"; : > "$work/summary"; : > "$work/calls"; }

fresh
run INPUT_TITLE='site: main' INPUT_PRIORITY=4 INPUT_TAGS='white_check_mark, ci' INPUT_MARKDOWN=true > "$work/log" 2>&1 || fail "publish: $(cat "$work/log")"
grep -qF -- '-H Idempotency-Key: gha-77-9-1-build-_me_builds' "$work/calls" || fail "idempotency key: $(cat "$work/calls")"
grep -qF -- '--data {"topic":"@me/builds","message":"Build 42 passed","title":"site: main","priority":4,"tags":["white_check_mark","ci"],"click":"https://github.com/sample-org/site/actions/runs/9","markdown":true} https://subetha.us/' "$work/calls" || fail "envelope: $(cat "$work/calls")"
grep -qx 'message-id=01JMSG' "$work/out" || fail "message-id output: $(cat "$work/out")"
grep -qx 'microdollars=650' "$work/out" || fail "cost output: $(cat "$work/out")"
grep -qF "message \`01JMSG\`, 0.0650¢" "$work/summary" || fail "summary: $(cat "$work/summary")"

fresh
run INPUT_PRIORITY=high INPUT_CLICK=https://example.com/x > "$work/log" 2>&1 || fail "named priority"
grep -qF '"priority":"high"' "$work/calls" || fail "named priority: $(cat "$work/calls")"
grep -qF '"click":"https://example.com/x"' "$work/calls" || fail "click"

fresh
run INPUT_DRY_RUN=true > "$work/log" 2>&1 || fail "dry run: $(cat "$work/log")"
grep -q 'https://subetha.us/?dry_run=1$' "$work/calls" || fail "dry-run url"
grep -qx 'message-id=' "$work/out" || fail "dry-run message id"
grep -qx 'microdollars=600' "$work/out" || fail "dry-run price"

touch "$work/refuse"
run > "$work/log" 2>&1 && fail "ignored a refusal"
grep -q 'no grant' "$work/log" || fail "refusal not shown"
rm "$work/refuse"; : > "$work/calls"
run INPUT_TOPIC=builds > "$work/log" 2>&1 && fail "accepted a topic without a handle"
run INPUT_TOPIC='@me/a/b' > "$work/log" 2>&1 && fail "accepted a nested topic"
run INPUT_MESSAGE= > "$work/log" 2>&1 && fail "accepted an empty message"
run INPUT_MESSAGE="$(head -c 5000 /dev/zero | tr '\0' x)" > "$work/log" 2>&1 && fail "accepted a 5000-byte message"
run INPUT_PRIORITY=9 > "$work/log" 2>&1 && fail "accepted priority 9"
run INPUT_CLICK=http://example.com > "$work/log" 2>&1 && fail "accepted an http click"
run INPUT_MARKDOWN=yes > "$work/log" 2>&1 && fail "accepted markdown yes"
[[ ! -s "$work/calls" ]] || fail "called SubEtha for a refused input: $(cat "$work/calls")"
echo "notify.sh: all checks passed"
