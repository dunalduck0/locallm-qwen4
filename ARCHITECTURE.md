# locallm-qwen4 architecture

`locallm-qwen4` is a set of Bash and PowerShell scripts, not a service. It runs Qwen4-35B-A3B on one Linux GPU server with vLLM and lets Linux and Windows clients use it, including as a GitHub Copilot CLI model. All settings come from one `config.json` shared by every machine.

```
 Windows / Linux client                         GPU server (Linux)
 ┌──────────────────────────┐                  ┌──────────────────────────────────────┐
 │ Copilot CLI / test query │                  │ Docker: vLLM (Qwen4)  127.0.0.1:8000 │
 │   http://localhost:8000  │                  │          ▲                           │
 │          │               │   private Dev    │          │                           │
 │ devtunnel connect ───────┼──── Tunnel ──────┼─► devtunnel host                     │
 │                          │  (GitHub login)  │                                      │
 │ apiKeyCommand ──┐        │                  │ step2_server.sh ──┐                  │
 └─────────────────┼────────┘                  └───────────────────┼──────────────────┘
                   └──────────► Azure Key Vault (API key) ◄────────┘
```

## Components

| Component | Files | Responsibility |
|---|---|---|
| Config | `config.example.json`, `config.sh`, `windows/Common.ps1` | Load `config.json`; reject missing or placeholder values |
| Key | `step0_keyvault.sh`, `get_api_key.sh`, `windows/Get-ApiKey.ps1` | Create the vault and secret; fetch the key with a short-lived local cache |
| Server | `step1_download.sh`, `step2_server.sh` | Download weights and image; run vLLM with the key in its environment |
| Tunnel | `step4_tunnel.sh`, `windows/Connect-Tunnel.ps1` | Create, host and connect to the private tunnel |
| Clients | `step3_query.sh`, `step5_copilot_provider.sh`, `windows/Test-Query.ps1`, `windows/Setup-Client.ps1` | Test queries; register the model in Copilot CLI's `providers.json` |
| Install | `install.sh`, `share_config.sh` | Check prerequisites and write `config.json`; print paste-ready commands that recreate it on a client |
| Checks | `checks/run.sh` | Offline tests with fake `az`, `docker` and `devtunnel` |

## Boundaries

- Only the Key component reads the API key from Azure. Other components get it from `get_api_key.sh` or `Get-ApiKey.ps1`.
- The key travels only through environment variables, file descriptors and stdout of the key helpers; never through command-line arguments or files other than the private cache.
- The server binds `127.0.0.1` only. Remote access goes through the tunnel.
- Model-specific vLLM flags (parsers, indexer cache type, effort mapping) live in `step2_server.sh`; machine-specific values live in `config.json`.

See the [design](docs/design-docs/design.md) for decisions and invariants, the [verification specification](docs/verification.md) for checks, and the [active plan](docs/exec-plans/active/plan.md) for milestones and evidence.
