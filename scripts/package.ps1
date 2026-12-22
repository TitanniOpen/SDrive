$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path $PSScriptRoot -Parent
Push-Location $projectRoot
try {
    $version = (Get-Content -LiteralPath 'frontend/package.json' -Raw | ConvertFrom-Json).version
    if ($version -cnotmatch '^\d+\.\d+\.\d+$') { throw 'Packaging requires a stable three-part version' }
    & "$PSScriptRoot/prerequisites.ps1"
    New-Item -ItemType Directory -Force -Path '.tools/check-results' | Out-Null
    & "$projectRoot/.tools/go/bin/go.exe" test -json ./internal/platform -run TestOfficialPrerequisiteSignatures -count=1 | Tee-Object -FilePath '.tools/check-results/signatures.jsonl' | ForEach-Object {
        $event = $_ | ConvertFrom-Json
        if ($event.Action -eq 'output') { Write-Host $event.Output -NoNewline }
    }
    if ($LASTEXITCODE) { throw 'Native component signature verification failed' }
    $toolsDir = Join-Path $projectRoot '.tools'
    $nsisDir = Join-Path $toolsDir 'nsis/nsis-3.13-msys2'
    $compiler = Join-Path $nsisDir 'mingw64/bin/makensis.exe'
    if (!(Test-Path -LiteralPath $compiler)) {
        $archive = Join-Path $toolsDir 'nsis-3.13-msys2.pkg.tar.zst'
        if (!(Test-Path -LiteralPath $archive)) { Invoke-WebRequest 'https://repo.msys2.org/mingw/mingw64/mingw-w64-x86_64-nsis-3.13-2-any.pkg.tar.zst' -OutFile $archive }
        if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ne '92e4d39fff5acad5c314babc696d85cd94475831a84371bafff59f285a7a9aff') { throw 'Invalid NSIS checksum' }
        New-Item -ItemType Directory -Force -Path $nsisDir | Out-Null
        tar.exe -xf $archive -C $nsisDir
        if ($LASTEXITCODE) { throw 'NSIS extraction failed' }
    }
    node scripts/licenses.mjs
    if ($LASTEXITCODE) { throw 'License collection failed' }
    Copy-Item -LiteralPath '.tools/prerequisites/WinFsp-LICENSE.txt' -Destination 'bin/licenses/WinFsp-LICENSE.txt' -Force
    Copy-Item -LiteralPath 'installer/prerequisites.json' -Destination 'bin/licenses/prerequisites.json' -Force
    $sourceFiles = @(Get-ChildItem -LiteralPath $projectRoot -Filter '*.go' -File | ForEach-Object { $_.Name }) + @('go.mod','go.sum','assets','cmd','internal','tests','frontend/src','frontend/index.html','frontend/package.json','frontend/package-lock.json','frontend/tsconfig.json','frontend/vitest.config.ts','scripts','docs','installer','LICENSE','README.md','THIRD_PARTY_NOTICES.md','.github','.gitignore','.editorconfig','.gitattributes','.node-version')
    $sourceStage = Join-Path $toolsDir ('sdrive-source-' + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $sourceStage | Out-Null
    foreach ($sourceFile in $sourceFiles) {
        $targetPath = Join-Path $sourceStage $sourceFile
        $targetParent = Split-Path $targetPath -Parent
        New-Item -ItemType Directory -Force -Path $targetParent | Out-Null
        Copy-Item -LiteralPath $sourceFile -Destination $targetPath -Recurse
    }
    Compress-Archive -Path "$sourceStage/*" -DestinationPath 'bin/SDrive-source.zip' -Force
    & $compiler "/DAPP_VERSION=$version" /INPUTCHARSET UTF8 /V2 installer/sdrive.nsi
    if ($LASTEXITCODE) { throw 'Online installer compilation failed' }
    & "$PSScriptRoot/test-artifact-antivirus.ps1"
    $artifacts = @('bin/SDrive.exe','bin/rclone.exe',"bin/SDrive-$version-setup.exe",'bin/SDrive-source.zip','bin/rclone-source.zip')
    $hashLines = foreach ($artifact in $artifacts) { $hash = Get-FileHash -LiteralPath $artifact -Algorithm SHA256; "$($hash.Hash.ToLower())  $([IO.Path]::GetFileName($artifact))" }
    $hashLines | Set-Content -LiteralPath 'bin/SHA256SUMS' -Encoding utf8
    node scripts/release-assets.mjs windows
    if ($LASTEXITCODE) { throw 'Release asset preparation failed' }
    Get-Item -LiteralPath $artifacts | Where-Object Name -Like '*setup.exe' | ForEach-Object { Write-Output "$($_.Name): $([Math]::Round($_.Length / 1MB, 1)) MiB" }
} finally { Pop-Location }
