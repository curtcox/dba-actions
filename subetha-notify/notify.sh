#!/usr/bin/env bash
# Publish a JSON envelope to SubEtha with the job's workload credential (setup-dba). SubEtha
# checks the credential's subetha:publish grant for the topic and charges the linked account.
# Writes message-id and microdollars outputs and a job summary.
set -euo pipefail

topic="${INPUT_TOPIC:-}"
[[ "$topic" =~ ^@[a-z0-9]([a-z0-9-]{0,37}[a-z0-9])?/[A-Za-z0-9_-]{1,64}$ ]] || { echo "::error::topic must look like @me/builds or @handle/name"; exit 1; }
message="${INPUT_MESSAGE:-}"
[[ -n "$message" ]] || { echo "::error::message is required"; exit 1; }
(( ${#message} <= 4096 )) || { echo "::error::message must be 4 KiB or less"; exit 1; }
priority="${INPUT_PRIORITY:-}"
[[ -z "$priority" || "$priority" =~ ^([1-5]|min|low|default|high|max|urgent)$ ]] || { echo "::error::priority must be 1–5 or min, low, default, high, max"; exit 1; }
click="${INPUT_CLICK:-}"
if [[ -z "$click" && -n "${GITHUB_RUN_ID:-}" ]]; then click="${GITHUB_SERVER_URL:-https://github.com}/${GITHUB_REPOSITORY:-}/actions/runs/$GITHUB_RUN_ID"; fi
[[ -z "$click" || "$click" =~ ^https:// ]] || { echo "::error::click must be an https URL"; exit 1; }
markdown="${INPUT_MARKDOWN:-false}"; dry="${INPUT_DRY_RUN:-false}"
[[ "$markdown" == "true" || "$markdown" == "false" ]] || { echo "::error::markdown must be true or false"; exit 1; }
[[ "$dry" == "true" || "$dry" == "false" ]] || { echo "::error::dry-run must be true or false"; exit 1; }
subetha="${SUBETHA_ORIGIN:-https://subetha.us}"; subetha="${subetha%/}"
command -v dba > /dev/null || { echo "::error::No dba CLI: run curtcox/dba-actions/setup-dba first"; exit 1; }
key="${INPUT_IDEMPOTENCY_KEY:-}"
[[ -n "$key" ]] || key="gha-${GITHUB_REPOSITORY_ID:-repo}-${GITHUB_RUN_ID:-0}-${GITHUB_RUN_ATTEMPT:-1}-${GITHUB_JOB:-job}-${topic//[^A-Za-z0-9_-]/_}"
[[ "$key" =~ ^[A-Za-z0-9._:-]{1,200}$ ]] || { echo "::error::idempotency-key may hold only letters, numbers and . _ : -"; exit 1; }

js() { node -e "$1" "${@:2}"; }
body="$(js '
const [topic, message, title, priority, tags, click, markdown] = process.argv.slice(1);
const e = { topic, message };
if (title) e.title = title;
if (priority) e.priority = /^[1-5]$/.test(priority) ? Number(priority) : priority;
const t = tags.split(",").map(s => s.trim()).filter(Boolean); if (t.length) e.tags = t;
if (click) e.click = click;
if (markdown === "true") e.markdown = true;
console.log(JSON.stringify(e));' "$topic" "$message" "${INPUT_TITLE:-}" "$priority" "${INPUT_TAGS:-}" "$click" "$markdown")"
url="$subetha/"; [[ "$dry" == "true" ]] && url="$subetha/?dry_run=1"

headers="$(mktemp)"; trap 'rm -f "$headers"' EXIT
answer="$(dba curl -sS --fail-with-body -D "$headers" -X POST -H 'Content-Type: application/json' -H "Idempotency-Key: $key" --data "$body" "$url")" || { echo "::error::SubEtha refused the publish: $answer"; exit 1; }
cost="$(tr -d '\r' < "$headers" | awk -F': *' 'tolower($1)=="x-cost-micros"{v=$2} END{print v}')"
read -r id micros < <(js 'const a=JSON.parse(process.argv[1]);const m=a.dry_run?a.price_microdollars:Number(process.argv[2]||0);console.log([a.dry_run?"-":(a.id||"-"),m??0].join(" "))' "$answer" "$cost") || { echo "::error::SubEtha answered something unexpected: ${answer:0:300}"; exit 1; }
[[ "$id" == "-" ]] && id=""

{ echo "message-id=$id"; echo "microdollars=$micros"; } >> "$GITHUB_OUTPUT"
cents="$(js 'console.log((Number(process.argv[1])/1e4).toFixed(4))' "$micros")"
{
  echo "### SubEtha"
  echo
  if [[ "$dry" == "true" ]]; then echo "Quoted a publish to \`$topic\`: ${cents}¢ ($micros µ\$). Nothing was delivered."
  else echo "Published to \`$topic\`: message \`$id\`, ${cents}¢."; fi
} >> "$GITHUB_STEP_SUMMARY"
