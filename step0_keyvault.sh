#!/usr/bin/env bash
# Manage the vLLM API key in Azure Key Vault (settings in config.json "key_vault").
# Usage:
#   ./step0_keyvault.sh setup    create the vault and an API key if missing (safe to re-run)
#   ./step0_keyvault.sh rotate   replace the API key; restart step2_server.sh afterwards
# Requires: az login (as an account that can create resources and role assignments).
set -euo pipefail
{ set +x; } 2>/dev/null  # never trace: commands below handle the API key
source "$(dirname "$0")/config.sh"

action="${1:-setup}"
SECRETS_ROLE="Key Vault Secrets Officer"

new_key_to_vault() {
  # Pass the key via a private tmpfs file so it never appears in a process command line.
  local tmp
  tmp="$(umask 077 && mktemp -p "${XDG_RUNTIME_DIR:-/tmp}")"
  printf '%s' "$(openssl rand -hex 24)" > "$tmp"
  local attempt
  for attempt in $(seq 1 20); do
    if az keyvault secret set --vault-name "$KV_NAME" --name "$KV_SECRET_NAME" --file "$tmp" \
         --encoding utf-8 --content-type "vLLM API key" -o none 2>/dev/null; then
      rm -f "$tmp"
      echo "Stored a new API key as secret '$KV_SECRET_NAME'."
      rm -f "$KEY_CACHE_FILE"
      return 0
    fi
    echo "  waiting for vault permissions to take effect (attempt $attempt/20)..."
    sleep 15
  done
  rm -f "$tmp"
  echo "Could not write the secret. Check that you have the '$SECRETS_ROLE' role on the vault." >&2
  return 1
}

setup() {
  az account set --subscription "$KV_SUBSCRIPTION"
  echo "Subscription: $(az account show --query name -o tsv) ($KV_SUBSCRIPTION)"

  if [[ "$(az provider show -n Microsoft.KeyVault --query registrationState -o tsv)" != "Registered" ]]; then
    echo "Registering the Microsoft.KeyVault resource provider (one time, can take a few minutes)..."
    az provider register -n Microsoft.KeyVault --wait
  fi

  if [[ "$(az group exists -n "$KV_RESOURCE_GROUP")" != "true" ]]; then
    echo "Creating resource group $KV_RESOURCE_GROUP in $KV_LOCATION..."
    az group create -n "$KV_RESOURCE_GROUP" -l "$KV_LOCATION" -o none
  fi

  if ! az keyvault show -n "$KV_NAME" -g "$KV_RESOURCE_GROUP" -o none 2>/dev/null; then
    if [[ -n "$(az keyvault list-deleted --query "[?name=='$KV_NAME'].name" -o tsv)" ]]; then
      echo "Recovering soft-deleted vault $KV_NAME..."
      az keyvault recover -n "$KV_NAME" -o none
    else
      echo "Creating Key Vault $KV_NAME (RBAC authorization)..."
      az keyvault create -n "$KV_NAME" -g "$KV_RESOURCE_GROUP" -l "$KV_LOCATION" \
        --enable-rbac-authorization true -o none
    fi
  fi
  local vault_id me
  vault_id="$(az keyvault show -n "$KV_NAME" -g "$KV_RESOURCE_GROUP" --query id -o tsv)"
  me="$(az ad signed-in-user show --query id -o tsv)"

  if [[ -z "$(az role assignment list --assignee "$me" --scope "$vault_id" --role "$SECRETS_ROLE" --query '[].id' -o tsv)" ]]; then
    echo "Granting yourself '$SECRETS_ROLE' on the vault..."
    az role assignment create --assignee-object-id "$me" --assignee-principal-type User \
      --role "$SECRETS_ROLE" --scope "$vault_id" -o none
  fi

  if az keyvault secret show --vault-name "$KV_NAME" --name "$KV_SECRET_NAME" --query id -o none 2>/dev/null; then
    echo "Secret '$KV_SECRET_NAME' already exists; keeping it."
  else
    new_key_to_vault
  fi

  "$(dirname "$0")/get_api_key.sh" --refresh >/dev/null
  echo "Key Vault ready: https://$KV_NAME.vault.azure.net (secret '$KV_SECRET_NAME')."

}

case "$action" in
  setup)  setup ;;
  rotate) az account set --subscription "$KV_SUBSCRIPTION"
          new_key_to_vault
          "$(dirname "$0")/get_api_key.sh" --refresh >/dev/null
          echo "Restart the server (step2_server.sh) to use the new key. Other machines pick it up when their cache expires." ;;
  *)      echo "Usage: $0 [setup|rotate]" >&2; exit 2 ;;
esac
