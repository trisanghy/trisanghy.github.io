$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

if (-not [Environment]::Is64BitOperatingSystem) {
    throw 'Xiaoxin Keyboard Light yêu cầu Windows 64-bit (x64 hoặc ARM64).'
}

function Stop-RunningApp {
    $running = @(Get-Process -Name 'XiaoxinKbdLight' -ErrorAction SilentlyContinue)
    foreach ($p in $running) {
        if (-not $p.HasExited) {
            try { [void]$p.CloseMainWindow() } catch {}
        }
    }
    $deadline = (Get-Date).AddSeconds(10)
    do {
        $remaining = @(Get-Process -Name 'XiaoxinKbdLight' -ErrorAction SilentlyContinue)
        if ($remaining.Count -eq 0) { return }
        Start-Sleep -Milliseconds 200
    } while ((Get-Date) -lt $deadline)
    foreach ($p in $remaining) {
        try { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue } catch {}
    }
    Start-Sleep -Milliseconds 300
}

$repo = 'trisanghy/trisanghy.github.io'
$headers = @{ 'User-Agent' = 'XiaoxinKbdLight-Installer'; 'Cache-Control' = 'no-cache' }

Write-Host 'Đang kiểm tra bản phát hành mới nhất của Đèn Bàn Phím Xiaoxin...' -ForegroundColor Cyan
$releases = Invoke-RestMethod -Uri "https://api.github.com/repos/$repo/releases?per_page=30" -Headers $headers
$rel = $releases | Where-Object { -not $_.draft -and $_.tag_name -match '^xiaoxin-kbd-light-v\d+\.\d+\.\d+$' } | Select-Object -First 1
if (-not $rel) {
    throw 'Không tìm thấy bản phát hành xiaoxin-kbd-light trên GitHub Releases.'
}

$arch = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64' -or $env:PROCESSOR_ARCHITEW6432 -eq 'ARM64') { 'arm64' } else { 'amd64' }
$assetName = "XiaoxinKbdLight-windows-$arch.exe"
$exeAsset = $rel.assets | Where-Object { $_.name -eq $assetName -and $_.size -gt 0 } | Select-Object -First 1
$sumAsset = $rel.assets | Where-Object { $_.name -eq 'SHA256SUMS.txt' -and $_.size -gt 0 } | Select-Object -First 1
if (-not $exeAsset) {
    throw "Không tìm thấy tệp $assetName trong bản phát hành $($rel.tag_name)."
}

$tmp = Join-Path ([IO.Path]::GetTempPath()) ('xiaoxin-kbd-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null

try {
    $dlExe = Join-Path $tmp $assetName
    Write-Host "Đang tải $assetName ($($rel.tag_name))..." -ForegroundColor Cyan
    Invoke-WebRequest -UseBasicParsing -Uri $exeAsset.browser_download_url -OutFile $dlExe

    if ((Get-Item -LiteralPath $dlExe).Length -ne [long]$exeAsset.size) {
        throw 'Kích thước file tải về không khớp.'
    }

    if ($sumAsset) {
        $dlSum = Join-Path $tmp 'SHA256SUMS.txt'
        Invoke-WebRequest -UseBasicParsing -Uri $sumAsset.browser_download_url -OutFile $dlSum
        $actualHash = (Get-FileHash -LiteralPath $dlExe -Algorithm SHA256).Hash.ToLowerInvariant()
        $expectedLine = Get-Content -LiteralPath $dlSum | Where-Object { $_ -match ("\s+" + [regex]::Escape($assetName) + '$') } | Select-Object -First 1
        if ($expectedLine) {
            $expectedHash = ($expectedLine -split '\s+')[0].ToLowerInvariant()
            if ($actualHash -ne $expectedHash) {
                throw "SHA-256 không khớp! Kỳ vọng: $expectedHash, Thực tế: $actualHash"
            }
            Write-Host "Xác thực SHA-256 hợp lệ: $actualHash" -ForegroundColor Green
        }
    }

    Stop-RunningApp

    $installDir = Join-Path $env:LOCALAPPDATA 'Programs\XiaoxinKbdLight'
    New-Item -ItemType Directory -Path $installDir -Force | Out-Null
    $targetExe = Join-Path $installDir 'XiaoxinKbdLight.exe'
    Copy-Item -LiteralPath $dlExe -Destination $targetExe -Force
    Unblock-File -LiteralPath $targetExe -ErrorAction SilentlyContinue

    $ws = New-Object -ComObject WScript.Shell
    $shortcutName = 'Đèn Bàn Phím Xiaoxin.lnk'

    # Start Menu shortcut
    $programsDir = [Environment]::GetFolderPath('Programs')
    if ($programsDir) {
        $startLink = Join-Path $programsDir $shortcutName
        $sc = $ws.CreateShortcut($startLink)
        $sc.TargetPath = $targetExe
        $sc.WorkingDirectory = $installDir
        $sc.IconLocation = "$targetExe,0"
        $sc.Description = 'Điều khiển & lên lịch đèn bàn phím Lenovo Xiaoxin 14 Pro'
        $sc.Save()
    }

    # Desktop shortcut
    $desktopDir = [Environment]::GetFolderPath('DesktopDirectory')
    if ($desktopDir -and (Test-Path -LiteralPath $desktopDir)) {
        $deskLink = Join-Path $desktopDir $shortcutName
        $sc = $ws.CreateShortcut($deskLink)
        $sc.TargetPath = $targetExe
        $sc.WorkingDirectory = $installDir
        $sc.IconLocation = "$targetExe,0"
        $sc.Description = 'Điều khiển & lên lịch đèn bàn phím Lenovo Xiaoxin 14 Pro'
        $sc.Save()
    }

    Write-Host ''
    Write-Host "Cài đặt thành công ($($rel.tag_name))!" -ForegroundColor Green
    Write-Host "Đường dẫn: $targetExe" -ForegroundColor Gray
    Start-Process -FilePath $targetExe
}
finally {
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
