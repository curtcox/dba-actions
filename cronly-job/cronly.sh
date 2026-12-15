#!/usr/bin/env bash
# Run, save, pause or resume a cronly job with the job's workload credential (setup-dba).
# cronly checks the credential's grant (cronly:run / cronly:change on job:<name>, and
# action:<name> for save) and charges the linked account. Writes run-id, status and microdollars
# outputs and a job summary.
set -euo pipefail

job="${INPUT_JOB:-}"
[[ "$job" =~ ^[a-z0-9-]{1,64}$ ]] || { echo "::error::job must be 1–64 lowercase letters, numbers or hyphens"; exit 1; }
operation="${INPUT_OPERATION:-run}"
case "$operation" in run|save|pause|resume) ;; *) echo "::error::operation must be run, save, pause or resume"; exit 1 ;; esac
dry="${INPUT_DRY_RUN:-false}"
[[ "$dry" == "true" || "$dry" == "false" ]] || { echo "::error::dry-run must be true or false"; exit 1; }
cronly="${CRONLY_ORIGIN:-https://cronly.org}"; cronly="${cronly%/}"
command -v dba > /dev/null || { echo "::error::No dba CLI: run curtcox/dba-actions/setup-dba first"; exit 1; }
key="${INPUT_IDEMPOTENCY_KEY:-}"
[[ -n "$key" ]] || key="gha-${GITHUB_REPOSITORY_ID:-repo}-${GITHUB_RUN_ID:-0}-${GITHUB_RUN_ATTEMPT:-1}-${GITHUB_JOB:-job}-$job"
[[ "$key" =~ ^[A-Za-z0-9._:-]{1,200}$ ]] || { echo "::error::idempotency-key may hold only letters, numbers and . _ : -"; exit 1; }

# Build bodies and read answers with node (always on GitHub runners), never by string pasting.
js() { node -e "$1" "${@:2}"; }

case "$operation" in
  run)
    input="${INPUT_INPUT:-}"; [[ -n "$input" ]] || input='{}'
    body="$(js 'const v=JSON.parse(process.argv[1]||"{}");if(!v||typeof v!=="object"||Array.isArray(v)||!Object.values(v).every(x=>typeof x==="string")){console.error("input must be a JSON object of strings");process.exit(1)}console.log(JSON.stringify({input:v}))' "$input")" || { echo "::error::input must be a JSON object of strings"; exit 1; }
    method=POST; path="/api/jobs/$job/run" ;;
  save)
    [[ "${INPUT_ACTION:-}" =~ ^[a-z0-9-]{1,64}$ ]] || { echo "::error::save needs action, a cronly action name"; exit 1; }
    body="$(js 'console.log(JSON.stringify({action:process.argv[1],cron:process.argv[2]||null}))' "$INPUT_ACTION" "${INPUT_CRON:-}")"
    method=PUT; path="/api/jobs/$job" ;;
  pause|resume)
    body='{}'; method=POST; path="/api/jobs/$job/$operation" ;;
esac
url="$cronly$path"; [[ "$dry" == "true" ]] && url="$url?dry_run=1"

answer="$(dba curl -sS --fail-with-body -X "$method" -H 'Content-Type: application/json' -H "Idempotency-Key: $key" --data "$body" "$url")" || { echo "::error::cronly refused the $operation: $answer"; exit 1; }
read -r run_id status micros < <(js 'const a=JSON.parse(process.argv[1]);const r=a.run||{};const dup=a.duplicate?"duplicate":"";const m=a.quote_microdollars??r.reserved_microdollars??a.cost_microdollars??0;console.log([r.id||a.id&&a.duplicate&&a.id||"-",dup||r.status||"-",m].join(" "))' "$answer") || { echo "::error::cronly answered something unexpected: ${answer:0:300}"; exit 1; }
[[ "$run_id" == "-" ]] && run_id=""; [[ "$status" == "-" ]] && status=""

{ echo "run-id=$run_id"; echo "status=$status"; echo "microdollars=$micros"; } >> "$GITHUB_OUTPUT"
cents="$(js 'console.log((Number(process.argv[1])/1e4).toFixed(4))' "$micros")"
{
  echo "### cronly"
  echo
  if [[ "$dry" == "true" ]]; then echo "Quoted \`$operation\` of job \`$job\`: ${cents}¢ ($micros µ\$). Nothing ran or changed."
  else
    case "$operation" in
      run) echo "Started job \`$job\`: run \`$run_id\` ($status), ${cents}¢ reserved." ;;
      save) echo "Saved job \`$job\` (action \`$INPUT_ACTION\`, schedule \`${INPUT_CRON:-none}\`): ${cents}¢." ;;
      pause) echo "Paused job \`$job\`: ${cents}¢." ;;
      resume) echo "Resumed job \`$job\`: ${cents}¢." ;;
    esac
  fi
} >> "$GITHUB_STEP_SUMMARY"
