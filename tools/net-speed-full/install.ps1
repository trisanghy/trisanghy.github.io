$ErrorActionPreference = "Stop"
Write-Host "Fetching latest Win11Netspeed Full release..." -ForegroundColor Cyan
$releases = Invoke-RestMethod -Uri "https://api.github.com/repos/trisanghy/trisanghy.github.io/releases?per_page=30" -Headers @{ "User-Agent" = "Win11NetspeedFull-Installer" }
$rel = $releases | Where-Object { $_.tag_name -like "win11netspeed-full-v*" -and -not $_.draft } | Select-Object -First 1
if (-not $rel) { throw "No Win11Netspeed Full release found." }

$arch = if ($env:PROCESSOR_ARCHITECTURE -eq "ARM64") { "win-arm64.exe" } else { "win-x64.exe" }
$asset = $rel.assets | Where-Object { $_.name -like "*$arch" } | Select-Object -First 1
if (-not $asset) { $asset = $rel.assets | Where-Object { $_.name -like "*win-x64.exe" } | Select-Object -First 1 }
$shaAsset = $rel.assets | Where-Object { $_.name -eq "SHA256SUMS" } | Select-Object -First 1

$installDir = Join-Path $env:LOCALAPPDATA "Programs\Win11NetspeedFull"
New-Item -ItemType Directory -Force -Path $installDir | Out-Null
$targetExe = Join-Path $installDir "Win11NetspeedFull.exe"
$tempExe = Join-Path $env:TEMP ("Win11NetspeedFull-" + [guid]::NewGuid().ToString("N") + ".exe")

Write-Host "Downloading $($asset.name) ($($rel.tag_name))..." -ForegroundColor Cyan
Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $tempExe

if ($shaAsset) {
    $shaText = (Invoke-WebRequest -Uri $shaAsset.browser_download_url -UseBasicParsing).Content
    $expected = ($shaText -split "`n" | Where-Object { $_ -match [regex]::Escape($asset.name) } | Select-Object -First 1) -split "\s+" | Select-Object -First 1
    if ($expected) {
        $actual = (Get-FileHash -Path $tempExe -Algorithm SHA256).Hash
        if ($actual -ne $expected) {
            Remove-Item $tempExe -Force -ErrorAction SilentlyContinue
            throw "SHA-256 verification failed! Expected $expected, got $actual."
        }
        Write-Host "SHA-256 verified OK." -ForegroundColor Green
    }
}

Stop-Process -Name "Win11NetspeedFull" -Force -ErrorAction SilentlyContinue
Start-Sleep -Milliseconds 400
Move-Item -Path $tempExe -Destination $targetExe -Force

try {
    $startMenu = Join-Path $env:APPDATA "Microsoft\Windows\Start Menu\Programs"
    $ws = New-Object -ComObject WScript.Shell
    $sc = $ws.CreateShortcut((Join-Path $startMenu "Win11Netspeed Full.lnk"))
    $sc.TargetPath = $targetExe
    $sc.WorkingDirectory = $installDir
    $sc.Description = "Win11Netspeed Full - Network & Hardware Monitor"
    $sc.Save()
} catch {}

Write-Host "Installed to $targetExe. Launching Win11Netspeed Full..." -ForegroundColor Green
Start-Process -FilePath $targetExe -Verb RunAs
