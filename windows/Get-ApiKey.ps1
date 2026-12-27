<#
.SYNOPSIS
Prints the vLLM API key from Azure Key Vault (config.json "key_vault").
.DESCRIPTION
Used as Copilot CLI's apiKeyCommand. The key is cached for QWEN4_KEY_CACHE_TTL seconds (default 3600),
encrypted with Windows DPAPI for the current user, so Copilot doesn't call Azure on every request.
#>
param([switch]$Refresh)
. (Join-Path $PSScriptRoot 'Common.ps1')

$ttl = if ($env:QWEN4_KEY_CACHE_TTL) { [int]$env:QWEN4_KEY_CACHE_TTL } else { 3600 }
if (-not $Refresh -and (Test-Path $KeyCacheFile)) {
    $age = ((Get-Date) - (Get-Item $KeyCacheFile).LastWriteTime).TotalSeconds
    if ($age -lt $ttl) {
        $secure = Get-Content -Raw $KeyCacheFile | ConvertTo-SecureString
        [Console]::Out.WriteLine([System.Net.NetworkCredential]::new('', $secure).Password)
        exit 0
    }
}

$key = Invoke-Native { az keyvault secret show --vault-name $Config.key_vault.name --name $Config.key_vault.secret_name --query value -o tsv }
if ($LASTEXITCODE -ne 0 -or -not $key) {
    [Console]::Error.WriteLine("Get-ApiKey: cannot read the secret from Key Vault $($Config.key_vault.name) (run 'az login'?)")
    exit 1
}
$key = $key.Trim()
New-Item -ItemType Directory -Force -Path $KeyCacheDir | Out-Null
ConvertTo-SecureString $key -AsPlainText -Force | ConvertFrom-SecureString | Set-Content -NoNewline $KeyCacheFile
[Console]::Out.WriteLine($key)
