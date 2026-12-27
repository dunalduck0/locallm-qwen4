# Dot-sourced by the Windows client scripts: loads ..\config.json.
$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Parent $PSScriptRoot
$ConfigFile = if ($env:QWEN4_CONFIG) { $env:QWEN4_CONFIG } else { Join-Path $RepoRoot 'config.json' }
if (-not (Test-Path $ConfigFile)) {
    throw "config: $ConfigFile not found. Copy config.json from the server (or fill in config.example.json)."
}
$Config = Get-Content -Raw $ConfigFile | ConvertFrom-Json
foreach ($v in @($Config.tunnel_id, $Config.key_vault.name, $Config.key_vault.secret_name, $Config.served_model_name)) {
    if (-not $v -or "$v" -match '^<.*>$') { throw "config: $ConfigFile still has a missing or <placeholder> value." }
}
$Port = [int]$Config.port
$CopilotHome = if ($env:COPILOT_HOME) { $env:COPILOT_HOME } else { Join-Path $HOME '.copilot' }
$ProvidersFile = if ($env:COPILOT_PROVIDERS_CONFIG) { $env:COPILOT_PROVIDERS_CONFIG } else { Join-Path $CopilotHome 'providers.json' }
$LocalAppData = if ($env:LOCALAPPDATA) { $env:LOCALAPPDATA } else { [Environment]::GetFolderPath('LocalApplicationData') }
$KeyCacheDir = Join-Path $LocalAppData 'locallm-qwen4'
$KeyCacheFile = Join-Path $KeyCacheDir 'api_key.dpapi'

# Run a native command without Windows PowerShell 5.1 turning its stderr output into a terminating error.
function Invoke-Native([scriptblock]$Command) {
    $saved = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try { & $Command } finally { $ErrorActionPreference = $saved }
}
