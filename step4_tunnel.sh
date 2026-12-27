#!/usr/bin/env bash
# Private Microsoft Dev Tunnel between the GPU server and client machines (settings in config.json).
# Only the account that created the tunnel can connect; never add --allow-anonymous.
# Usage:
#   ./step4_tunnel.sh setup     install devtunnel, sign in, create the tunnel (once per machine)
#   ./step4_tunnel.sh host      server: share the vLLM port (keep it running, e.g. in tmux)
#   ./step4_tunnel.sh connect   client: make the server available at http://localhost:<port>
set -euo pipefail
source "$(dirname "$0")/config.sh"

action="${1:-host}"

ensure_installed() {
  if [[ ! -x "$DEVTUNNEL" ]]; then
    echo "Installing devtunnel into ~/bin..."
    curl -fsSL https://aka.ms/DevTunnelCliInstall | bash
    DEVTUNNEL="$(command -v devtunnel || echo "$HOME/bin/devtunnel")"
  fi
}

ensure_login() {
  if ! grep -q '^Logged in' <<<"$("$DEVTUNNEL" user show 2>/dev/null)"; then
    echo "Sign in to Dev Tunnels with GitHub (device code):"
    "$DEVTUNNEL" user login -g -d
  fi
  "$DEVTUNNEL" user show
}

case "$action" in
  setup)
    ensure_installed
    ensure_login
    if "$DEVTUNNEL" show "$TUNNEL_ID" >/dev/null 2>&1; then
      echo "Tunnel $TUNNEL_ID already exists."
    else
      "$DEVTUNNEL" create "$TUNNEL_ID"
    fi
    ;;
  host)
    ensure_installed
    # Make the tunnel expose exactly the configured port.
    for p in $("$DEVTUNNEL" port list "$TUNNEL_ID" -j | jq -r '.ports[].portNumber'); do
      [[ "$p" == "$PORT" ]] || "$DEVTUNNEL" port delete "$TUNNEL_ID" -p "$p"
    done
    "$DEVTUNNEL" port list "$TUNNEL_ID" -j | jq -e --argjson p "$PORT" 'any(.ports[]; .portNumber == $p)' >/dev/null \
      || "$DEVTUNNEL" port create "$TUNNEL_ID" -p "$PORT"
    "$DEVTUNNEL" port list "$TUNNEL_ID"
    exec "$DEVTUNNEL" host "$TUNNEL_ID"
    ;;
  connect)
    ensure_installed
    echo "Connecting to $TUNNEL_ID; the server is at http://localhost:$PORT while this runs."
    exec "$DEVTUNNEL" connect "$TUNNEL_ID"
    ;;
  *)
    echo "Usage: $0 [setup|host|connect]" >&2
    exit 2
    ;;
esac
