#!/usr/bin/env bash
# cronly-job/cronly.sh against a stub dba: each operation's call, outputs, summary and checks.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin"
cat > "$work/bin/dba" <<STUB
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$work/calls"
url="\${@: -1}"
[[ -f "$work/refuse" ]] && { echo '{"error":"Insufficient balance","code":"insufficient_balance"}'; exit 22; }
case "\$url" in
  *dry_run=1) echo '{"quote_microdollars":1234,"cost_microdollars":0}' ;;
  */run) echo '{"run":{"id":"acct:nightly:manual:k1","job":"nightly","status":"queued","reserved_microdollars":2500}}' ;;
  *) echo '{"cost_microdollars":100,"balance_microdollars":99900}' ;;
esac
STUB
chmod +x "$work/bin/dba"
run() { env PATH="$work/bin:$PATH" GITHUB_OUTPUT="$work/out" GITHUB_STEP_SUMMARY="$work/summary" GITHUB_REPOSITORY_ID=77 GITHUB_RUN_ID=9 GITHUB_RUN_ATTEMPT=2 GITHUB_JOB=build CRONLY_ORIGIN=https://cronly.org/ INPUT_JOB=nightly "$@" bash "$here/../cronly-job/cronly.sh"; }
fail() { echo "FAIL: $*"; exit 1; }
fresh() { : > "$work/out"; : > "$work/summary"; : > "$work/calls"; }

fresh
run INPUT_INPUT='{"sha":"abc123"}' > "$work/log" 2>&1 || fail "run: $(cat "$work/log")"
grep -qF -- '-X POST -H Content-Type: application/json -H Idempotency-Key: gha-77-9-2-build-nightly --data {"input":{"sha":"abc123"}} https://cronly.org/api/jobs/nightly/run' "$work/calls" || fail "run call: $(cat "$work/calls")"
grep -qx 'run-id=acct:nightly:manual:k1' "$work/out" || fail "run-id output: $(cat "$work/out")"
grep -qx 'status=queued' "$work/out" || fail "status output"
grep -qx 'microdollars=2500' "$work/out" || fail "microdollars output"
grep -qF "run \`acct:nightly:manual:k1\` (queued), 0.2500¢ reserved" "$work/summary" || fail "summary: $(cat "$work/summary")"

fresh
run > "$work/log" 2>&1 || fail "run without input: $(cat "$work/log")"
grep -qF -- '--data {"input":{}}' "$work/calls" || fail "empty input: $(cat "$work/calls")"

fresh
run INPUT_DRY_RUN=true > "$work/log" 2>&1 || fail "dry run"
grep -q 'https://cronly.org/api/jobs/nightly/run?dry_run=1$' "$work/calls" || fail "dry-run url: $(cat "$work/calls")"
grep -qx 'microdollars=1234' "$work/out" || fail "quote output"
grep -qx 'run-id=' "$work/out" || fail "dry run has no run id"
grep -q 'Nothing ran or changed' "$work/summary" || fail "dry-run summary"

fresh
run INPUT_OPERATION=save INPUT_ACTION=ping INPUT_CRON='0 3 * * *' INPUT_IDEMPOTENCY_KEY=k-1 > "$work/log" 2>&1 || fail "save: $(cat "$work/log")"
grep -qF -- '-X PUT -H Content-Type: application/json -H Idempotency-Key: k-1 --data {"action":"ping","cron":"0 3 * * *"} https://cronly.org/api/jobs/nightly' "$work/calls" || fail "save call: $(cat "$work/calls")"
grep -qx 'microdollars=100' "$work/out" || fail "save cost"

fresh
run INPUT_OPERATION=save INPUT_ACTION=ping > "$work/log" 2>&1 || fail "save without schedule"
grep -qF -- '{"action":"ping","cron":null}' "$work/calls" || fail "null cron: $(cat "$work/calls")"

for op in pause resume; do
  fresh
  run INPUT_OPERATION=$op > "$work/log" 2>&1 || fail "$op"
  grep -q "https://cronly.org/api/jobs/nightly/$op\$" "$work/calls" || fail "$op call: $(cat "$work/calls")"
done
grep -q 'Resumed job' "$work/summary" || fail "resume summary"

touch "$work/refuse"
run > "$work/log" 2>&1 && fail "ignored a refusal"
grep -q 'insufficient_balance' "$work/log" || fail "refusal not shown"
rm "$work/refuse"; : > "$work/calls"
run INPUT_JOB=Nightly > "$work/log" 2>&1 && fail "accepted an uppercase job"
run INPUT_JOB='a/b' > "$work/log" 2>&1 && fail "accepted a path in the job"
run INPUT_OPERATION=delete > "$work/log" 2>&1 && fail "accepted operation delete"
run INPUT_INPUT='{"n":1}' > "$work/log" 2>&1 && fail "accepted a number input"
run INPUT_INPUT='[]' > "$work/log" 2>&1 && fail "accepted an array input"
run INPUT_OPERATION=save > "$work/log" 2>&1 && fail "saved without an action"
run INPUT_IDEMPOTENCY_KEY='a b' > "$work/log" 2>&1 && fail "accepted a key with a space"
run INPUT_DRY_RUN=yes > "$work/log" 2>&1 && fail "accepted dry-run yes"
[[ ! -s "$work/calls" ]] || fail "called cronly for a refused input: $(cat "$work/calls")"
echo "cronly.sh: all checks passed"
