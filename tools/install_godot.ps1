$ErrorActionPreference = 'Stop'
$releaseTag = '4.7.2-stable'
$engineDirectory = 'D:\GODOT\4.7.2-stable'
$downloadDirectory = 'D:\GODOT\downloads'
$release = Invoke-RestMethod -Uri "https://api.github.com/repos/godotengine/godot-builds/releases/tags/$releaseTag" -Headers @{ 'User-Agent' = 'Godot-Motorcycle-Input-Lab' } -TimeoutSec 30
$asset = $release.assets | Where-Object { $_.name -eq 'Godot_v4.7.2-stable_win64.exe.zip' }
if (-not $asset -or $asset.digest -notmatch '^sha256:([0-9a-f]{64})$') { throw 'Official release asset or checksum is missing.' }
$expectedHash = $Matches[1]
New-Item -ItemType Directory -Path $engineDirectory, $downloadDirectory -Force | Out-Null
$archivePath = Join-Path $downloadDirectory $asset.name
if (-not (Test-Path -LiteralPath $archivePath)) {
    Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $archivePath -TimeoutSec 240
}
$actualHash = (Get-FileHash -LiteralPath $archivePath -Algorithm SHA256).Hash
if ($actualHash -ne $expectedHash) { throw 'Downloaded archive does not match the official SHA256 checksum.' }
if (-not (Test-Path -LiteralPath (Join-Path $engineDirectory 'Godot_v4.7.2-stable_win64.exe'))) {
    Expand-Archive -LiteralPath $archivePath -DestinationPath $engineDirectory
}
[System.IO.File]::WriteAllText((Join-Path $engineDirectory '_sc_'), '')
$installationRecord = [ordered]@{
    version = $releaseTag
    published_at = $release.published_at
    release_url = $release.html_url
    asset_url = $asset.browser_download_url
    sha256 = $actualHash.ToLowerInvariant()
    install_directory = $engineDirectory
    portable_mode = $true
    previous_engine = 'D:\Godot_v3.3.3-stable_win64.exe\Godot_v3.3.3-stable_win64.exe'
}
$installationRecord | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $engineDirectory 'installation.json') -Encoding utf8
& (Join-Path $engineDirectory 'Godot_v4.7.2-stable_win64_console.exe') --version
Get-AuthenticodeSignature -LiteralPath (Join-Path $engineDirectory 'Godot_v4.7.2-stable_win64.exe') | Select-Object Status, @{ Name = 'Signer'; Expression = { $_.SignerCertificate.Subject } }
