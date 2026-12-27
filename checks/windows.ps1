# Windows-only checks for the client scripts, with fake az/devtunnel commands. Run under both
# Windows PowerShell 5.1 and PowerShell 7:  powershell -File checks\windows.ps1 ; pwsh -File checks\windows.ps1
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$work = Join-Path ([IO.Path]::GetTempPath()) ("qwen4-check-" + [guid]::NewGuid())
$fakeKey = 'DEMO_KEY_0123456789abcdef0123456789abcdef01234567'
$failed = 0
function Check($name, [bool]$ok) {
    if ($ok) { Write-Host "ok   - $name" } else { Write-Host "FAIL - $name"; $script:failed++ }
}

try {
    New-Item -ItemType Directory -Path "$work\repo\windows", "$work\bin", "$work\appdata" | Out-Null
    Copy-Item "$root\windows\*.ps1" "$work\repo\windows\"
    $cfg = Get-Content -Raw "$root\config.example.json" | ConvertFrom-Json
    $cfg.tunnel_id = 'demo-tunnel'; $cfg.key_vault.name = 'kv-demo'
    $cfg | ConvertTo-Json -Depth 5 | Set-Content "$work\repo\config.json"

    Set-Content "$work\bin\az.cmd" "@echo off`r`necho az %* >> `"$work\az.log`"`r`nif `"%1 %2 %3`"==`"keyvault secret show`" echo $fakeKey`r`nexit /b 0"
    Set-Content "$work\bin\devtunnel.cmd" "@echo off`r`nif `"%1 %2`"==`"user show`" echo Logged in as demo using GitHub.`r`nexit /b 0"
    $env:PATH = "$work\bin;$env:PATH"
    $env:LOCALAPPDATA = "$work\appdata"
    $providers = "$work\providers.json"
    '{"providers":[{"name":"other","baseUrl":"http://x/v1"}],"models":[{"id":"m","provider":"other"}]}' | Set-Content $providers
    $env:COPILOT_PROVIDERS_CONFIG = $providers

    $setupOutput = & "$work\repo\windows\Setup-Client.ps1" -SkipInstall *>&1 | Out-String
    Check 'setup does not print the key' (-not ($setupOutput -match $fakeKey))
    $bytes = [IO.File]::ReadAllBytes($providers)
    Check 'providers.json has no BOM' (-not ($bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB))
    $p = Get-Content -Raw $providers | ConvertFrom-Json
    Check 'other providers kept' ((@($p.providers.name) -join ',') -eq 'other,vllm-qwen4')
    Check 'apiKeyCommand runs Get-ApiKey.ps1' ($p.providers[1].apiKeyCommand -like '*Get-ApiKey.ps1*')
    Check 'effort levels' ((@($p.models[1].capabilities.supports.reasoning_effort) -join ',') -eq 'minimal,low,high,xhigh')
    Check 'key not in providers.json' (-not ((Get-Content -Raw $providers) -match $fakeKey))

    $cache = "$work\appdata\locallm-qwen4\api_key.dpapi"
    Check 'cache written' (Test-Path $cache)
    Check 'cache is encrypted (DPAPI)' (-not ((Get-Content -Raw $cache) -match $fakeKey))

    Remove-Item "$work\az.log" -ErrorAction SilentlyContinue
    $captured = & "$work\repo\windows\Get-ApiKey.ps1"
    Check 'Get-ApiKey output can be captured' ($captured -eq $fakeKey)
    # Run apiKeyCommand the way a shell would, from a .cmd file, to avoid PowerShell argument quoting.
    Set-Content "$work\run-key.cmd" "@echo off`r`n$($p.providers[1].apiKeyCommand)"
    $key = (& "$work\run-key.cmd" | Out-String).Trim()
    Check 'apiKeyCommand prints the key' ($key -eq $fakeKey)
    Check 'apiKeyCommand used the cache' (-not (Test-Path "$work\az.log"))
}
finally {
    Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
}
Write-Host "$failed failed"
exit $failed
