param(
    [switch]$LiteRuntime,
    [switch]$Net48,
    [switch]$Standalone,
    [ValidateSet("", "lite-runtime", "net48", "standalone")]
    [string]$Mode = ""
)

$ErrorActionPreference = "Stop"

# Resolve edition mode (default: smart lite-runtime that auto-installs .NET 8 Desktop Runtime if missing)
if (-not $Mode) {
    if ($env:NETSPEED_MODE) { $Mode = $env:NETSPEED_MODE.Trim().ToLowerInvariant() }
    elseif ($Net48 -or $env:NETSPEED_NET48 -eq "1") { $Mode = "net48" }
    elseif ($Standalone -or $env:NETSPEED_STANDALONE -eq "1") { $Mode = "standalone" }
    elseif ($LiteRuntime -or $env:NETSPEED_LITE -eq "1") { $Mode = "lite-runtime" }
    else { $Mode = "lite-runtime" }
}

$rid = if ($env:PROCESSOR_ARCHITECTURE -eq "ARM64") { "win-arm64" } else { "win-x64" }

function Test-DotNet8DesktopRuntime {
    param([string]$Arch)
    $dotnetRoot = Join-Path $env:ProgramFiles "dotnet\shared\Microsoft.WindowsDesktop.App"
    if (Test-Path $dotnetRoot) {
        $v8 = Get-ChildItem -Path $dotnetRoot -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -like "8.*" }
        if ($v8) { return $true }
    }
    try {
        $out = & dotnet --list-runtimes 2>$null
        if ($out -and ($out | Where-Object { $_ -match "Microsoft\.WindowsDesktop\.App\s+8\." })) {
            return $true
        }
    } catch {}
    return $false
}

function Install-DotNet8DesktopRuntime {
    param([string]$Rid)
    Write-Host ".NET 8 Desktop Runtime not detected. Installing official Microsoft .NET 8 Desktop Runtime ($Rid)..." -ForegroundColor Yellow

    # 1. Try winget first (built into Windows 11)
    if (Get-Command winget -ErrorAction SilentlyContinue) {
        try {
            $wingetArch = if ($Rid -eq "win-arm64") { "arm64" } else { "x64" }
            Write-Host "Installing via winget (Microsoft.DotNet.DesktopRuntime.8, $wingetArch)..." -ForegroundColor Cyan
            $p = Start-Process -FilePath "winget" -ArgumentList @(
                "install", "--id", "Microsoft.DotNet.DesktopRuntime.8",
                "--exact", "--architecture", $wingetArch, "--silent",
                "--accept-package-agreements", "--accept-source-agreements"
            ) -Wait -PassThru -NoNewWindow
            if ($p.ExitCode -eq 0 -and (Test-DotNet8DesktopRuntime -Arch $Rid)) {
                Write-Host ".NET 8 Desktop Runtime installed via winget." -ForegroundColor Green
                return $true
            }
        } catch {
            Write-Host "winget install failed ($($_.Exception.Message)), trying official Microsoft download..." -ForegroundColor Yellow
        }
    }

    # 2. Fallback: fetch exact latest official installer from Microsoft release metadata JSON
    try {
        $metaUrl = "https://builds.dotnet.microsoft.com/dotnet/release-metadata/8.0/releases.json"
        $meta = Invoke-RestMethod -Uri $metaUrl -Headers @{ "User-Agent" = "Win11NetspeedFull-Installer" }
        $latestVer = $meta.'latest-release'
        $latestRel = $meta.releases | Where-Object { $_.'release-version' -eq $latestVer } | Select-Object -First 1
        $fileEntry = $latestRel.windowsdesktop.files | Where-Object { $_.rid -eq $Rid -and $_.name -like "windowsdesktop-runtime-*.exe" } | Select-Object -First 1
        if ($fileEntry -and $fileEntry.url) {
            $rtInstaller = Join-Path $env:TEMP ("dotnet8-desktop-runtime-$Rid-" + [guid]::NewGuid().ToString("N") + ".exe")
            Write-Host "Downloading $($fileEntry.name) from Microsoft..." -ForegroundColor Cyan
            Invoke-WebRequest -Uri $fileEntry.url -OutFile $rtInstaller
            if ($fileEntry.hash) {
                $actualHash = (Get-FileHash -Path $rtInstaller -Algorithm SHA512).Hash
                if ($actualHash -ne $fileEntry.hash) {
                    Remove-Item $rtInstaller -Force -ErrorAction SilentlyContinue
                    throw "Microsoft .NET 8 Runtime SHA-512 verification failed!"
                }
                Write-Host "Microsoft runtime SHA-512 verified OK." -ForegroundColor Green
            }
            Write-Host "Running .NET 8 Desktop Runtime silent installer..." -ForegroundColor Cyan
            $proc = Start-Process -FilePath $rtInstaller -ArgumentList "/install", "/quiet", "/norestart" -Verb RunAs -Wait -PassThru
            Remove-Item $rtInstaller -Force -ErrorAction SilentlyContinue
            if (($proc.ExitCode -eq 0 -or $proc.ExitCode -eq 3010) -and (Test-DotNet8DesktopRuntime -Arch $Rid)) {
                Write-Host ".NET 8 Desktop Runtime installed successfully." -ForegroundColor Green
                return $true
            }
        }
    } catch {
        Write-Host "Automatic .NET 8 Desktop Runtime installation failed: $($_.Exception.Message)" -ForegroundColor Yellow
    }
    return $false
}

