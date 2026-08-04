#!/usr/bin/env bash
# Live check of Coolify's GitHub manual webhook: unsigned, wrongly signed, correctly signed.
set -euo pipefail

usage() {
  cat >&2 <<'U'
Usage: webhook-signature.sh <base-url> <owner/repo> <branch> <commit-sha>

Secret: WEBHOOK_SECRET env var, or a hidden prompt when unset.

WARNING: the third case (correct signature) is a real push event. If a Coolify
application matches owner/repo and branch on a reachable server, it QUEUES AN
ACTUAL DEPLOYMENT. Use a test app only.

Exit codes: 0 all as expected, 1 failure, 2 inconclusive (rate limited / unknown).
U
  exit 64
}
[ $# -eq 4 ] || usage
BASE="${1%/}"; REPO="$2"; BRANCH="$3"; SHA="$4"
URL="$BASE/webhooks/source/github/events/manual"

if [ -z "${WEBHOOK_SECRET:-}" ]; then
  [ -t 0 ] || { echo "WEBHOOK_SECRET not set and no terminal for a prompt" >&2; exit 64; }
  read -rsp "Webhook secret: " WEBHOOK_SECRET </dev/tty; echo >&2
fi
[ -n "$WEBHOOK_SECRET" ] || { echo "empty secret" >&2; exit 64; }
export WEBHOOK_SECRET

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

jq -cn --arg repo "$REPO" --arg branch "$BRANCH" --arg sha "$SHA" '{
  ref: ("refs/heads/" + $branch),
  before: "0000000000000000000000000000000000000000",
  after: $sha,
  repository: {full_name: $repo, name: ($repo | split("/") | last), private: false},
  pusher: {name: "webhook-signature-test"},
  head_commit: {id: $sha, message: "webhook signature test", added: [], modified: ["README.md"], removed: []},
  commits: [{id: $sha, message: "webhook signature test", added: [], modified: ["README.md"], removed: []}]
}' >"$TMP/payload.json"

# HMAC is computed in python from the environment, never from argv.
SIG="sha256=$(python3 -c '
import hmac, hashlib, os, sys
print(hmac.new(os.environ["WEBHOOK_SECRET"].encode(), open(sys.argv[1], "rb").read(), hashlib.sha256).hexdigest())
' "$TMP/payload.json")"
WRONG="sha256=$(printf 'wrong-signature-%s' "$RANDOM" | python3 -c 'import sys,hashlib; print(hashlib.sha256(sys.stdin.buffer.read()).hexdigest())')"

# send <label> [signature]; sets CODE and BODY
send() {
  local hdr=()
  [ $# -ge 2 ] && hdr=(-H "X-Hub-Signature-256: $2")
  CODE="$(curl -sS -o "$TMP/body" -w '%{http_code}' --max-time 30 -X POST "$URL" \
    -H 'X-GitHub-Event: push' -H 'Content-Type: application/json' \
    -H "X-GitHub-Delivery: $(cat /proc/sys/kernel/random/uuid)" \
    "${hdr[@]}" --data-binary "@$TMP/payload.json")" || CODE=000
  BODY="$(cat "$TMP/body" 2>/dev/null || true)"
}

# classify -> REJECTED | DEPLOY_QUEUED | SIGNATURE_ACCEPTED_NO_DEPLOY | RATE_LIMITED | UNKNOWN
classify() {
  [ "$CODE" = 429 ] && { echo RATE_LIMITED; return; }
  local msgs
  msgs="$(printf '%s' "$BODY" | jq -r 'if type=="array" then [.[] | (.message // "")] | join("|") else "NOTARRAY" end' 2>/dev/null || echo NOTJSON)"
  case "$msgs" in
    *"No matching application or invalid signature"*) echo REJECTED ;;
    *"Deployment queued"*) echo DEPLOY_QUEUED ;;
    *"Server is not functional"*|*"Deployments disabled"*|*"do not match watch paths"*|*"Skipping deployment"*) echo SIGNATURE_ACCEPTED_NO_DEPLOY ;;
    *) echo UNKNOWN ;;
  esac
}

FAIL=0; INCONCLUSIVE=0
run_case() { # name expectation(reject|accept) [signature]
  local name="$1" want="$2" res
  shift 2
  send "$name" "$@"
  res="$(classify)"
  case "$res" in
    RATE_LIMITED) echo "INCONCLUSIVE $name: HTTP 429 rate-limited (rejected, but not proof of signature check); wait and rerun"; INCONCLUSIVE=1; return ;;
    UNKNOWN) echo "INCONCLUSIVE $name: unrecognised response (HTTP $CODE): ${BODY:0:200}"; INCONCLUSIVE=1; return ;;
  esac
  if [ "$want" = reject ]; then
    if [ "$res" = REJECTED ]; then echo "PASS $name: rejected (HTTP $CODE)"
    else echo "FAIL $name: expected rejection, got $res (HTTP $CODE): ${BODY:0:200}"; FAIL=1; fi
  else
    case "$res" in
      DEPLOY_QUEUED) echo "PASS $name: signature accepted, DEPLOYMENT QUEUED (a real deploy was triggered)" ;;
      SIGNATURE_ACCEPTED_NO_DEPLOY) echo "PASS $name: signature accepted, but server not functional (no actual deploy)" ;;
      *) echo "FAIL $name: expected acceptance, got $res (HTTP $CODE): ${BODY:0:200}"; FAIL=1 ;;
    esac
  fi
}

run_case "no signature" reject
run_case "wrong signature" reject "$WRONG"
run_case "correct signature" accept "$SIG"

if [ "$FAIL" -ne 0 ]; then echo "RESULT: FAIL"; exit 1; fi
if [ "$INCONCLUSIVE" -ne 0 ]; then echo "RESULT: INCONCLUSIVE"; exit 2; fi
echo "RESULT: OK"
