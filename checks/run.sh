#!/usr/bin/env bash
# Offline checks for the scripts in this repository. Uses fake az/docker/devtunnel commands, so it never
# touches Azure, the GPU, or a real tunnel. Run from anywhere: ./checks/run.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
FAKE_KEY="DEMO_KEY_0123456789abcdef0123456789abcdef01234567"
pass=0; fail=0
ok()  { echo "ok   - $1"; pass=$((pass + 1)); }
bad() { echo "FAIL - $1"; fail=$((fail + 1)); }
check() { local name="$1"; shift; if "$@"; then ok "$name"; else bad "$name"; fi; }
jqt() { jq -e "$@" >/dev/null 2>&1; }  # jq test: true if the filter yields true

# --- sandbox: a copy of the repo with a filled-in config and fake tools on PATH
REPO="$WORK/repo"; BIN="$WORK/bin"; mkdir -p "$REPO" "$BIN" "$WORK/run" "$WORK/home"
cp -R "$ROOT"/*.sh "$ROOT"/config.example.json "$ROOT"/windows "$REPO"/
jq '.tunnel_id = "demo-tunnel" | .key_vault.subscription = "00000000-0000-0000-0000-000000000000"
    | .key_vault.resource_group = "rg-demo" | .key_vault.name = "kv-demo"' \
  "$ROOT/config.example.json" > "$REPO/config.json"

cat > "$BIN/az" <<EOF
#!/usr/bin/env bash
echo "az \$*" >> "$WORK/az.log"
case "\$*" in
  "keyvault secret show"*) echo "$FAKE_KEY" ;;
  "account show"*) echo "{}" ;;
esac
EOF
cat > "$BIN/docker" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$@" > "$WORK/docker.args"
echo "VLLM_API_KEY=\${VLLM_API_KEY:-}" > "$WORK/docker.env"
EOF
cat > "$BIN/devtunnel" <<EOF
#!/usr/bin/env bash
echo "devtunnel \$*" >> "$WORK/devtunnel.log"
case "\$*" in
  "port list"*"-j") echo '{"ports":[{"portNumber":126},{"portNumber":9999}]}' ;;
  "user show") echo "Logged in as demo using GitHub." ;;
esac
EOF
chmod +x "$BIN"/*
export PATH="$BIN:$PATH" XDG_RUNTIME_DIR="$WORK/run" HOME="$WORK/home"
unset VLLM_API_KEY COPILOT_PROVIDERS_CONFIG COPILOT_HOME

# --- syntax
for f in "$ROOT"/*.sh "$ROOT"/checks/*.sh; do
  check "bash -n $(basename "$f")" bash -n "$f"
done
if command -v shellcheck >/dev/null; then  # preinstalled on GitHub runners; locally: uvx --from shellcheck-py shellcheck
  check "shellcheck" shellcheck -x -e SC1091,SC2016 "$ROOT"/*.sh "$ROOT"/checks/*.sh
fi
check "config.example.json is valid JSON" jqt . "$ROOT/config.example.json"

# --- config.sh rejects placeholders and missing files
cp "$ROOT/config.example.json" "$WORK/placeholder.json"
out="$(CONFIG_FILE="$WORK/placeholder.json" bash "$REPO/step3_query.sh" 2>&1 || true)"
check "placeholder value is rejected" grep -q 'still the placeholder' <<<"$out"
out="$(CONFIG_FILE="$WORK/none.json" bash "$REPO/step3_query.sh" 2>&1 || true)"
check "missing config.json is reported" grep -q 'not found' <<<"$out"

# --- get_api_key.sh: Key Vault once, then the memory cache
: > "$WORK/az.log"
k1="$("$REPO/get_api_key.sh")"; k2="$("$REPO/get_api_key.sh")"
check "get_api_key returns the vault secret" test "$k1" = "$FAKE_KEY"
check "second call uses the cache" test "$k2" = "$FAKE_KEY" -a "$(grep -c 'secret show' "$WORK/az.log")" = 1
check "cache file is private" test "$(stat -c %a "$WORK/run/qwen4/api_key")" = 600
"$REPO/get_api_key.sh" --refresh >/dev/null
check "--refresh bypasses the cache" test "$(grep -c 'secret show' "$WORK/az.log")" = 2

# --- step2_server.sh: key via environment only, never on the command line or in xtrace
trace="$(bash -x "$REPO/step2_server.sh" 2>&1)"
check "step2 passes -e VLLM_API_KEY" grep -qx 'VLLM_API_KEY' "$WORK/docker.args"
check "step2 gives the container the key" grep -q "^VLLM_API_KEY=$FAKE_KEY$" "$WORK/docker.env"
check "key not in docker arguments" bash -c "! grep -q '$FAKE_KEY' '$WORK/docker.args'"
check "key not in bash -x trace" bash -c "! grep -q '$FAKE_KEY' <<<\"\$1\"" _ "$trace"
check "server binds 127.0.0.1 only" grep -qx '127.0.0.1:8000:8000' "$WORK/docker.args"
check "minimal effort maps to thinking off" grep -qx '{"minimal":"none"}' "$WORK/docker.args"
check "tool calling enabled" grep -qx 'qwen4' <(grep -A1 -x -- '--tool-call-parser' "$WORK/docker.args" | tail -1)

# --- step4_tunnel.sh host: exposes exactly the configured port
: > "$WORK/devtunnel.log"
"$REPO/step4_tunnel.sh" host >/dev/null
check "tunnel deletes other ports" grep -q 'port delete demo-tunnel -p 9999' "$WORK/devtunnel.log"
check "tunnel deletes stale port 126" grep -q 'port delete demo-tunnel -p 126' "$WORK/devtunnel.log"
check "tunnel creates the configured port" grep -q 'port create demo-tunnel -p 8000' "$WORK/devtunnel.log"
check "tunnel is hosted" grep -q '^devtunnel host demo-tunnel$' "$WORK/devtunnel.log"
out="$("$REPO/step4_tunnel.sh" bogus 2>&1 || true)"
check "tunnel rejects unknown action" grep -q 'Usage' <<<"$out"

# --- step5_copilot_provider.sh: merges into providers.json without storing the key
P="$WORK/home/.copilot/providers.json"; mkdir -p "$(dirname "$P")"
echo '{"providers":[{"name":"other","baseUrl":"http://x/v1"},{"name":"vllm-qwen4","baseUrl":"http://old/v1","apiKey":"OLD"}],
       "models":[{"id":"m","provider":"other"},{"id":"old","provider":"vllm-qwen4"}]}' > "$P"
"$REPO/step5_copilot_provider.sh" >/dev/null
check "other providers are kept" jqt '[.providers[].name] == ["other","vllm-qwen4"] and [.models[].id] == ["m","qwen4"]' "$P"
check "provider uses apiKeyCommand, no key" jqt --arg c "$REPO/get_api_key.sh" \
  '.providers[1] | .apiKeyCommand == $c and (has("apiKey") | not)' "$P"
check "key not written to providers.json" bash -c "! grep -q '$FAKE_KEY' '$P'"
check "effort levels advertised" jqt '.models[1].capabilities.supports.reasoning_effort == ["minimal","low","high","xhigh"]' "$P"
check "token limits fit the context" jqt '.models[1] | .maxPromptTokens + .maxOutputTokens == 1048576' "$P"
check "providers.json is private" test "$(stat -c %a "$P")" = 600
check "previous providers.json backed up" test -s "$P.bak"

# --- share_config.sh: pasted commands recreate the same config.json on a client
mkdir -p "$WORK/client-linux" "$WORK/client-win"
(cd "$WORK/client-linux" && bash -c "$("$REPO/share_config.sh" linux)")
check "share_config: Linux paste recreates config.json" \
  test "$(jq -cS . "$WORK/client-linux/config.json")" = "$(jq -cS . "$REPO/config.json")"
out="$("$REPO/share_config.sh" bogus 2>&1 || true)"
check "share_config rejects unknown target" grep -q 'Usage' <<<"$out"

# --- Windows client scripts (run with PowerShell 7 on Linux when available)
PWSH="$(command -v pwsh || true)"
if [[ -n "$PWSH" ]]; then
  for f in "$ROOT"/windows/*.ps1; do
    check "pwsh parse $(basename "$f")" "$PWSH" -NoProfile -Command \
      "\$e = \$null; [void][System.Management.Automation.Language.Parser]::ParseFile('$f', [ref]\$null, [ref]\$e); if (\$e) { \$e | ForEach-Object Message; exit 1 }"
  done
  WP="$WORK/win-providers.json"
  echo '{"providers":[{"name":"other","baseUrl":"http://x/v1"}],"models":[{"id":"m","provider":"other"}]}' > "$WP"
  rm -rf "$WORK/home/.local/share/locallm-qwen4"
  (cd "$WORK/client-win" && "$PWSH" -NoProfile -Command "$("$REPO/share_config.sh" windows)")
  check "share_config: Windows paste recreates config.json" \
    test "$(jq -cS . "$WORK/client-win/config.json")" = "$(jq -cS . "$REPO/config.json")"
  setup_out="$(COPILOT_PROVIDERS_CONFIG="$WP" "$PWSH" -NoProfile -File "$REPO/windows/Setup-Client.ps1" -SkipInstall 2>&1)"
  check "windows: Setup-Client does not print the key" bash -c "! grep -q '$FAKE_KEY' <<<\"\$1\"" _ "$setup_out"
  check "windows: Setup-Client keeps other providers" jqt '[.providers[].name] == ["other","vllm-qwen4"]' "$WP"
  check "windows: localhost baseUrl" jqt '.providers[1].baseUrl == "http://localhost:8000/v1"' "$WP"
  check "windows: apiKeyCommand runs Get-ApiKey.ps1" jqt '.providers[1].apiKeyCommand | test("Get-ApiKey.ps1")' "$WP"
  check "windows: effort levels advertised" jqt '.models[1].capabilities.supports.reasoning_effort == ["minimal","low","high","xhigh"]' "$WP"
  check "windows: no BOM in providers.json" test "$(head -c3 "$WP" | od -An -tx1 | tr -d ' ')" != "efbbbf"
  check "windows: key not in providers.json" bash -c "! grep -q '$FAKE_KEY' '$WP'"
  : > "$WORK/az.log"
  wk1="$("$PWSH" -NoProfile -File "$REPO/windows/Get-ApiKey.ps1")"
  check "windows: Get-ApiKey uses the cache" test "$wk1" = "$FAKE_KEY" -a "$(grep -c 'secret show' "$WORK/az.log")" = 0
  check "windows: cache does not hold the plain key" bash -c "! grep -rq '$FAKE_KEY' '$WORK/home/.local/share/locallm-qwen4'"
else
  echo "skip - Windows scripts (pwsh not installed)"
fi

echo
echo "$pass passed, $fail failed"
(( fail == 0 ))