if ($Mode -eq "lite-runtime") {
    if (-not (Test-DotNet8DesktopRuntime -Arch $rid)) {
        $installedRt = Install-DotNet8DesktopRuntime -Rid $rid
        if (-not $installedRt) {
            Write-Host "Falling back to .NET Framework 4.8 edition (~1.2 MB, built into Windows 11, zero runtime needed)..." -ForegroundColor Yellow
            $Mode = "net48"
        }
    } else {
        Write-Host ".NET 8 Desktop Runtime detected on this PC." -ForegroundColor Green
    }
}

$modeLabel = switch ($Mode) {
    "net48"        { ".NET Framework 4.8 (~1.2 MB, zero runtime install on Windows 11)" }
    "lite-runtime" { ".NET 8 Lite-Runtime (~2.3 MB, shared .NET 8 Desktop Runtime)" }
    "standalone"   { ".NET 8 Standalone (~60-65 MB, offline all-in-one)" }
}
Write-Host "Fetching latest Win11Netspeed Full release [$modeLabel]..." -ForegroundColor Cyan

$releases = Invoke-RestMethod -Uri "https://api.github.com/repos/trisanghy/trisanghy.github.io/releases?per_page=100" -Headers @{ "User-Agent" = "Win11NetspeedFull-Installer" }
$rel = $releases | Where-Object { $_.tag_name -like "win11netspeed-full-v*" -and -not $_.draft } | Select-Object -First 1
if (-not $rel) { throw "No Win11Netspeed Full release found." }

$suffix = switch ($Mode) {
    "net48"        { "win-net48.exe" }
    "lite-runtime" { "$rid-lite-runtime.exe" }
    "standalone"   { "$rid.exe" }
}

$asset = $rel.assets | Where-Object { $_.name -like "*-$suffix" } | Select-Object -First 1
if (-not $asset -and $Mode -eq "net48") {
    Write-Host ".NET 4.8 asset not found in $($rel.tag_name), falling back to standalone..." -ForegroundColor Yellow
    $asset = $rel.assets | Where-Object { $_.name -like "*-$rid.exe" } | Select-Object -First 1
}
if (-not $asset -and $Mode -eq "lite-runtime") {
    Write-Host "Lite-runtime asset not found in $($rel.tag_name), falling back to .NET 4.8 / standalone..." -ForegroundColor Yellow
    $asset = $rel.assets | Where-Object { $_.name -like "*-win-net48.exe" } | Select-Object -First 1
    if (-not $asset) { $asset = $rel.assets | Where-Object { $_.name -like "*-$rid.exe" } | Select-Object -First 1 }
}
if (-not $asset) { $asset = $rel.assets | Where-Object { $_.name -like "*-win-x64.exe" } | Select-Object -First 1 }
if (-not $asset) { throw "No compatible Windows binary found in $($rel.tag_name)." }

$shaAsset = $rel.assets | Where-Object { $_.name -eq "SHA256SUMS" } | Select-Object -First 1

$installDir = Join-Path $env:LOCALAPPDATA "Programs\Win11NetspeedFull"
New-Item -ItemType Directory -Force -Path $installDir | Out-Null
$targetExe = Join-Path $installDir "Win11NetspeedFull.exe"
$tempExe = Join-Path $env:TEMP ("Win11NetspeedFull-" + [guid]::NewGuid().ToString("N") + ".exe")

$sizeMb = [Math]::Round($asset.size / 1MB, 2)
Write-Host "Downloading $($asset.name) ($sizeMb MB, $($rel.tag_name))..." -ForegroundColor Cyan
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
