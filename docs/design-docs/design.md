# locallm-qwen4 design

## Goals

- Run Qwen4-35B-A3B on one 80 GB NVIDIA GPU with the full 1,048,576-token context.
- Reach it from other Linux and Windows machines without opening any network port.
- Keep the API key in one place (Azure Key Vault) and out of command lines and config files.
- Use it as a GitHub Copilot CLI model, including tool calls and reasoning effort.
- Install on a new machine from a release archive with one install script.

## Server

`step2_server.sh` runs the `vllm/vllm-openai:qwen4` image with these model-specific flags:

| Flag | Why |
|---|---|
| `--attention-config.indexer_kv_dtype bf16` | The official recipe uses `fp8`, which needs SM89+. BF16 works on Ampere (A100, SM80) and newer. |
| `--language-model-only` | Skips the vision encoder; leaves more memory for the KV cache. |
| `--max-model-len` from config | 1,048,576 by default; on an A100 80GB the KV cache holds about 1.8M tokens, so one full-length request fits. |
| `--reasoning-parser qwen4` | Returns thinking separately from the answer. |
| `--enable-auto-tool-choice --tool-call-parser qwen4` | Required for Copilot CLI, which works through tool calls. |
| `--reasoning-effort-map '{"minimal":"none"}'` | See [Reasoning effort](#reasoning-effort). |

The API key is passed as `-e VLLM_API_KEY` (vLLM reads it when `--api-key` is absent), so it doesn't appear in `ps` output. The port is published on `127.0.0.1` only.

## Reasoning effort

Qwen4 accepts `xhigh`, `high` (default), `low` and `off`. Copilot CLI's levels are `none`, `minimal`, `low`, `medium`, `high`, `xhigh` and `max`, and:

- for `none` it sends no effort, so the model uses its default (`high`);
- it cannot send `off`.

vLLM sets `enable_thinking = (effort != "none")`, and mapping to `off` conflicts with that (HTTP 400). The server therefore maps `minimal` to `none`, which turns thinking off. `providers.json` advertises `minimal`, `low`, `high` and `xhigh` only; Qwen4 rejects `medium` and `max`.

## API key

- `step0_keyvault.sh setup` creates an RBAC-mode vault, grants the signed-in user *Key Vault Secrets Officer*, and stores a random 48-hex-character key. It skips anything that already exists. The key is written through a private temporary file, not `--value`.
- `get_api_key.sh` (Linux) caches the key in `$XDG_RUNTIME_DIR/qwen4/api_key` (tmpfs, mode 600, erased on reboot and logout) for one hour.
- `Get-ApiKey.ps1` (Windows) caches it in `%LOCALAPPDATA%\locallm-qwen4\api_key.dpapi`, encrypted with DPAPI for the current user.
- Copilot CLI calls these helpers through `apiKeyCommand`, so `providers.json` holds no key.

vLLM's key protects only `/v1`, `/v2`, `/inference` and `/cohere` paths. The private tunnel and the `127.0.0.1` binding are the real access control.

## Tunnel

`step4_tunnel.sh host` makes the tunnel expose exactly `config.json`'s port, removing others. Tunnels are private by default: only the creating account can connect. Clients run `devtunnel connect`, which maps the same port to their `localhost`.

## Invariants

1. The key never appears in process arguments, `bash -x` traces, `providers.json`, or any file other than the private cache.
2. The server binds `127.0.0.1` only.
3. Every value read from `config.json` exists and is not a `<placeholder>`.
4. `providers.json` updates replace only this project's provider and models, keep a `.bak`, and are written mode 600 (Linux) or UTF-8 without BOM (Windows).
5. Advertised effort levels are ones the running server accepts.
