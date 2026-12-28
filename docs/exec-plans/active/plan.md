# locallm-qwen4 execution plan

## Milestones

### M-01 — Single-server setup (done)

vLLM serves Qwen4-35B-A3B-FP8 on one A100 80GB with 1M context, BF16 indexer cache, tool calling and reasoning parser; test query script.

### M-02 — Private remote access and key management (done)

Private Dev Tunnel; API key in Azure Key Vault with a memory-only cache; key passed by environment; Copilot CLI provider with `apiKeyCommand`.

### M-03 — Reasoning effort in Copilot CLI (done)

Advertise `minimal`, `low`, `high`, `xhigh`; map `minimal` to thinking off on the server.

### M-04 — Repository, Windows client, release v0.1.0 (done)

`config.json` with placeholders and `install.sh`; `step4_tunnel.sh setup|host|connect`; Windows scripts; offline checks with CI; release archives (`.tar.gz`, `.zip`) built by a tag workflow.

### M-05 — Linux client guide, release v0.2.0 (done)

Step-by-step Linux client setup with troubleshooting; `share_config.sh` prints paste-ready commands that recreate the server's `config.json` on Linux and Windows clients.

### M-06 — Remove share_config.sh, release v0.2.1 (done)

Clients copy the server's `config.json` directly; the helper added no capability beyond copy and paste.

## Progress log

- 2026-12-27 — M-01: server started on A100 80GB PCIe (driver 580, CUDA 13.0); KV cache 1,255,610 tokens at 32K, 1,795,565 at 1M; `step3_query.sh` answered 391.
- 2026-12-27 — M-02: Key Vault created by `step0_keyvault.sh setup` (re-run made no changes); wrong and missing key return 401; `/proc` scan found no process with the key; `copilot --model vllm-a100/qwen4` ran `date` as a tool and answered 2026; tunnel ready on port 8000.
- 2026-12-27 — M-03: mapping `minimal` to `off` failed with "conflict thinking settings" (400); mapping to `none` works. Copilot CLI: `minimal` 3 output tokens, no reasoning; `low` 75 and `high` 177 reasoning tokens on the same prompt; `medium` returns 400.
- 2026-12-27 — M-04: `./checks/run.sh` 50 passed with `shellcheck` 0.12.0 and PowerShell 7.7.1; deliberately putting the key on the `docker` command line and removing the effort list each made the run fail.
- 2026-12-27 — M-04: first Windows CI run found that `Get-ApiKey.ps1` wrote the key with `[Console]::Out`, so `Setup-Client.ps1` printed it and `Test-Query.ps1` could not capture it, and that the cache ignored `LOCALAPPDATA`. Fixed (`Write-Output`, `$env:LOCALAPPDATA`) with checks for both; restoring `[Console]::Out` makes the Linux run fail. `apiKeyCommand` now uses the PowerShell that ran the setup (`pwsh` 7+ or 5.1).
- 2026-12-28 — M-05: `./checks/run.sh` 54 passed locally with PowerShell 7.7.1 (adds `share_config.sh` round-trip checks for Bash and PowerShell).
- 2026-12-28 — M-06: removed `share_config.sh` and its checks; client guides now copy `config.json` directly.
