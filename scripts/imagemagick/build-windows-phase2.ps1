param(
    [string]$ImageMagickRef = '7.1.2-39',
    [string]$DependenciesRef = '205a79e049c26d43b63a201a6db5a50ae1ef71cc',
    [ValidateSet('x64', 'ARM64')][string]$Architecture = 'x64',
    [ValidateSet('Q8', 'Q16', 'Q16-HDRI')][string]$Quantum = 'Q16',
    [int]$Jobs = 0
)

$ErrorActionPreference = 'Stop'
if ($Jobs -le 0) { $Jobs = [Environment]::ProcessorCount }

$repositoryRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$buildRoot = Join-Path ${env:SystemDrive} 'imagemagick-phase2'
$outputRoot = Join-Path $repositoryRoot 'build\phase2-windows'
$workspace = Join-Path $buildRoot 'workspace'
$reportDirectory = Join-Path $outputRoot 'reports'
$artifactDirectory = Join-Path $outputRoot 'artifacts'

if (Test-Path $buildRoot) { Remove-Item -Recurse -Force $buildRoot }
if (Test-Path $outputRoot) { Remove-Item -Recurse -Force $outputRoot }
New-Item -ItemType Directory -Force -Path $workspace, $reportDirectory, $artifactDirectory | Out-Null

function Invoke-Native {
    param(
        [Parameter(Mandatory = $true)][string]$Command,
        [Parameter(Mandatory = $true)][string[]]$Arguments,
        [string]$WorkingDirectory = $workspace
    )

    Push-Location $WorkingDirectory
    try {
        & $Command @Arguments
        if ($LASTEXITCODE -ne 0) {
            throw "Command failed with exit code $LASTEXITCODE`: $Command $($Arguments -join ' ')"
        }
    }
    finally {
        Pop-Location
    }
}

function Get-VisualStudioTool {
    $candidates = @(
        (Join-Path ${env:ProgramFiles} 'Microsoft Visual Studio\18\Enterprise\Common7\Tools\VsDevCmd.bat'),
        (Join-Path ${env:ProgramFiles} 'Microsoft Visual Studio\2022\Enterprise\Common7\Tools\VsDevCmd.bat'),
        (Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\2022\Enterprise\Common7\Tools\VsDevCmd.bat')
    )
    foreach ($candidate in $candidates) {
        if (Test-Path $candidate) { return $candidate }
    }
    $discovered = Get-ChildItem -Path @(
        (Join-Path ${env:ProgramFiles} 'Microsoft Visual Studio'),
        (Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio')
    ) -Filter VsDevCmd.bat -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -eq $discovered) { throw 'Visual Studio VsDevCmd.bat was not found' }
    return $discovered.FullName
}

function Get-VisualStudioVersion([string]$VsDevCmd) {
    if ($VsDevCmd -match '\\18\\') { return 'VS2026' }
    return 'VS2022'
}

function Invoke-VsCommand {
    param(
        [Parameter(Mandatory = $true)][string]$VsDevCmd,
        [Parameter(Mandatory = $true)][string]$CommandLine
    )
    $escapedVsDevCmd = $VsDevCmd.Replace('"', '""')
    $escapedCommandLine = $CommandLine.Replace('"', '""')
    & cmd.exe /d /s /c "call `"$escapedVsDevCmd`" -arch=amd64 && $escapedCommandLine"
    if ($LASTEXITCODE -ne 0) {
        throw "Visual Studio command failed with exit code $LASTEXITCODE`: $CommandLine"
    }
}

$imageMagickDirectory = Join-Path $workspace 'ImageMagick'
$dependenciesDirectory = Join-Path $workspace 'Dependencies'

Invoke-Native 'git' @('clone', '--depth', '1', '--branch', $ImageMagickRef, 'https://github.com/ImageMagick/ImageMagick.git', $imageMagickDirectory)
Invoke-Native 'git' @('clone', '--filter=blob:none', 'https://github.com/ImageMagick/Dependencies.git', $dependenciesDirectory)
Invoke-Native 'git' @('-C', $dependenciesDirectory, 'fetch', '--depth', '1', 'origin', $DependenciesRef)
Invoke-Native 'git' @('-C', $dependenciesDirectory, 'checkout', '--detach', $DependenciesRef)

