param([string]$Tag)
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$pubspec = Get-Content -LiteralPath (Join-Path $projectRoot 'pubspec.yaml') -Raw
if ($pubspec -notmatch '(?m)^version:\s*(\d+\.\d+\.\d+)\+\d+\s*$') { throw 'Invalid application version.' }
$version = $Matches[1]
$info = Get-Content -LiteralPath (Join-Path $projectRoot 'lib/core/app_info.dart') -Raw
$launcher = Get-Content -LiteralPath (Join-Path $projectRoot 'tools/SingleFileLauncher.cs') -Raw
if ($info -notmatch ("version = '" + [regex]::Escape($version) + "';")) { throw 'Dart version differs from pubspec.' }
if ($launcher -notmatch ('AssemblyFileVersion\("' + [regex]::Escape($version) + '\.0"\)')) { throw 'Launcher version differs from pubspec.' }
if ($Tag -and $Tag -ne ('v' + $version)) { throw 'Release tag differs from application version.' }
Write-Output "Version $version verified."
