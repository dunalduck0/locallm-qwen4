<#
.SYNOPSIS
One-time Windows client setup: installs devtunnel and Azure CLI, signs in, and adds the model to
Copilot CLI's providers.json (the key is fetched from Key Vault by Get-ApiKey.ps1, never stored in the file).
.PARAMETER SkipInstall
Don't install devtunnel / Azure CLI with winget.
#>
param([switch]$SkipInstall)
. (Join-Path $PSScriptRoot 'Common.ps1')

function Install-IfMissing($command, $wingetId) {
    if (Get-Command $command -ErrorAction SilentlyContinue) { return }
    if ($SkipInstall) { throw "$command not found." }
    Write-Host "Installing $wingetId..."
    winget install --id $wingetId -e --accept-source-agreements --accept-package-agreements
    $env:PATH = [Environment]::GetEnvironmentVariable('PATH', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('PATH', 'User')
    if (-not (Get-Command $command -ErrorAction SilentlyContinue)) { throw "$command still not found; open a new terminal and re-run." }
}

Install-IfMissing devtunnel 'Microsoft.devtunnel'
Install-IfMissing az 'Microsoft.AzureCLI'

Invoke-Native { az account show -o none 2>$null }
if ($LASTEXITCODE -ne 0) { Write-Host 'Sign in to Azure (same account that owns the Key Vault):'; Invoke-Native { az login -o none } }
if (-not ((Invoke-Native { devtunnel user show 2>$null }) -match '^Logged in')) { Write-Host 'Sign in to Dev Tunnels with GitHub:'; Invoke-Native { devtunnel user login -g } }

& (Join-Path $PSScriptRoot 'Get-ApiKey.ps1') -Refresh | Out-Null
if ($LASTEXITCODE -ne 0) { exit 1 }
Write-Host "Key Vault access OK ($($Config.key_vault.name))."

$providerName = $Config.copilot.provider_name
$efforts = if ($Config.copilot.reasoning_efforts) { @($Config.copilot.reasoning_efforts) } else { @('minimal', 'low', 'high', 'xhigh') }
$keyScript = Join-Path $PSScriptRoot 'Get-ApiKey.ps1'
# Copilot runs the key helper with the same PowerShell that ran this setup (pwsh 7+ or Windows PowerShell 5.1).
$psExe = (Get-Process -Id $PID).Path
$provider = [ordered]@{
    name          = $providerName
    type          = 'openai'
    baseUrl       = "http://localhost:$Port/v1"
    apiKeyCommand = "`"$psExe`" -NoProfile -ExecutionPolicy Bypass -File `"$keyScript`""
}
$model = [ordered]@{
    id              = $Config.served_model_name
    provider        = $providerName
    maxPromptTokens = [int]$Config.max_model_len - [int]$Config.copilot.max_output_tokens
    maxOutputTokens = [int]$Config.copilot.max_output_tokens
    capabilities    = @{ supports = [ordered]@{ toolCalls = $true; streaming = $true; reasoning_effort = $efforts } }
}

# Merge: replace this provider's entries, keep everything else.
$existing = if (Test-Path $ProvidersFile) { Get-Content -Raw $ProvidersFile | ConvertFrom-Json } else { $null }
$providers = @($existing.providers | Where-Object { $_ -and $_.name -ne $providerName }) + $provider
$models = @($existing.models | Where-Object { $_ -and $_.provider -ne $providerName }) + $model
if (Test-Path $ProvidersFile) { Copy-Item $ProvidersFile "$ProvidersFile.bak" -Force }
New-Item -ItemType Directory -Force -Path (Split-Path $ProvidersFile) | Out-Null
$json = [ordered]@{ providers = $providers; models = $models } | ConvertTo-Json -Depth 10
# UTF-8 without BOM (Windows PowerShell 5.1's -Encoding utf8 would add one).
[IO.File]::WriteAllText($ProvidersFile, $json, [Text.UTF8Encoding]::new($false))

Write-Host "Updated $ProvidersFile"
Write-Host "Next: run .\Connect-Tunnel.ps1 (keep it open), then: copilot --model $providerName/$($Config.served_model_name)"
