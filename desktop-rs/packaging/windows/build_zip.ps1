# Builds dist\paranoid-<version>-windows-x86_64.zip from target\release\paranoid.exe
$ErrorActionPreference = "Stop"
Set-Location (Join-Path $PSScriptRoot "..\..")
$bin = "target\release\paranoid.exe"
if (-not (Test-Path $bin)) { throw "build first: cargo build --release -p paranoid-app" }
$version = (Select-String -Path Cargo.toml -Pattern '^version\s*=\s*"(.*)"' | Select-Object -First 1).Matches.Groups[1].Value
New-Item -ItemType Directory -Force -Path dist | Out-Null
$stage = "dist\paranoid-$version"
Remove-Item -Recurse -Force $stage -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force -Path $stage | Out-Null
Copy-Item $bin "$stage\paranoid.exe"
Copy-Item README.md "$stage\README.md"
Compress-Archive -Path "$stage\*" -DestinationPath "dist\paranoid-$version-windows-x86_64.zip" -Force
Get-ChildItem dist
