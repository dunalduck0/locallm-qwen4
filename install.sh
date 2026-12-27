#!/usr/bin/env bash
# Prepare this machine as the GPU server or a Linux client and write config.json.
# Usage: ./install.sh [server|client]
# Non-interactive: set QWEN4_TUNNEL_ID, QWEN4_SUBSCRIPTION, QWEN4_RESOURCE_GROUP, QWEN4_KEY_VAULT,
# QWEN4_LOCATION and QWEN4_YES=1 to accept defaults without prompting.
set -euo pipefail
cd "$(dirname "$0")"

role="${1:-}"
if [[ -z "$role" ]]; then
  read -rp "Role of this machine [server/client] (server): " role
  role="${role:-server}"
fi
[[ "$role" == server || "$role" == client ]] || { echo "Usage: $0 [server|client]" >&2; exit 2; }

missing=()
need() { command -v "$1" >/dev/null 2>&1 || missing+=("$1  ($2)"); }
need jq      "sudo apt-get install -y jq"
need curl    "sudo apt-get install -y curl"
need openssl "sudo apt-get install -y openssl"
need az      "https://learn.microsoft.com/cli/azure/install-azure-cli-linux"
if [[ "$role" == server ]]; then
  need docker     "https://docs.docker.com/engine/install/ and the NVIDIA Container Toolkit"
  need nvidia-smi "NVIDIA driver"
  need hf         "uv tool install 'huggingface_hub[cli]'"
fi
if (( ${#missing[@]} )); then
  echo "Install these first:"; printf '  - %s\n' "${missing[@]}"; exit 1
fi

if [[ "$role" == server ]]; then
  grep -q nvidia <<<"$(docker info --format '{{json .Runtimes}}')" \
    || echo "Warning: Docker has no 'nvidia' runtime; install the NVIDIA Container Toolkit."
  nvidia-smi --query-gpu=name,memory.total,compute_cap --format=csv,noheader | sed 's/^/GPU: /'
fi

ask() {  # ask <prompt> <default> -> answer
  local answer
  if [[ "${QWEN4_YES:-}" == 1 ]]; then echo "$2"; return; fi
  read -rp "$1 [$2]: " answer
  echo "${answer:-$2}"
}

if [[ -s config.json ]]; then
  echo "config.json already exists; keeping it. Delete it to start over."
elif [[ "$role" == client ]]; then
  echo "Copy config.json from the server into $(pwd), then re-run ./install.sh client." >&2
  exit 1
else
  if ! az account show -o none 2>/dev/null; then
    echo "Sign in to Azure (Key Vault holds the API key):"
    az login --use-device-code -o none
  fi
  user="$(whoami | sed 's/@.*//' | tr -cd '[:alnum:]' | tr '[:upper:]' '[:lower:]')"
  tunnel_id="${QWEN4_TUNNEL_ID:-$(ask "Dev Tunnel ID (lowercase, unique across Dev Tunnels)" "qwen4-$user-$(hostname | tr '[:upper:]' '[:lower:]' | tr -cd '[:alnum:]-' | cut -c1-20)")}"
  subscription="${QWEN4_SUBSCRIPTION:-$(ask "Azure subscription ID" "$(az account show --query id -o tsv)")}"
  resource_group="${QWEN4_RESOURCE_GROUP:-$(ask "Resource group for the Key Vault" "rg-qwen4-$user")}"
  key_vault="${QWEN4_KEY_VAULT:-$(ask "Key Vault name (3-24 chars, globally unique)" "kv-qwen4-$user")}"
  location="${QWEN4_LOCATION:-$(ask "Azure region" "westus3")}"
  jq --arg t "$tunnel_id" --arg s "$subscription" --arg g "$resource_group" --arg v "$key_vault" --arg l "$location" \
    '.tunnel_id = $t | .key_vault.subscription = $s | .key_vault.resource_group = $g
     | .key_vault.name = $v | .key_vault.location = $l' config.example.json > config.json
  echo "Wrote config.json."
fi
chmod +x ./*.sh
if [[ "$role" == client ]] && ! az account show -o none 2>/dev/null; then
  echo "Sign in to Azure with the account that can read the Key Vault:"
  az login --use-device-code -o none
fi

echo
if [[ "$role" == server ]]; then
  cat <<'EOF'
Next steps on the server (see README.md):
  ./step0_keyvault.sh setup     # create the Key Vault and API key
  ./step1_download.sh           # download the model (~60 GB) and the vLLM image
  ./step2_server.sh             # start vLLM (keep running, e.g. in tmux)
  ./step3_query.sh              # test it
  ./step4_tunnel.sh setup       # once: devtunnel install, sign-in, create tunnel
  ./step4_tunnel.sh host        # share the server (keep running)
  ./step5_copilot_provider.sh   # use the model in Copilot CLI on this machine
EOF
else
  cat <<'EOF'
Next steps on this client:
  ./step4_tunnel.sh setup       # once: devtunnel install and sign-in (same account as the server)
  ./step4_tunnel.sh connect     # keep running: server at http://localhost:<port>
  ./step3_query.sh              # test it
  ./step5_copilot_provider.sh   # use the model in Copilot CLI
EOF
fi
