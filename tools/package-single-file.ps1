param(
  [string]$Configuration = "Release"
)

$ErrorActionPreference = "Stop"
& (Join-Path $PSScriptRoot 'check-version.ps1')
$projectRoot = Split-Path -Parent $PSScriptRoot
$releaseDirectory = Join-Path $projectRoot "build\windows\x64\runner\$Configuration"
$outputDirectory = Join-Path $projectRoot "dist"
$payloadPath = Join-Path ([IO.Path]::GetTempPath()) "PortPilot.Payload.$PID.zip"
$launcherSource = Join-Path $PSScriptRoot "SingleFileLauncher.cs"
$iconPath = Join-Path $projectRoot "windows\runner\resources\app_icon.ico"
$outputPath = Join-Path $outputDirectory "PortPilot.exe"
$compiler = Join-Path $env:WINDIR "Microsoft.NET\Framework64\v4.0.30319\csc.exe"

if (-not (Test-Path -LiteralPath (Join-Path $releaseDirectory "port_pilot.exe"))) {
  throw "Release build not found: $releaseDirectory"
}
if (-not (Test-Path -LiteralPath $compiler)) {
  throw "C# compiler not found: $compiler"
}

New-Item -ItemType Directory -Path $outputDirectory -Force | Out-Null
$helperOutput = Join-Path $releaseDirectory 'PortPilot.UpdateHelper.exe'
& $compiler /nologo /target:winexe /optimize+ `
  /out:$helperOutput `
  /reference:System.Windows.Forms.dll `
  (Join-Path $PSScriptRoot 'UpdateHelper.cs')
if ($LASTEXITCODE -ne 0) { throw 'Update helper compilation failed.' }
if (Test-Path -LiteralPath $payloadPath) { Remove-Item -LiteralPath $payloadPath -Force }
Compress-Archive -Path (Join-Path $releaseDirectory "*") -DestinationPath $payloadPath -CompressionLevel Optimal

& $compiler /nologo /target:winexe /optimize+ /out:$outputPath `
  /win32icon:$iconPath `
  /reference:System.IO.Compression.dll `
  /reference:System.IO.Compression.FileSystem.dll `
  /reference:System.Windows.Forms.dll `
  /resource:"$payloadPath,PortPilot.Payload.zip" `
  $launcherSource
if ($LASTEXITCODE -ne 0) { throw "Single-file launcher compilation failed." }

Remove-Item -LiteralPath $payloadPath -Force
Write-Host "Created $outputPath"
