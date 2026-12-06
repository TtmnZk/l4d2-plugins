$ErrorActionPreference = 'Stop'

$RootDir = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$DepsDir = Join-Path $RootDir 'deps'
$BuildDir = Join-Path $RootDir 'build\windows'
$ThirdPartyDir = Join-Path $RootDir 'extension\third_party'
$SmRoot = Join-Path $RootDir 'sourcemod\addons\sourcemod'

New-Item -ItemType Directory -Force -Path $DepsDir, $BuildDir, $ThirdPartyDir, (Join-Path $SmRoot 'plugins'), (Join-Path $SmRoot 'extensions') | Out-Null

Write-Host '=== [1/5] Fetching SDK dependencies ==='
if (-not (Test-Path (Join-Path $DepsDir 'hl2sdk-l4d2\.git'))) {
    git clone --depth=1 --branch l4d2 https://github.com/alliedmodders/hl2sdk.git (Join-Path $DepsDir 'hl2sdk-l4d2')
}
if (-not (Test-Path (Join-Path $DepsDir 'mmsource\.git'))) {
    git clone --depth=1 --branch 1.11-dev https://github.com/alliedmodders/metamod-source.git (Join-Path $DepsDir 'mmsource')
}
if (-not (Test-Path (Join-Path $DepsDir 'sourcemod\.git'))) {
    git clone --depth=1 --branch 1.11-dev https://github.com/alliedmodders/sourcemod.git (Join-Path $DepsDir 'sourcemod')
}
git -C (Join-Path $DepsDir 'sourcemod') submodule update --init --depth=1 sourcepawn public/amtl
if ($LASTEXITCODE -ne 0) { throw "sourcemod submodule update failed" }
if (-not (Test-Path (Join-Path $DepsDir 'faad2\.git'))) {
    git clone --depth=1 https://github.com/knik0/faad2.git (Join-Path $DepsDir 'faad2')
    if ($LASTEXITCODE -ne 0) { throw "faad2 clone failed" }
}

Write-Host '=== [2/5] Fetching single-header audio decoders ==='
$drMp3 = Join-Path $ThirdPartyDir 'dr_mp3.h'
if (-not (Test-Path $drMp3)) {
    curl.exe -fsSL https://raw.githubusercontent.com/mackron/dr_libs/master/dr_mp3.h -o $drMp3
}
$stbVorbis = Join-Path $ThirdPartyDir 'stb_vorbis.c'
if (-not (Test-Path $stbVorbis)) {
    curl.exe -fsSL https://raw.githubusercontent.com/nothings/stb/master/stb_vorbis.c -o $stbVorbis
}

Write-Host '=== [3/5] Building Windows 32-bit extension (voice_audio.ext.2.l4d2.dll) ==='
cmake -S (Join-Path $RootDir 'extension') -B $BuildDir -A Win32 -DDEPS_ROOT="$DepsDir"
if ($LASTEXITCODE -ne 0) { throw "cmake configure failed" }
cmake --build $BuildDir --config Release
if ($LASTEXITCODE -ne 0) { throw "cmake build failed" }

$builtDll = Join-Path $BuildDir 'Release\voice_audio.ext.2.l4d2.dll'
if (-not (Test-Path $builtDll)) {
    $builtDll = Join-Path $BuildDir 'voice_audio.ext.2.l4d2.dll'
}
Copy-Item -Force $builtDll (Join-Path $SmRoot 'extensions\voice_audio.ext.2.l4d2.dll')

Write-Host '=== [4/5] Compiling SourcePawn plugin (l4d2_voice_audio.smx) ==='
$smBinDir = Join-Path $DepsDir 'sm-bin-windows'
$spcomp = Join-Path $smBinDir 'addons\sourcemod\scripting\spcomp.exe'
if (-not (Test-Path $spcomp)) {
    $smArchive = (curl.exe -fsSL https://sm.alliedmods.net/smdrop/1.11/sourcemod-latest-windows).Trim()
    $zipFile = Join-Path $DepsDir $smArchive
    curl.exe -fsSL "https://sm.alliedmods.net/smdrop/1.11/$smArchive" -o $zipFile
    Expand-Archive -Force -Path $zipFile -DestinationPath $smBinDir
}

$smInc = Join-Path $smBinDir 'addons\sourcemod\scripting\include'
& $spcomp (Join-Path $SmRoot 'scripting\l4d2_voice_audio.sp') `
    -i (Join-Path $SmRoot 'scripting\include') `
    -i $smInc `
    -o (Join-Path $SmRoot 'plugins\l4d2_voice_audio.smx')

if ($LASTEXITCODE -ne 0) {
    throw "spcomp failed with exit code $LASTEXITCODE"
}

Write-Host '=== [5/5] Packaging Windows release archive ==='
python (Join-Path $RootDir 'scripts\package.py') --platform windows
Write-Host "Done! Output in $(Join-Path $RootDir 'dist')"
