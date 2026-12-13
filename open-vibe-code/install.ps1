param([switch]$VerifyOnly)
& {
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $repo = 'trisanghy/trisanghy.github.io'
    $name = 'OpenVibeCode-Windows-x64.zip'
    $headers = @{ 'User-Agent' = 'OpenVibeCode-Installer'; Accept = 'application/vnd.github+json' }
    Write-Host 'Checking latest Open Vibe Code release...'
    $candidates = @()
    for ($page = 1; ; $page++) {
        # Windows PowerShell 5.1 can return the entire REST array as one pipeline item.
        # Decode the raw JSON into a variable before enumerating releases.
        $response = Invoke-WebRequest -UseBasicParsing -Headers $headers -Uri "https://api.github.com/repos/$repo/releases?per_page=100&page=$page" -TimeoutSec 30
        $decoded = ConvertFrom-Json -InputObject $response.Content
        $releases = @($decoded)
        Write-Host ("Found " + $releases.Count + " releases on page " + $page)
        foreach ($r in $releases) {
            if ($r.draft -eq $true) { continue }
            $tagMatch = [regex]::Match([string]$r.tag_name, '^ovc-v(\d{1,4}\.\d{1,4}\.\d{1,4})
            foreach ($a in $r.assets) {
                if ($a.name -eq $name -and $a.digest -match '^sha256:[0-9a-fA-F]{64}$' -and $a.size -gt 0 -and $a.size -le 100MB -and $a.browser_download_url -ceq "https://github.com/$repo/releases/download/$($r.tag_name)/$name") {
                    $candidates += [pscustomobject]@{ Version = $v; Asset = $a }
                }
            }
        }
        if ($releases.Count -lt 100) { break }
    }
    $latest = $candidates | Sort-Object Version -Descending | Select-Object -First 1
    if (!$latest) { throw 'No verified Windows release found. GitHub must return a Windows asset with SHA256, size and matching release URL.' }
    $v = $latest.Version.ToString()
    $a = $latest.Asset
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ("ovc-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory $tmp | Out-Null
    try {
        $zip = Join-Path $tmp $name
        Write-Host "Downloading v$v..."
        Invoke-WebRequest -UseBasicParsing -Headers $headers -Uri $a.browser_download_url -OutFile $zip -TimeoutSec 180
        if ((Get-Item $zip).Length -ne $a.size -or (Get-FileHash $zip -Algorithm SHA256).Hash -ne $a.digest.Substring(7)) { throw 'GitHub SHA256 verification failed.' }
        $stage = Join-Path $tmp 'app'
        Expand-Archive -LiteralPath $zip -DestinationPath $stage
        $exe = Join-Path $stage 'OpenVibeCode.exe'
        if (!(Test-Path -LiteralPath $exe -PathType Leaf)) { throw 'Executable missing from release.' }
        if ($VerifyOnly) { Write-Host "Verified v$v package (no install)."; return }
        # Do not interrupt an active coding session.
        if (Get-Process OpenVibeCode -ErrorAction SilentlyContinue) { throw 'Open Vibe Code is already running. Exit it from its menu before updating, then run the same command again.' }
        $root = Join-Path $env:LOCALAPPDATA 'Programs\OpenVibeCode'
        $target = Join-Path $root ("v" + $v + "-" + $a.digest.Substring(7,12))
        New-Item -ItemType Directory -Force $root | Out-Null
        if (!(Test-Path -LiteralPath $target)) { Move-Item -LiteralPath $stage -Destination $target }
        else {
            $existing = Join-Path $target 'OpenVibeCode.exe'
            if (!(Test-Path -LiteralPath $existing) -or (Get-FileHash $existing).Hash -ne (Get-FileHash $exe).Hash) { throw 'Existing installation differs from the verified package.' }
        }
        $exe = Join-Path $target 'OpenVibeCode.exe'
        $desktop = [Environment]::GetFolderPath('DesktopDirectory')
        $w = New-Object -ComObject WScript.Shell
        $s = $w.CreateShortcut((Join-Path $desktop 'Open Vibe Code.lnk'))
        $s.TargetPath = $exe
        $s.WorkingDirectory = $target
        $ico = Join-Path $target 'OpenVibeCode.ico'
        if (Test-Path $ico) { $s.IconLocation = "$ico,0" }
        $s.Save()
        Write-Host "Installed v$v. Opening Open Vibe Code..." -ForegroundColor Green
        Start-Process -FilePath $exe -WorkingDirectory $target
    } finally {
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}
)
            if (!$tagMatch.Success) { continue }
            $v = [version]$tagMatch.Groups[1].Value
            foreach ($a in $r.assets) {
                if ($a.name -eq $name -and $a.digest -match '^sha256:[0-9a-fA-F]{64}$' -and $a.size -gt 0 -and $a.size -le 100MB -and $a.browser_download_url -ceq "https://github.com/$repo/releases/download/$($r.tag_name)/$name") {
                    $candidates += [pscustomobject]@{ Version = $v; Asset = $a }
                }
            }
        }
        if ($releases.Count -lt 100) { break }
    }
    $latest = $candidates | Sort-Object Version -Descending | Select-Object -First 1
    if (!$latest) { throw 'No verified Windows release found.' }
    $v = $latest.Version.ToString()
    $a = $latest.Asset
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ("ovc-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory $tmp | Out-Null
    try {
        $zip = Join-Path $tmp $name
        Write-Host "Downloading v$v..."
        Invoke-WebRequest -UseBasicParsing -Headers $headers -Uri $a.browser_download_url -OutFile $zip -TimeoutSec 180
        if ((Get-Item $zip).Length -ne $a.size -or (Get-FileHash $zip -Algorithm SHA256).Hash -ne $a.digest.Substring(7)) { throw 'GitHub SHA256 verification failed.' }
        $stage = Join-Path $tmp 'app'
        Expand-Archive -LiteralPath $zip -DestinationPath $stage
        $exe = Join-Path $stage 'OpenVibeCode.exe'
        if (!(Test-Path -LiteralPath $exe -PathType Leaf)) { throw 'Executable missing from release.' }
        if ($VerifyOnly) { Write-Host "Verified v$v package (no install)."; return }
        # Do not interrupt an active coding session.
        if (Get-Process OpenVibeCode -ErrorAction SilentlyContinue) { throw 'Open Vibe Code is already running. Exit it from its menu before updating, then run the same command again.' }
        $root = Join-Path $env:LOCALAPPDATA 'Programs\OpenVibeCode'
        $target = Join-Path $root ("v" + $v + "-" + $a.digest.Substring(7,12))
        New-Item -ItemType Directory -Force $root | Out-Null
        if (!(Test-Path -LiteralPath $target)) { Move-Item -LiteralPath $stage -Destination $target }
        else {
            $existing = Join-Path $target 'OpenVibeCode.exe'
            if (!(Test-Path -LiteralPath $existing) -or (Get-FileHash $existing).Hash -ne (Get-FileHash $exe).Hash) { throw 'Existing installation differs from the verified package.' }
        }
        $exe = Join-Path $target 'OpenVibeCode.exe'
        $desktop = [Environment]::GetFolderPath('DesktopDirectory')
        $w = New-Object -ComObject WScript.Shell
        $s = $w.CreateShortcut((Join-Path $desktop 'Open Vibe Code.lnk'))
        $s.TargetPath = $exe
        $s.WorkingDirectory = $target
        $ico = Join-Path $target 'OpenVibeCode.ico'
        if (Test-Path $ico) { $s.IconLocation = "$ico,0" }
        $s.Save()
        Write-Host "Installed v$v. Opening Open Vibe Code..." -ForegroundColor Green
        Start-Process -FilePath $exe -WorkingDirectory $target
    } finally {
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}
