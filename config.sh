# shellcheck shell=bash disable=SC2034  # sourced library: variables are used by the scripts
# Sourced by the scripts in this repository: loads config.json into shell variables.
CONFIG_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="${CONFIG_FILE:-$CONFIG_DIR/config.json}"

if [[ ! -s "$CONFIG_FILE" ]]; then
  echo "config: $CONFIG_FILE not found. Run ./install.sh first (or copy config.example.json)." >&2
  exit 1
fi

# cfg key.path -> value from config.json; exits if missing or still a <placeholder>.
cfg() {
  local v
  v="$(jq -er --arg k "$1" 'getpath($k | split(".")) // error("missing")' "$CONFIG_FILE" 2>/dev/null)" \
    || { echo "config: missing \"$1\" in $CONFIG_FILE" >&2; exit 1; }
  if [[ "$v" == \<*\> ]]; then
    echo "config: \"$1\" is still the placeholder $v in $CONFIG_FILE. Run ./install.sh." >&2
    exit 1
  fi
  printf '%s\n' "$v"
}

IMAGE="$(cfg image)"
MODEL_REPO="$(cfg model)"
SERVED_MODEL_NAME="$(cfg served_model_name)"
CONTAINER_NAME="$(cfg container_name)"
PORT="$(cfg port)"
MAX_MODEL_LEN="$(cfg max_model_len)"
TUNNEL_ID="$(cfg tunnel_id)"
KV_SUBSCRIPTION="$(cfg key_vault.subscription)"
KV_RESOURCE_GROUP="$(cfg key_vault.resource_group)"
KV_LOCATION="$(cfg key_vault.location)"
KV_NAME="$(cfg key_vault.name)"
KV_SECRET_NAME="$(cfg key_vault.secret_name)"
COPILOT_PROVIDER_NAME="$(cfg copilot.provider_name)"
COPILOT_MAX_OUTPUT_TOKENS="$(cfg copilot.max_output_tokens)"
COPILOT_REASONING_EFFORTS="$(jq -c '.copilot.reasoning_efforts // ["minimal","low","high","xhigh"]' "$CONFIG_FILE")"

# Memory-only (tmpfs) cache for the API key; erased on reboot and logout.
KEY_CACHE_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/qwen4"
KEY_CACHE_FILE="$KEY_CACHE_DIR/api_key"

# The devtunnel installer puts the binary in ~/bin, which may not be on PATH yet.
DEVTUNNEL="$(command -v devtunnel || echo "$HOME/bin/devtunnel")"
