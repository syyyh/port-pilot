param([Parameter(Mandatory = $true)][string]$Version)
$ErrorActionPreference = 'Stop'
$changelog = Get-Content -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) 'CHANGELOG.md') -Raw -Encoding UTF8
$pattern = '(?ms)^## ' + [regex]::Escape($Version) + '\r?\n(.*?)(?=^## |\z)'
$entry = [regex]::Match($changelog, $pattern)
if (-not $entry.Success) { throw "Missing release notes for $Version" }
$entry.Groups[1].Value.Trim()
