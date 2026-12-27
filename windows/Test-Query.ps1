<#
.SYNOPSIS
Sends one chat request to the server (through Connect-Tunnel.ps1) and prints the reasoning and answer.
.EXAMPLE
.\Test-Query.ps1 -Prompt "Explain MoE in 3 sentences" -Effort high
#>
param(
    [string]$Prompt = 'What is 17 times 23?',
    [ValidateSet('xhigh', 'high', 'low', 'off')][string]$Effort = 'low',
    [string]$BaseUrl,
    [int]$MaxTokens = 2048
)
. (Join-Path $PSScriptRoot 'Common.ps1')
if (-not $BaseUrl) { $BaseUrl = "http://localhost:$Port" }

$key = & (Join-Path $PSScriptRoot 'Get-ApiKey.ps1')
if ($LASTEXITCODE -ne 0) { exit 1 }
$headers = @{ Authorization = "Bearer $key" }

Invoke-RestMethod "$BaseUrl/health" -TimeoutSec 5 | Out-Null
Write-Host "== Server OK at $BaseUrl"

$body = @{
    model                = $Config.served_model_name
    messages             = @(@{ role = 'user'; content = $Prompt })
    max_tokens           = $MaxTokens
    chat_template_kwargs = @{ reasoning_effort = $Effort }
} | ConvertTo-Json -Depth 5
$sw = [Diagnostics.Stopwatch]::StartNew()
$r = Invoke-RestMethod "$BaseUrl/v1/chat/completions" -Method Post -Headers $headers -ContentType 'application/json' -Body $body -TimeoutSec 600
$sw.Stop()

$m = $r.choices[0].message
$reasoning = if ($m.reasoning) { $m.reasoning } elseif ($m.reasoning_content) { $m.reasoning_content } else { '(none)' }
Write-Host "`n--- Reasoning"; Write-Host $reasoning
Write-Host "`n--- Answer"; Write-Host $m.content
Write-Host "`n--- Stats"
Write-Host ("tokens: prompt={0} completion={1}  time: {2:N2}s" -f $r.usage.prompt_tokens, $r.usage.completion_tokens, $sw.Elapsed.TotalSeconds)
