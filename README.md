# locallm-qwen4

Host [Qwen4-35B-A3B](https://huggingface.co/Qwen/Qwen4-35B-A3B) on your own NVIDIA GPU with [vLLM](https://docs.vllm.ai), reach it privately from other PCs and VMs through a [Microsoft Dev Tunnel](https://learn.microsoft.com/azure/developer/dev-tunnels/), and use it as a model in [GitHub Copilot CLI](https://docs.github.com/copilot/how-tos/copilot-cli).

- **Server (Linux):** vLLM in Docker, listening on `127.0.0.1` only, 1M-token context.
- **Access:** a private Dev Tunnel that only your GitHub account can connect to, plus an API key.
- **API key:** stored only in Azure Key Vault; each machine fetches it when needed and caches it briefly in memory (Linux) or DPAPI-encrypted (Windows).
- **Clients:** Linux and Windows scripts for the tunnel, a test query, and Copilot CLI's `providers.json`.

See [ARCHITECTURE.md](ARCHITECTURE.md) for how the pieces fit together.

## Requirements

| Machine | Needs |
|---|---|
| Server | Linux x86-64, NVIDIA GPU with 80 GB (tested: A100 80GB, SM80), about 64 GB free RAM, 100 GB disk, Docker with the NVIDIA Container Toolkit, `jq`, `curl`, `openssl`, Azure CLI, `hf` (`uv tool install "huggingface_hub[cli]"`) |
| Linux client | `jq`, `curl`, Azure CLI |
| Windows client | Windows 10/11 with `winget` and PowerShell 7 (or Windows PowerShell 5.1); `Setup-Client.ps1` installs Dev Tunnels and Azure CLI |
| Accounts | An Azure subscription where you can create a Key Vault and role assignments; a GitHub account for Dev Tunnels |

## Install on the server

```bash
curl -fsSL https://github.com/dunalduck0/locallm-qwen4/releases/latest/download/locallm-qwen4.tar.gz | tar xz
cd locallm-qwen4
./install.sh server            # checks prerequisites, signs in to Azure, writes config.json
./step0_keyvault.sh setup      # creates the Key Vault, gives you access, stores a random API key
./step1_download.sh            # model weights (~60 GB) and the vLLM image
./step2_server.sh              # starts vLLM; keep it running (for example in tmux)
./step3_query.sh               # test: health check, model list, one chat request
./step4_tunnel.sh setup        # once: installs devtunnel, signs in with GitHub, creates the tunnel
./step4_tunnel.sh host         # shares the server; keep it running
./step5_copilot_provider.sh    # adds the model to Copilot CLI on this machine
```

First start takes about 4 minutes. `step3_query.sh "your prompt" high` sends your own prompt at a chosen reasoning effort (`xhigh`, `high`, `low`, `off`).

## Install on a Linux client

```bash
curl -fsSL https://github.com/dunalduck0/locallm-qwen4/releases/latest/download/locallm-qwen4.tar.gz | tar xz
cd locallm-qwen4
scp <server>:locallm-qwen4/config.json .   # same settings as the server
./install.sh client
./step4_tunnel.sh setup        # sign in with the same GitHub account as the server
./step4_tunnel.sh connect      # keep running: the server is at http://localhost:8000
./step3_query.sh
./step5_copilot_provider.sh
```

## Install on a Windows client

1. Download [locallm-qwen4.zip](https://github.com/dunalduck0/locallm-qwen4/releases/latest/download/locallm-qwen4.zip) and extract it.
2. Copy `config.json` from the server into the extracted `locallm-qwen4` folder.
3. In PowerShell 7 (`pwsh`; Windows PowerShell 5.1 also works), in that folder:

   ```powershell
   Get-ChildItem -Recurse | Unblock-File   # downloaded scripts are blocked by default
   .\windows\Setup-Client.ps1
   .\windows\Connect-Tunnel.ps1            # keep this window open
   ```

4. In another window, test and use it:

   ```powershell
   .\windows\Test-Query.ps1
   copilot --model vllm-qwen4/qwen4
   ```

`Setup-Client.ps1` installs Dev Tunnels and Azure CLI with `winget`, signs you in to both (use the same Azure and GitHub accounts as the server), checks Key Vault access, and adds the model to `%USERPROFILE%\.copilot\providers.json`. Copilot runs `Get-ApiKey.ps1` with the same PowerShell you ran the setup with. If script execution is disabled entirely, run `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned` once.

## Use it in Copilot CLI

After `step5_copilot_provider.sh` (Linux) or `Setup-Client.ps1` (Windows), start a new Copilot CLI session:

```bash
copilot --model vllm-qwen4/qwen4
```

or pick it in `/model` under "Local and self-hosted". The provider name comes from `copilot.provider_name` in `config.json`.

| Copilot effort | What Qwen4 does |
|---|---|
| `minimal` | Thinking off (the server maps it to Qwen4's `off`) |
| `low` | Short thinking |
| `high`, or no effort chosen | Qwen4's default |
| `xhigh` | Longest thinking |

Qwen4 has no `medium` or `max` level; if you pass them with `--reasoning-effort`, the server returns a 400 error. Copilot CLI's tools (shell, file edits, MCP servers) run on your machine and work with this model; features that run on GitHub's servers (cloud agent, code review) always use GitHub-hosted models.

## Configuration

`config.json` (created by `install.sh` from [config.example.json](config.example.json); not committed):

| Key | Meaning |
|---|---|
| `image`, `model` | vLLM Docker image and Hugging Face model |
| `served_model_name` | Model name clients use (`qwen4`) |
| `port` | Port on the server's `127.0.0.1` and on clients' `localhost` (default 8000) |
| `max_model_len` | Context length in tokens (default 1,048,576) |
| `tunnel_id` | Dev Tunnel ID; unique across all Dev Tunnels users in a region |
| `key_vault.*` | Subscription, resource group, region, vault name and secret name |
| `copilot.*` | Provider name, output-token budget and effort levels for `providers.json` |

## Operations

- **Rotate the API key:** `./step0_keyvault.sh rotate`, then restart `step2_server.sh`. Clients pick up the new key within an hour; run `./get_api_key.sh --refresh` (Linux) or `Get-ApiKey.ps1 -Refresh` (Windows) to do it at once.
- **Change the port or context length:** edit `config.json`, restart `step2_server.sh` and `step4_tunnel.sh host`, and re-run the Copilot provider step on each client.
- **Watch the server:** `docker logs -f qwen4` shows throughput and `GPU KV cache usage`.

## Security notes

- The server listens on `127.0.0.1` only; the private tunnel is the only way in from other machines. Don't add `--allow-anonymous` to the tunnel.
- vLLM's API key protects `/v1` endpoints only (for example, `/invocations` answers without it), so treat the tunnel as the real access control.
- The key never appears on a command line, in `bash -x` output, or in `providers.json`.

## Development

Run the offline checks (fake `az`, `docker` and `devtunnel`; PowerShell tests run when `pwsh` is installed):

```bash
./checks/run.sh
```

See [docs/verification.md](docs/verification.md) for what they cover and [AGENTS.md](AGENTS.md) for contribution rules.

## License

[MIT](LICENSE)
