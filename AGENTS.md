# Working on locallm-qwen4

Bash scripts (Linux server and clients) and PowerShell scripts (Windows clients) that host Qwen4 with vLLM, share it through a private Dev Tunnel, keep the API key in Azure Key Vault, and register the model in GitHub Copilot CLI.

- [Architecture map](ARCHITECTURE.md): components and boundaries.
- [Design](docs/design-docs/design.md): decisions, invariants, and why the vLLM flags are set as they are.
- [Active execution plan](docs/exec-plans/active/plan.md): milestones and verification evidence.
- [Verification](docs/verification.md): checks, what they cover, and manual end-to-end tests.

Run `./checks/run.sh` from the repository root before every commit and PR; CI runs the same script with `shellcheck` and PowerShell. It must pass with no failures.

Never put the API key on a command line, in `bash -x` output, in `providers.json`, or in a file other than the private cache. Keep `set +x` at the top of every script that handles the key. Never commit `config.json`; it holds subscription, vault and tunnel names. Use only invented `DEMO_*` values in tests. Never add `--allow-anonymous` to the tunnel.

Changes to vLLM flags or effort levels need an end-to-end test on a GPU server (see [verification](docs/verification.md#manual-end-to-end-tests)); record the result in the active plan.
