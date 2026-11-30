$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path $PSScriptRoot -Parent
$toolsDir = Join-Path $projectRoot '.tools'
New-Item -ItemType Directory -Force -Path $toolsDir | Out-Null

function Get-VerifiedArchive($Uri, $Destination, $Sha256) {
    if (!(Test-Path -LiteralPath $Destination)) {
        Invoke-WebRequest -Uri $Uri -OutFile $Destination
    }
    if ((Get-FileHash -LiteralPath $Destination -Algorithm SHA256).Hash -ne $Sha256) {
        throw "Invalid checksum: $Destination"
    }
}

$go = Join-Path $toolsDir 'go/bin/go.exe'
$versionFile = Join-Path $toolsDir 'go/VERSION'
if (!(Test-Path -LiteralPath $go) -or !(Test-Path -LiteralPath $versionFile) -or
    (Get-Content -LiteralPath $versionFile -TotalCount 1) -cne 'go1.26.11') {
    $archive = Join-Path $toolsDir 'go1.26.11.windows-amd64.zip'
    Get-VerifiedArchive 'https://go.dev/dl/go1.26.11.windows-amd64.zip' $archive '71ae086f0137e665f855a811cc119152b6a783e0bbc1b906e709f46d80141eb0'
    Expand-Archive -LiteralPath $archive -DestinationPath $toolsDir -Force
}

$binary = Join-Path $toolsDir 'rclone/rclone.exe'
$stampPath = Join-Path $toolsDir 'rclone/build.json'
$sourceSum = 'h1:Gabl7KmhxyOXyMtFNA/s6wZ3LZ/2x0NP7xZLNEW3Guo='
$overlay = & "$PSScriptRoot/engine-overlay.ps1"
$needsBuild = $true
if ((Test-Path -LiteralPath $stampPath) -and (Test-Path -LiteralPath $binary)) {
    $stamp = Get-Content -LiteralPath $stampPath -Raw | ConvertFrom-Json
    $needsBuild = $stamp.sourceSum -cne $sourceSum -or $stamp.overlayDigest -cne $overlay.Digest -or $stamp.compiler -ne 'go1.26.11' -or $stamp.sha256 -ne (Get-FileHash -LiteralPath $binary -Algorithm SHA256).Hash
}
if ($needsBuild) {
    # Keep pinned upstream modules unchanged; overlay SMB status and network accounting.
    $module = & $go -C $projectRoot mod download -json 'github.com/rclone/rclone@v1.76.0' | ConvertFrom-Json
    if ($LASTEXITCODE -or $module.Sum -cne $sourceSum) { throw 'Invalid rclone source checksum' }
    New-Item -ItemType Directory -Force -Path (Split-Path $binary -Parent) | Out-Null
    $previousCgo = $env:CGO_ENABLED
    try {
        $env:CGO_ENABLED = '0'
        Push-Location $overlay.RcloneDir
        try { & $go build -mod=readonly -modfile $overlay.ModFile -overlay $overlay.Path -trimpath -tags cmount -ldflags '-s -w -X github.com/rclone/rclone/fs.Version=v1.76.0' -o $binary . }
        finally { Pop-Location }
        if ($LASTEXITCODE) { throw 'rclone build failed' }
    } finally {
        if ($null -eq $previousCgo) { Remove-Item Env:CGO_ENABLED -ErrorAction SilentlyContinue }
        else { $env:CGO_ENABLED = $previousCgo }
    }
    @{ sourceSum=$sourceSum; overlayDigest=$overlay.Digest; compiler='go1.26.11'; sha256=(Get-FileHash -LiteralPath $binary -Algorithm SHA256).Hash } | ConvertTo-Json | Set-Content -LiteralPath $stampPath -Encoding utf8
}
Write-Output 'Local tools ready. Global PATH unchanged.'
