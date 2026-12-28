# locallm-qwen4 verification

See the [design](design-docs/design.md) for the invariants these checks enforce. Record execution evidence in the [active plan](exec-plans/active/plan.md).

## Offline checks

```sh
./checks/run.sh
```

Runs from any directory, needs `bash`, `jq` and `curl`, and uses fake `az`, `docker` and `devtunnel` commands in a temporary sandbox, so it never touches Azure, the GPU or a real tunnel. `shellcheck` runs when installed (locally: `uvx --from shellcheck-py shellcheck`). PowerShell tests run when `pwsh` is installed. CI (`.github/workflows/gate.yml`) runs it on every push and pull request with both.

| Area | Checks | Invariant |
|---|---|---|
| Syntax | `bash -n` on every script; `shellcheck`; PowerShell parser on every `.ps1` | — |
| Config | Placeholder values and a missing `config.json` are rejected | 3 |
| Key helper | Returns the vault secret; second call uses the cache; cache is mode 600; `--refresh` re-reads the vault | 1 |
| Server | `-e VLLM_API_KEY` passed and set; key absent from `docker` arguments and from a `bash -x` trace; `127.0.0.1` binding; effort map; tool-call parser | 1, 2, 5 |
| Config sharing | `share_config.sh` output recreates an identical `config.json` in Bash and PowerShell; unknown target rejected | 3 |
| Tunnel | Other ports deleted, configured port created, tunnel hosted, unknown action rejected | — |
| Copilot (Linux) | Other providers kept; `apiKeyCommand` and no `apiKey`; key absent; effort levels; token limits sum to the context; mode 600; `.bak` written | 1, 4, 5 |
| Copilot (Windows) | Other providers kept; `localhost` URL; `Get-ApiKey.ps1` command; effort levels; no BOM; key absent; cached key is not stored in plain text | 1, 4, 5 |

## Manual end-to-end tests

Run on a GPU server after changing vLLM flags, effort levels, or the key flow.

| Test | Command | Expected |
|---|---|---|
| Server answers | `./step3_query.sh` | Answer `391` with reasoning |
| Wrong or missing key | `curl -H 'Authorization: Bearer wrong' http://127.0.0.1:8000/v1/models` | HTTP 401 |
| Tool call | Chat request with a `get_weather` tool | `finish_reason: tool_calls` |
| Key not in processes | Scan `/proc/*/cmdline` for the key | No match |
| Copilot CLI tool use | `copilot --model <provider>/qwen4 --allow-tool 'shell(date)' -p 'Run date -u +%Y and reply with the year'` | Runs the tool, prints the year |
| Effort | `copilot --model <provider>/qwen4 --reasoning-effort minimal -p '...'` and `low`, `high` | `minimal`: 0 reasoning tokens; `low` < `high` |
| Tunnel | `./step4_tunnel.sh host` | "Ready to accept connections" |
