$ErrorActionPreference = 'Stop'
$motoProjectDirectory = Split-Path -Parent $PSScriptRoot
$motoEngine = 'D:\GODOT\4.7.2-stable\Godot_v4.7.2-stable_win64_console.exe'
foreach ($motoSubdirectory in @('tmp', 'logs', 'appdata', 'localappdata')) {
    New-Item -ItemType Directory -Path (Join-Path $motoProjectDirectory ".runtime\$motoSubdirectory") -Force | Out-Null
}
$env:TEMP = Join-Path $motoProjectDirectory '.runtime\tmp'
$env:TMP = $env:TEMP
$env:APPDATA = Join-Path $motoProjectDirectory '.runtime\appdata'
$env:LOCALAPPDATA = Join-Path $motoProjectDirectory '.runtime\localappdata'
$motoCheckStart = Get-Date
& $motoEngine --headless --path $motoProjectDirectory --quit-after 600 --log-file (Join-Path $motoProjectDirectory '.runtime\logs\tests.log') --script 'res://tests/run_tests.gd' -- --testing
if ($LASTEXITCODE -ne 0) { throw 'Input laboratory tests failed.' }
$motoResultPath = Join-Path $motoProjectDirectory '.runtime\test-results.json'
if (-not (Test-Path -LiteralPath $motoResultPath) -or (Get-Item -LiteralPath $motoResultPath).LastWriteTime -lt $motoCheckStart) { throw 'The test runner did not finish writing results.' }
$motoResults = Get-Content -LiteralPath $motoResultPath -Raw | ConvertFrom-Json
if ($motoResults.status -ne 'passed') { throw 'Input laboratory assertions failed.' }
& $motoEngine --headless --path $motoProjectDirectory --log-file (Join-Path $motoProjectDirectory '.runtime\logs\smoke.log') res://main.tscn -- --smoke-test --testing
if ($LASTEXITCODE -ne 0) { throw 'Input laboratory startup check failed.' }
