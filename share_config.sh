#!/usr/bin/env bash
# Print commands that recreate this machine's config.json on a client, for pasting into a terminal there
# (useful when files can't be copied, for example through Azure Bastion). config.json holds no secrets.
# Usage: ./share_config.sh [linux|windows]   (default: both)
set -euo pipefail
source "$(dirname "$0")/config.sh"

json="$(jq -c . "$CONFIG_FILE")"
target="${1:-both}"

if [[ "$target" == linux || "$target" == both ]]; then
  echo "# Linux client: run in the extracted locallm-qwen4 folder"
  printf "cat > config.json <<'EOF'\n%s\nEOF\n" "$json"
fi
[[ "$target" == both ]] && echo
if [[ "$target" == windows || "$target" == both ]]; then
  echo "# Windows client (PowerShell): run in the extracted locallm-qwen4 folder"
  printf "Set-Content -Path config.json -Value '%s'\n" "${json//\'/\'\'}"
fi
if [[ "$target" != linux && "$target" != windows && "$target" != both ]]; then
  echo "Usage: $0 [linux|windows]" >&2
  exit 2
fi
