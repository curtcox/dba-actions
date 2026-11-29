#!/usr/bin/env bash
# Exchange this job's OIDC token under a trust policy: a workload credential bound to a key made
# here (kept in $DBA_HOME for later `dba curl` / `dba token` steps), or with bearer, a five-minute
# token for one site. Writes a job summary with what was issued and what it cost.
set -euo pipefail

[[ "${INPUT_POLICY:-}" =~ ^wtp_[0-9A-Z]{16}$ ]] || { echo "::error::policy must be a trust policy id (wtp_…)"; exit 1; }
[[ -n "${ACTIONS_ID_TOKEN_REQUEST_URL:-}" ]] || { echo "::error::No OIDC token: add 'permissions: id-token: write' to the job"; exit 1; }

args=(workload token --policy "$INPUT_POLICY" --source github)
notes="$(mktemp)"
trap 'rm -f "$notes"' EXIT

claims() { node -e 'const p=JSON.parse(Buffer.from(process.argv[1].split(".")[1],"base64url"));console.log([p.cid??"",p.exp,(p.aud||[]).join(", ")].join("\t"))' "$1"; }

if [[ "${INPUT_BEARER:-false}" == "true" ]]; then
  args+=(--bearer)
  [[ -n "${INPUT_AUDIENCE:-}" ]] && args+=(--audience "$INPUT_AUDIENCE")
  token="$(dba "${args[@]}" 2> "$notes")" || { cat "$notes" >&2; exit 1; }
  echo "::add-mask::$token"
  IFS=$'\t' read -r _cid exp aud < <(claims "$token")
  { echo "token=$token"; echo "expires_at=$exp"; echo "cid="; } >> "$GITHUB_OUTPUT"
  kind="bearer token"
else
  [[ -z "${INPUT_AUDIENCE:-}" ]] || { echo "::error::audience goes with bearer: true"; exit 1; }
  [[ -n "${INPUT_LIFETIME:-}" ]] && args+=(--lifetime "$INPUT_LIFETIME")
  credential="$(dba "${args[@]}" --print 2> "$notes")" || { cat "$notes" >&2; exit 1; }
  IFS=$'\t' read -r cid exp aud < <(claims "$credential")
  { echo "cid=$cid"; echo "expires_at=$exp"; echo "token="; } >> "$GITHUB_OUTPUT"
  kind="workload credential $cid"
fi
cat "$notes" >&2

{
  echo "### devicebasedauth.org"
  echo
  echo "Issued a $kind for **$aud** under trust policy \`$INPUT_POLICY\`, valid until $(date -u -d "@$exp" '+%Y-%m-%d %H:%M:%S UTC' 2>/dev/null || echo "$exp")."
  echo
  grep -E 'cost [0-9]+ µ\$' "$notes" | sed 's/^/> /' || true
} >> "$GITHUB_STEP_SUMMARY"
