#!/usr/bin/env bash
# Test the Qwen4 vLLM server started by step2_server.sh.
# Usage: ./step3_query.sh ["your prompt"] [reasoning_effort: xhigh|high|low|off]
# Env overrides: BASE_URL (default http://127.0.0.1:<port from config.json>), VLLM_API_KEY (default: from Key Vault via get_api_key.sh), MODEL, MAX_TOKENS
set -euo pipefail
{ set +x; } 2>/dev/null  # never trace: commands below handle the API key
source "$(dirname "$0")/config.sh"

BASE_URL="${BASE_URL:-http://127.0.0.1:$PORT}"
MODEL="${MODEL:-$SERVED_MODEL_NAME}"
PROMPT="${1:-What is 17 times 23?}"
EFFORT="${2:-low}"
MAX_TOKENS="${MAX_TOKENS:-2048}"
VLLM_API_KEY="${VLLM_API_KEY:-$("$CONFIG_DIR/get_api_key.sh")}"
# curl reads the header from a file descriptor so the key isn't visible in the process list.
auth_header() { printf 'Authorization: Bearer %s\n' "$VLLM_API_KEY"; }

echo "== Health check"
if curl -sf -m 5 "$BASE_URL/health" >/dev/null; then echo "OK"; else echo "Server not reachable at $BASE_URL"; exit 1; fi

echo "== Served models"
curl -sf -m 5 -H @<(auth_header) "$BASE_URL/v1/models" | jq -r '.data[] | "\(.id)  (root: \(.root), max_model_len: \(.max_model_len))"'

echo "== Chat completion (reasoning_effort=$EFFORT)"
echo "Prompt: $PROMPT"
payload=$(jq -n --arg m "$MODEL" --arg p "$PROMPT" --arg e "$EFFORT" --argjson t "$MAX_TOKENS" \
  '{model: $m, messages: [{role: "user", content: $p}], max_tokens: $t, chat_template_kwargs: {reasoning_effort: $e}}')

start=$(date +%s.%N)
response=$(curl -sS --fail-with-body -m 600 -H @<(auth_header) "$BASE_URL/v1/chat/completions" \
  -H 'Content-Type: application/json' -d "$payload")
elapsed=$(echo "$(date +%s.%N) - $start" | bc)

echo
echo "--- Reasoning"
echo "$response" | jq -r '.choices[0].message.reasoning // .choices[0].message.reasoning_content // "(none)"'
echo
echo "--- Answer"
echo "$response" | jq -r '.choices[0].message.content'
echo
echo "--- Stats"
echo "$response" | jq -r --arg s "$elapsed" '
  .usage as $u
  | "finish_reason: \(.choices[0].finish_reason)",
    "tokens: prompt=\($u.prompt_tokens) completion=\($u.completion_tokens) reasoning=\($u.completion_tokens_details.reasoning_tokens // 0)",
    "time: \($s | tonumber * 100 | round / 100)s  (\($u.completion_tokens / ($s | tonumber) | round) tok/s incl. prefill)"'
