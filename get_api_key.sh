#!/usr/bin/env bash
# Print the vLLM API key from Azure Key Vault (config.json "key_vault").
# The key is cached in memory-only storage ($XDG_RUNTIME_DIR) for QWEN4_KEY_CACHE_TTL seconds
# (default 3600) so callers such as Copilot CLI's apiKeyCommand don't call Azure on every request.
# Usage: get_api_key.sh [--refresh]
set -euo pipefail
{ set +x; } 2>/dev/null  # never trace: commands below handle the API key
source "$(dirname "$0")/config.sh"

TTL="${QWEN4_KEY_CACHE_TTL:-3600}"
refresh=false
[[ "${1:-}" == "--refresh" ]] && refresh=true

if ! $refresh && [[ -s "$KEY_CACHE_FILE" ]] \
   && (( $(date +%s) - $(stat -c %Y "$KEY_CACHE_FILE") < TTL )); then
  cat "$KEY_CACHE_FILE"
  exit 0
fi

key="$(az keyvault secret show --vault-name "$KV_NAME" --name "$KV_SECRET_NAME" --query value -o tsv)" \
  || { echo "get_api_key: cannot read secret '$KV_SECRET_NAME' from Key Vault '$KV_NAME' (run 'az login'?)" >&2; exit 1; }
[[ -n "$key" ]] || { echo "get_api_key: secret is empty" >&2; exit 1; }

if [[ -d "$(dirname "$KEY_CACHE_DIR")" ]]; then
  (umask 077 && mkdir -p "$KEY_CACHE_DIR" && printf '%s' "$key" > "$KEY_CACHE_FILE")
fi
printf '%s\n' "$key"
