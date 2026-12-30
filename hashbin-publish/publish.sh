#!/usr/bin/env bash
# Publish a file to HashBin with the job's workload credential (setup-dba), then ask
# devicebasedauth.org for a github.actions provenance statement for its SHA-256 (the source comes
# from the credential's verified GitHub claims; the job names none) and attach it on HashBin.
# Writes cid, url (the content page), raw-url (the bytes) and provenance outputs and a job summary.
set -euo pipefail

file="${INPUT_PATH:-}"
[[ -n "$file" && -f "$file" ]] || { echo "::error::path must name a file"; exit 1; }
if ! [[ "${INPUT_RETENTION:-}" =~ ^[0-9]{1,3}$ ]] || (( INPUT_RETENTION < 1 || INPUT_RETENTION > 120 )); then echo "::error::retention-months must be 1–120"; exit 1; fi
[[ "${INPUT_CONTENT_TYPE:-}" =~ ^[A-Za-z0-9!#$\&^_.+-]+/[A-Za-z0-9!#$\&^_.+-]+$ ]] || { echo "::error::content-type must be a media type"; exit 1; }
hashbin="${HASHBIN_ORIGIN:-https://hashbin.org}"; hashbin="${hashbin%/}"
dba_origin="${DBA_ORIGIN:-https://devicebasedauth.org}"; dba_origin="${dba_origin%/}"
command -v dba > /dev/null || { echo "::error::No dba CLI: run curtcox/dba-actions/setup-dba first"; exit 1; }

field() { node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{const v=JSON.parse(s)[process.argv[1]];if(typeof v!=="string"||!v){console.error(s.slice(0,300));process.exit(1)}console.log(v)})' "$1"; }

answer="$(dba curl -sS --fail-with-body -X POST -H "Content-Type: $INPUT_CONTENT_TYPE" --data-binary "@$file" "$hashbin/api/content?retention_months=$INPUT_RETENTION")" || { echo "::error::HashBin refused the upload: $answer"; exit 1; }
cid="$(field cid <<< "$answer")"
# The content page. HashBin serves no content at /<cid>: that redirects to its home page.
url="$hashbin/info/$cid"
# The bytes are on a domain of their own (256t.us in production), which HashBin names in its answer.
raw_url="$(field url <<< "$answer" 2>/dev/null)" || raw_url=""
size="$(wc -c < "$file" | tr -d ' ')"
jti=""; how=""

if [[ "${INPUT_PROVENANCE:-true}" == "true" ]]; then
  if (( size <= 64 )); then
    how="none: content of 64 bytes or less is held in its own id, not stored"
  else
    sha="$( (sha256sum "$file" 2>/dev/null || shasum -a 256 "$file") | cut -d' ' -f1)"
    # HashBin's devicebasedauth.org audience is hashbin.org wherever it runs.
    request="$(node -e 'console.log(JSON.stringify({site:"hashbin.org",content:{sha256:process.argv[1],size:Number(process.argv[2]),media_type:process.argv[3].toLowerCase()}}))' "$sha" "$size" "$INPUT_CONTENT_TYPE")"
    signed="$(dba curl -sS --fail-with-body -X POST -H 'Content-Type: application/json' --data "$request" "$dba_origin/api/v1/provenance")" || { echo "::error::devicebasedauth.org refused the provenance statement: $signed"; exit 1; }
    statement="$(field statement <<< "$signed")"
    attached="$(dba curl -sS --fail-with-body -X POST -H 'Content-Type: application/json' --data "{\"statement\":\"$statement\"}" "$hashbin/api/content/$cid/provenance")" || { echo "::error::HashBin refused the provenance statement: $attached"; exit 1; }
    jti="$(field jti <<< "$attached")"
    how="statement \`$jti\`: built by this GitHub Actions run, proved by its workload credential"
  fi
fi

{ echo "cid=$cid"; echo "url=$url"; echo "raw-url=$raw_url"; echo "provenance=$jti"; } >> "$GITHUB_OUTPUT"
{
  echo "### HashBin"
  echo
  echo "Published \`$file\` ($size bytes, $INPUT_RETENTION months) at $url"
  if [[ -n "$how" ]]; then echo; echo "Provenance: $how."; fi
} >> "$GITHUB_STEP_SUMMARY"
