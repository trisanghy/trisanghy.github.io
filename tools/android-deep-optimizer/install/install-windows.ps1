$ErrorActionPreference = "Stop"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$Repo = "trisanghy/trisanghy.github.io"
$AssetName = "AndroidDeepOptimizer-Windows-x64.exe"
$InstallDir = Join-Path $env:LOCALAPPDATA "AndroidDeepOptimizer"
$ExePath = Join-Path $InstallDir "AndroidDeepOptimizer.exe"

Write-Host "Dang tim ban phat hanh moi nhat cho Windows..." -ForegroundColor Cyan
$Releases = Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/releases" -Headers @{ "User-Agent" = "AndroidDeepOptimizer-Installer" }
$Rel = $Releases | Where-Object { $_.tag_name -like "android-deep-optimizer-v*" } | Select-Object -First 1
$Tag = if ($Rel) { $Rel.tag_name } else { "android-deep-optimizer-v1.0.0" }

$DownloadUrl = "https://github.com/$Repo/releases/download/$Tag/$AssetName"
New-Item -ItemType Directory -Force -Path $InstallDir | Out-Null

Write-Host "Dang tai $AssetName ($Tag)..." -ForegroundColor Cyan
Invoke-WebRequest -Uri $DownloadUrl -OutFile $ExePath -UseBasicParsing

# Create Desktop & Start Menu shortcuts
$WshShell = New-Object -ComObject WScript.Shell
foreach ($Dir in @([Environment]::GetFolderPath("Desktop"), (Join-Path $env:APPDATA "Microsoft\Windows\Start Menu\Programs"))) {
    $Lnk = $WshShell.CreateShortcut((Join-Path $Dir "Android Deep Optimizer.lnk"))
    $Lnk.TargetPath = $ExePath
    $Lnk.WorkingDirectory = $InstallDir
    $Lnk.Save()
}

Write-Host "Cai dat thanh cong ($Tag) tai $ExePath! Dang mo ung dung..." -ForegroundColor Green
Start-Process -FilePath $ExePath
