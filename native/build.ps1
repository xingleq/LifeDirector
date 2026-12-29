$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$env:GOBIN = Join-Path $root 'build/gotools'
$env:Path = "$env:GOBIN;$env:JAVA_HOME/bin;$env:Path"
$libs = Join-Path $root 'android/app/libs'
New-Item -ItemType Directory -Force -Path $libs | Out-Null
Push-Location "$PSScriptRoot/vault"
try {
    go install golang.org/x/mobile/cmd/gomobile golang.org/x/mobile/cmd/gobind
    if ($LASTEXITCODE) { throw 'Go tool installation failed' }
    gomobile bind '-target=android/arm,android/arm64,android/amd64' -androidapi 24 -trimpath -o "$libs/vault.aar" .
    if ($LASTEXITCODE) { throw 'Android library build failed' }
} finally {
    Pop-Location
}
