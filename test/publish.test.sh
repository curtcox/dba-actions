#!/usr/bin/env bash
# hashbin-publish/publish.sh against a stub dba: the three calls, outputs, summary and checks.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin"
cat > "$work/bin/dba" <<STUB
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$work/calls"
url="\${@: -1}"
case "\$url" in
  */api/content\?*) [[ -f "$work/refuse" ]] && { echo '{"error":"insufficient_balance"}'; exit 22; }; [[ -f "$work/no-url" ]] && { echo '{"cid":"AAAAAABPcid0001"}'; exit; }; echo '{"cid":"AAAAAABPcid0001","url":"https://256t.us/AAAAAABPcid0001"}' ;;
  */api/v1/provenance) echo '{"statement":"eyJ0.eyJ1.sig","payload":{}}' ;;
  */provenance) echo '{"jti":"prv_0000000000000001","kind":"github.actions"}' ;;
esac
STUB
chmod +x "$work/bin/dba"
run() { env PATH="$work/bin:$PATH" GITHUB_OUTPUT="$work/out" GITHUB_STEP_SUMMARY="$work/summary" INPUT_CONTENT_TYPE=text/plain INPUT_RETENTION=3 INPUT_PROVENANCE=true HASHBIN_ORIGIN=https://hashbin.org DBA_ORIGIN=https://devicebasedauth.org/ "$@" bash "$here/../hashbin-publish/publish.sh"; }
fail() { echo "FAIL: $*"; exit 1; }

printf 'Build 42 of sample-org/site passed all checks, with plenty of bytes to be stored.\n' > "$work/report.txt"
sha="$( (sha256sum "$work/report.txt" 2>/dev/null || shasum -a 256 "$work/report.txt") | cut -d' ' -f1)"
: > "$work/out"; : > "$work/summary"; : > "$work/calls"
run INPUT_PATH="$work/report.txt" > "$work/log" 2>&1 || fail "publish: $(cat "$work/log")"
grep -q -- "--data-binary @$work/report.txt https://hashbin.org/api/content?retention_months=3" "$work/calls" || fail "upload call: $(cat "$work/calls")"
grep -q "\"sha256\":\"$sha\"" "$work/calls" || fail "provenance request lacks the SHA-256: $(cat "$work/calls")"
grep -q '"site":"hashbin.org"' "$work/calls" || fail "provenance site"
grep -q 'https://devicebasedauth.org/api/v1/provenance$' "$work/calls" || fail "provenance origin: $(cat "$work/calls")"
grep -q '{"statement":"eyJ0.eyJ1.sig"} https://hashbin.org/api/content/AAAAAABPcid0001/provenance' "$work/calls" || fail "attach call: $(cat "$work/calls")"
grep -qx 'cid=AAAAAABPcid0001' "$work/out" || fail "cid output"
grep -qx 'url=https://hashbin.org/info/AAAAAABPcid0001' "$work/out" || fail "url output: $(cat "$work/out")"
grep -qx 'raw-url=https://256t.us/AAAAAABPcid0001' "$work/out" || fail "raw-url output: $(cat "$work/out")"
grep -qx 'provenance=prv_0000000000000001' "$work/out" || fail "provenance output"
grep -qF "statement \`prv_0000000000000001\`" "$work/summary" || fail "summary: $(cat "$work/summary")"
grep -q ' at https://hashbin.org/info/AAAAAABPcid0001$' "$work/summary" || fail "summary link: $(cat "$work/summary")"

: > "$work/out"; : > "$work/calls"
run INPUT_PATH="$work/report.txt" INPUT_PROVENANCE=false > "$work/log" 2>&1 || fail "publish without provenance"
[[ "$(wc -l < "$work/calls")" -eq 1 ]] || fail "provenance asked for when off"
grep -qx 'provenance=' "$work/out" || fail "empty provenance output"

# Another HashBin, with a trailing slash and no raw address in its answer: the page is on that server.
touch "$work/no-url"
: > "$work/out"
run INPUT_PATH="$work/report.txt" INPUT_PROVENANCE=false HASHBIN_ORIGIN=http://localhost:8787/ > "$work/log" 2>&1 || fail "publish to another HashBin"
grep -qx 'url=http://localhost:8787/info/AAAAAABPcid0001' "$work/out" || fail "url output on another HashBin: $(cat "$work/out")"
grep -qx 'raw-url=' "$work/out" || fail "empty raw-url output: $(cat "$work/out")"
rm "$work/no-url"

printf 'tiny' > "$work/tiny.txt"; : > "$work/calls"
run INPUT_PATH="$work/tiny.txt" > "$work/log" 2>&1 || fail "tiny publish"
[[ "$(wc -l < "$work/calls")" -eq 1 ]] || fail "provenance asked for inline content"

touch "$work/refuse"
run INPUT_PATH="$work/report.txt" > "$work/log" 2>&1 && fail "ignored a refused upload"
grep -q 'insufficient_balance' "$work/log" || fail "refusal not shown"
rm "$work/refuse"
run INPUT_PATH="$work/missing" > "$work/log" 2>&1 && fail "accepted a missing file"
run INPUT_PATH="$work/report.txt" INPUT_RETENTION=0 > "$work/log" 2>&1 && fail "accepted retention 0"
run INPUT_PATH="$work/report.txt" INPUT_CONTENT_TYPE='text/plain; x' > "$work/log" 2>&1 && fail "accepted a bad content type"
echo "publish.sh: all checks passed"
