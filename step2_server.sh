#!/usr/bin/env bash
# Start the Qwen4 vLLM server using config.json.
# /v1 endpoints require "Authorization: Bearer <key>"; the key is read from Azure Key Vault
# (get_api_key.sh) and passed to the container as an environment variable, not on the command line.
# Qwen4 accepts reasoning_effort xhigh|high|low|off. Copilot CLI cannot send "off", so "minimal" is mapped to "none",
# which vLLM turns into enable_thinking=false (Qwen4's "off"). Mapping to "off" directly fails with a 400 conflict.
set -euo pipefail
{ set +x; } 2>/dev/null  # never trace: commands below handle the API key
source "$(dirname "$0")/config.sh"

VLLM_API_KEY="$("$CONFIG_DIR/get_api_key.sh" --refresh)"
export VLLM_API_KEY
echo "API key loaded from Key Vault $KV_NAME."
echo "Serving $MODEL_REPO as '$SERVED_MODEL_NAME' on http://127.0.0.1:$PORT (max_model_len $MAX_MODEL_LEN)"

docker run --rm --name "$CONTAINER_NAME" --gpus all --shm-size 16g \
  -p "127.0.0.1:$PORT:8000" \
  -v "$HOME/.cache/huggingface:/root/.cache/huggingface" \
  -e VLLM_API_KEY \
  "$IMAGE" \
  --model "$MODEL_REPO" \
  --served-model-name "$SERVED_MODEL_NAME" \
  --trust-remote-code \
  --language-model-only \
  --max-model-len "$MAX_MODEL_LEN" \
  --attention-config.indexer_kv_dtype bf16 \
  --reasoning-parser qwen4 \
  --enable-auto-tool-choice \
  --tool-call-parser qwen4 \
  --reasoning-effort-map '{"minimal":"none"}'
