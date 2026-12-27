#!/usr/bin/env bash
# Register the Qwen4 vLLM server as a model in Copilot CLI's providers.json (no key stored in the file:
# Copilot runs apiKeyCommand to fetch it from Azure Key Vault).
# Usage: ./step5_copilot_provider.sh   (on Windows use windows\Setup-Client.ps1 instead)
# Linux clients reach the server at the same localhost port through ./step4_tunnel.sh connect.
set -euo pipefail
source "$(dirname "$0")/config.sh"

MAX_PROMPT_TOKENS=$(( MAX_MODEL_LEN - COPILOT_MAX_OUTPUT_TOKENS ))
# Effort levels shown in Copilot CLI (config.json copilot.reasoning_efforts). Qwen4 accepts xhigh|high|low|off;
# Copilot can't send "off", so step2_server.sh maps "minimal" to thinking off. Qwen4 rejects "medium" and "max",
# and Copilot sends no effort for "none" (Qwen4 then uses its default, "high").
REASONING_EFFORTS="$COPILOT_REASONING_EFFORTS"

entry() {  # entry <baseUrl> <apiKeyCommand>
  jq -n --arg pn "$COPILOT_PROVIDER_NAME" --arg url "$1" --arg cmd "$2" --arg id "$SERVED_MODEL_NAME" \
        --argjson in "$MAX_PROMPT_TOKENS" --argjson out "$COPILOT_MAX_OUTPUT_TOKENS" \
        --argjson efforts "$REASONING_EFFORTS" '{
    providers: [{name: $pn, type: "openai", baseUrl: $url, apiKeyCommand: $cmd}],
    models: [{id: $id, provider: $pn, maxPromptTokens: $in, maxOutputTokens: $out,
              capabilities: {supports: {toolCalls: true, streaming: true, reasoning_effort: $efforts}}}]
  }'
}

PROVIDERS_FILE="${COPILOT_PROVIDERS_CONFIG:-${COPILOT_HOME:-$HOME/.copilot}/providers.json}"
new="$(entry "http://127.0.0.1:$PORT/v1" "$CONFIG_DIR/get_api_key.sh")"

mkdir -p "$(dirname "$PROVIDERS_FILE")"
if [[ -s "$PROVIDERS_FILE" ]]; then
  cp -p "$PROVIDERS_FILE" "$PROVIDERS_FILE.bak"
  existing="$(cat "$PROVIDERS_FILE")"
else
  existing='{}'
fi

# Replace any previous entries for this provider, keep everything else.
merged="$(jq --argjson new "$new" --arg pn "$COPILOT_PROVIDER_NAME" '
  .providers = ([.providers[]? | select(.name != $pn)] + $new.providers)
  | .models = ([.models[]? | select(.provider != $pn)] + $new.models)
' <<<"$existing")"
(umask 077 && printf '%s\n' "$merged" > "$PROVIDERS_FILE")
chmod 600 "$PROVIDERS_FILE"

echo "Updated $PROVIDERS_FILE"
jq --arg pn "$COPILOT_PROVIDER_NAME" '{providers: [.providers[] | select(.name == $pn)], models: [.models[] | select(.provider == $pn)]}' "$PROVIDERS_FILE"
echo
echo "Restart Copilot CLI, then pick the model in /model or run: copilot --model $COPILOT_PROVIDER_NAME/$SERVED_MODEL_NAME"
