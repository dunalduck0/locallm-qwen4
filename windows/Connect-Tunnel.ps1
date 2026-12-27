<#
.SYNOPSIS
Connects to the private Dev Tunnel; the server is at http://localhost:<port> while this runs.
#>
. (Join-Path $PSScriptRoot 'Common.ps1')
if (-not (Get-Command devtunnel -ErrorAction SilentlyContinue)) { throw 'devtunnel not found. Run Setup-Client.ps1 first.' }
Write-Host "Connecting to $($Config.tunnel_id); the server is at http://localhost:$Port while this runs."
devtunnel connect $Config.tunnel_id