Invoke-Native 'cmd.exe' @('/d', '/s', '/c', "`"$imageMagickDirectory\.github\build\windows\download-configure.cmd`"")
Invoke-Native 'cmd.exe' @('/d', '/s', '/c', "`"$dependenciesDirectory\clone-dependencies.cmd`"") $dependenciesDirectory

$configure = Join-Path $workspace 'Configure\Configure.Release.x64.exe'
if ($Architecture -eq 'ARM64') {
    $configure = Join-Path $workspace 'Configure\Configure.Release.arm64.exe'
}
if (-not (Test-Path $configure)) { throw "Configure executable was not downloaded: $configure" }

$vsDevCmd = Get-VisualStudioTool
$vsVersion = Get-VisualStudioVersion $vsDevCmd
$quantumArgument = "/$Quantum"
$hdriArgument = if ($Quantum -eq 'Q16-HDRI') { '/hdri' } else { '/noHdri' }
$platform = if ($Architecture -eq 'ARM64') { 'arm64' } else { 'x64' }
$solution = "IM7.static.$platform.sln"

$configureArguments = @(
    '/noWizard',
    "/$vsVersion",
    "/$platform",
    '/static',
    '/linkRuntime',
    '/noOpenMP',
    '/includeOptional',
    '/incompatibleLicense',
    '/zeroConfigurationSupport',
    $quantumArgument,
    $hdriArgument
)
Invoke-Native $configure $configureArguments (Join-Path $workspace 'Configure')

$solutionPath = Join-Path $workspace $solution
if (-not (Test-Path $solutionPath)) { throw "Configure did not generate $solution" }

$platformName = if ($Architecture -eq 'ARM64') { 'ARM64' } else { 'x64' }
$msbuildCommand = "msbuild `"$solutionPath`" /verbosity:minimal /m:$Jobs /t:Rebuild /p:Configuration=Release,Platform=$platformName"
Invoke-VsCommand $vsDevCmd $msbuildCommand

$artifactRoot = Join-Path $workspace 'Artifacts'
$binary = Join-Path $artifactRoot 'bin\magick.exe'
if (-not (Test-Path $binary)) { throw "Expected executable was not produced: $binary" }

$pdbFiles = @(Get-ChildItem -Path $artifactRoot -Filter '*.pdb' -Recurse -ErrorAction SilentlyContinue)
if ($pdbFiles.Count -gt 0) {
    $pdbFiles | Remove-Item -Force
}

$outputPrefix = "imagemagick-windows-$($Architecture.ToLowerInvariant())-static-$Quantum"
$artifact = Join-Path $artifactDirectory "$outputPrefix.exe"
Copy-Item $binary $artifact -Force

$testDirectory = Join-Path $buildRoot 'isolated-test'
New-Item -ItemType Directory -Force -Path $testDirectory | Out-Null
Copy-Item (Join-Path $repositoryRoot 'sample\sample-boat-400x300.png') (Join-Path $testDirectory 'input.png')
$isolatedBinary = Join-Path $testDirectory 'magick.exe'
Copy-Item $binary $isolatedBinary -Force
Remove-Item Env:MAGICK_HOME, Env:MAGICK_CONFIGURE_PATH, Env:MAGICK_CODER_MODULE_PATH, Env:MAGICK_FILTER_MODULE_PATH -ErrorAction SilentlyContinue

Push-Location $testDirectory
try {
    & $isolatedBinary -version | Tee-Object -FilePath (Join-Path $reportDirectory 'version.txt')
    if ($LASTEXITCODE -ne 0) { throw 'magick -version failed' }
    & $isolatedBinary -list format | Tee-Object -FilePath (Join-Path $reportDirectory 'formats.txt')
    if ($LASTEXITCODE -ne 0) { throw 'magick -list format failed' }
    & $isolatedBinary input.png output.jpg
    if ($LASTEXITCODE -ne 0) { throw 'JPEG write failed' }
    & $isolatedBinary input.png output.webp
    if ($LASTEXITCODE -ne 0) { throw 'WebP write failed' }
    & $isolatedBinary input.png output.tif
    if ($LASTEXITCODE -ne 0) { throw 'TIFF write failed' }
    & $isolatedBinary output.jpg verify.jpg
    if ($LASTEXITCODE -ne 0) { throw 'JPEG read failed' }
    & $isolatedBinary output.webp verify.webp
    if ($LASTEXITCODE -ne 0) { throw 'WebP read failed' }
    & $isolatedBinary output.tif verify.tif
    if ($LASTEXITCODE -ne 0) { throw 'TIFF read failed' }
}
finally {
    Pop-Location
}

$dependencyReport = Join-Path $reportDirectory 'dependents.txt'
Invoke-VsCommand $vsDevCmd "dumpbin /DEPENDENTS `"$binary`" > `"$dependencyReport`""
$dependencyText = Get-Content $dependencyReport -Raw
if ($dependencyText -match '(?im)\b(CORE_RL_|IM_MOD_|VCRUNTIME|MSVCP|zlib|png|jpeg|tiff|webp|heif|de265|x265|lcms)[^\r\n]*\.dll\b') {
    throw 'The Windows executable has a non-system DLL dependency'
}

$hash = (Get-FileHash -Algorithm SHA256 $artifact).Hash.ToLowerInvariant()
Set-Content -Path "$artifact.sha256" -Value "$hash  $([IO.Path]::GetFileName($artifact))"
$report = [ordered]@{
    schema_version = 1
    phase = 2
    target = "windows-$($Architecture.ToLowerInvariant())-$Quantum"
    status = 'passed'
    imagemagick_ref = $ImageMagickRef
    dependencies_ref = $DependenciesRef
    artifact = [ordered]@{
        filename = [IO.Path]::GetFileName($artifact)
        sha256 = $hash
        static_runtime = $true
        pdb_present = ($pdbFiles.Count -gt 0)
    }
    tests = [ordered]@{
        version = $true
        format_listing = $true
        jpeg_read_write = $true
        webp_read_write = $true
        tiff_read_write = $true
        isolated_directory = $true
        third_party_dlls = $true
    }
}
$report | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $reportDirectory 'phase2-report.json')
Write-Host "Phase 2 Windows build passed: $artifact"
