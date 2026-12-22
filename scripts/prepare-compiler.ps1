$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path $PSScriptRoot -Parent
$archive = Join-Path $projectRoot '.tools/w64devkit-x64-2.12.1.7z.exe'
$destination = Join-Path $projectRoot '.tools/w64devkit-2.12.1'
$compiler = Join-Path $destination 'w64devkit/bin/gcc.exe'
New-Item -ItemType Directory -Force -Path (Join-Path $projectRoot '.tools') | Out-Null
if (!(Test-Path -LiteralPath $archive)) {
    Invoke-WebRequest 'https://github.com/skeeto/w64devkit/releases/download/v2.12.1/w64devkit-x64-2.12.1.7z.exe' -OutFile $archive
}
if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ne '4b83a2d99084cd47a63d7845cfcf6cb21423a2b941ef59f7b17d152d82e3333a') {
    throw 'Invalid Windows compiler checksum'
}
if (!(Test-Path -LiteralPath $compiler)) {
    New-Item -ItemType Directory -Force -Path $destination | Out-Null
    $process = Start-Process -FilePath $archive -ArgumentList '-y', ('-o"' + $destination + '"') -WindowStyle Hidden -Wait -PassThru
    if ($process.ExitCode) { throw 'Compiler extraction failed' }
}
Write-Output $compiler
