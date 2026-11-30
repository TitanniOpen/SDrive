param([switch]$Test)
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path $PSScriptRoot -Parent
$go = Join-Path $projectRoot '.tools/go/bin/go.exe'
$overlayRoot = Join-Path $PSScriptRoot 'engine-overlay'
$output = Join-Path $projectRoot '.tools/engine-overlay'
New-Item -ItemType Directory -Force -Path $output | Out-Null
$rclone = & $go -C $projectRoot mod download -json 'github.com/rclone/rclone@v1.76.0' | ConvertFrom-Json
if ($LASTEXITCODE -or $rclone.Sum -cne 'h1:Gabl7KmhxyOXyMtFNA/s6wZ3LZ/2x0NP7xZLNEW3Guo=') { throw 'Invalid rclone source checksum' }
$smb = & $go -C $projectRoot mod download -json 'github.com/cloudsoda/go-smb2@v0.0.0-20260918041005-0c5d69b69701' | ConvertFrom-Json
if ($LASTEXITCODE) { throw 'Could not retrieve pinned SMB sources' }
$expectedSum = Select-String -LiteralPath (Join-Path $rclone.Dir 'go.sum') -Pattern '^github.com/cloudsoda/go-smb2 v0.0.0-20260918041005-0c5d69b69701 '
if (!$expectedSum -or $smb.Sum -cne ($expectedSum.Line.Split(' ')[2])) { throw 'Invalid SMB source checksum' }
# Go forbids overlays inside GOMODCACHE, so build from private copies of the verified sources.
$rcloneDir = Join-Path $output "rclone-$($rclone.Version)"
$smbDir = Join-Path $output "go-smb2-$($smb.Version)"
foreach ($source in @(@{ Module = $rclone; Destination = $rcloneDir }, @{ Module = $smb; Destination = $smbDir })) {
    New-Item -ItemType Directory -Force -Path $source.Destination | Out-Null
    Get-ChildItem -LiteralPath $source.Module.Dir -Force | Copy-Item -Destination $source.Destination -Recurse -Force
}
$modFile = Join-Path $output 'build.mod'
$sumFile = Join-Path $output 'build.sum'
Copy-Item -LiteralPath (Join-Path $rclone.Dir 'go.mod') -Destination $modFile -Force
Copy-Item -LiteralPath (Join-Path $rclone.Dir 'go.sum') -Destination $sumFile -Force
Get-Item -LiteralPath $modFile,$sumFile | ForEach-Object { $_.IsReadOnly = $false }
$pins = Get-Content -LiteralPath (Join-Path $overlayRoot 'dependency-updates.sum')
Add-Content -LiteralPath $sumFile -Value $pins -Encoding utf8
$requirements = foreach ($pin in $pins) {
    $fields = $pin.Split(' ')
    if (!$fields[1].EndsWith('/go.mod')) { "-require=$($fields[0])@$($fields[1])" }
}
& $go mod edit -modfile $modFile "-replace=github.com/cloudsoda/go-smb2=$smbDir" @requirements
if ($LASTEXITCODE) { throw 'Could not prepare isolated engine module' }
$replace = @{}
foreach ($name in @('smb_transport', 'smb_transport_test')) {
    $replace[(Join-Path $smbDir ($name + '.go'))] = Join-Path $overlayRoot ($name + '.go.in')
}
foreach ($name in @('transport_command', 'transport_command_test')) {
    $replace[(Join-Path $rcloneDir ('backend/smb/' + $name + '.go'))] = Join-Path $overlayRoot ($name + '.go.in')
}
$overlay = Join-Path $output 'overlay.json'
$runtimeReplace = & node (Join-Path $overlayRoot 'prepare-runtime.mjs') $rcloneDir (Join-Path $output 'runtime') | ConvertFrom-Json -AsHashtable
if ($LASTEXITCODE) { throw 'Could not prepare engine runtime extensions' }
foreach ($key in $runtimeReplace.Keys) { $replace[$key] = $runtimeReplace[$key] }
[IO.File]::WriteAllText($overlay, (@{ Replace = $replace } | ConvertTo-Json -Depth 4), [Text.UTF8Encoding]::new($false))
$inputs = @(Get-ChildItem -LiteralPath $overlayRoot -File | Sort-Object Name) + @(Get-Item -LiteralPath $PSCommandPath, (Join-Path $PSScriptRoot 'bootstrap.ps1'))
$hashes = @($inputs | ForEach-Object { (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash }) -join ':'
$hasher = [Security.Cryptography.SHA256]::Create()
try { $digest = [BitConverter]::ToString($hasher.ComputeHash([Text.Encoding]::UTF8.GetBytes($hashes))).Replace('-', '') }
finally { $hasher.Dispose() }
if ($Test) {
    & $go -C $rcloneDir test -mod=readonly -modfile $modFile -overlay $overlay ./vfs -run '^TestCachedReadRefreshesEmptyFileBeforeCheckingEOF$|^TestRWFileHandle' -count=1 -timeout=60s | Out-Host
    if ($LASTEXITCODE) { throw 'Cached read tests failed' }

    & $go -C $rcloneDir test -mod=readonly -modfile $modFile -overlay $overlay ./vfs/vfscache -run '^TestCacheRename|^TestCacheReplacement' -count=1 -timeout=60s | Out-Host
    if ($LASTEXITCODE) { throw 'Cache rename tests failed' }

    & $go -C $rcloneDir test -mod=readonly -modfile $modFile -overlay $overlay ./fs/accounting ./fs/fshttp -run '^TestNetwork' -count=1 | Out-Host
    if ($LASTEXITCODE) { throw 'Network counter tests failed' }
    & $go -C $rcloneDir test -mod=readonly -modfile $modFile -overlay $overlay github.com/cloudsoda/go-smb2 -run '^TestShareTransportEncryption$' -count=1 | Out-Host
    if ($LASTEXITCODE) { throw 'SMB transport tests failed' }
    & $go -C $rcloneDir test -mod=readonly -modfile $modFile -overlay $overlay ./backend/smb -run '^TestTransportCommand' -count=1 | Out-Host
    if ($LASTEXITCODE) { throw 'SMB backend command tests failed' }
}
[PSCustomObject]@{ Path = $overlay; Digest = $digest; RcloneDir = $rcloneDir; SMBDir = $smbDir; ModFile = $modFile }
