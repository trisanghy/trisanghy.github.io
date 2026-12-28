param(
    [ValidateSet("amd64", "arm64")]
    [string]$Arch = "amd64"
)

$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

New-Item -ItemType Directory -Force -Path "dist" | Out-Null

# Embed Windows manifest + icon if windres is available
if (Get-Command windres -ErrorAction SilentlyContinue) {
    $target = if ($Arch -eq "arm64") { "pe-aarch64" } else { "pe-x86-64" }
    windres -O coff -F $target app.rc -o "rsrc_windows_${Arch}.syso"
}

Write-Host "Running unit tests..."
go test -v ./...

$env:CGO_ENABLED = "0"
$env:GOOS = "windows"
$env:GOARCH = $Arch
$out = "dist\XiaoxinKbdLight-windows-$Arch.exe"

Write-Host "Building $out ..."
go build -trimpath -ldflags="-H=windowsgui -s -w" -o $out .

Get-Item $out | Select-Object Name, Length, LastWriteTime
