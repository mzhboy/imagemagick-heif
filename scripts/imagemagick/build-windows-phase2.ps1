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
$hostArchitecture = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture
$vsHostArchitecture = if ($hostArchitecture -eq [System.Runtime.InteropServices.Architecture]::Arm64) { 'arm64' } else { 'amd64' }
$configureHostArchitecture = if ($hostArchitecture -eq [System.Runtime.InteropServices.Architecture]::Arm64) { 'arm64' } elseif ($hostArchitecture -eq [System.Runtime.InteropServices.Architecture]::X86) { 'x86' } else { 'x64' }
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
        [Parameter(Mandatory = $true)][string]$CommandLine,
        [string]$HostArchitecture = 'amd64'
    )
    $escapedVsDevCmd = $VsDevCmd.Replace('"', '""')
    $escapedCommandLine = $CommandLine.Replace('"', '""')
    & cmd.exe /d /s /c "call `"$escapedVsDevCmd`" -arch=$HostArchitecture && $escapedCommandLine"
    if ($LASTEXITCODE -ne 0) {
        throw "Visual Studio command failed with exit code $LASTEXITCODE`: $CommandLine"
    }
}

function Get-X265ManifestValue {
    param([Parameter(Mandatory = $true)][string]$Name)

    $manifestPath = Join-Path $repositoryRoot 'manifests\dependencies.yml'
    $lines = @(Get-Content $manifestPath)
    $start = [Array]::IndexOf($lines, '  x265:')
    if ($start -lt 0) { throw "The x265 entry was not found in $manifestPath" }

    $end = $lines.Count
    for ($index = $start + 1; $index -lt $lines.Count; $index++) {
        if ($lines[$index] -match '^  [^ ]') {
            $end = $index
            break
        }
    }

    $section = $lines[$start..($end - 1)] -join "`n"
    $match = [regex]::Match($section, "(?m)^    ${Name}:\s*([^\r\n]+)\s*$")
    if (-not $match.Success) { throw "The x265 entry has no $Name value" }
    return $match.Groups[1].Value.Trim()
}

function Build-X265 {
    param(
        [Parameter(Mandatory = $true)][string]$VsVersion,
        [Parameter(Mandatory = $true)][string]$Platform,
        [Parameter(Mandatory = $true)]$Source
    )

    $version = $Source.Version
    $buildDirectory = Join-Path $workspace 'x265-build'

    $sourceDirectory = Join-Path $Source.Root 'source'
    $versionFile = Join-Path $Source.Root 'x265Version.txt'
    if (-not (Test-Path (Join-Path $sourceDirectory 'CMakeLists.txt'))) {
        throw "The verified x265 archive has no CMake source tree: $sourceDirectory"
    }
    if (-not (Test-Path $versionFile)) { throw "x265 source has no x265Version.txt: $versionFile" }
    $versionText = Get-Content $versionFile -Raw
    if ($versionText -notmatch "(?m)^releasetag:\s*$([regex]::Escape($version))\s*$") {
        throw "Expected x265 $version, but the dependency checkout reports a different release in $versionFile"
    }

    $generator = if ($VsVersion -eq 'VS2026') { 'Visual Studio 18 2026' } else { 'Visual Studio 17 2022' }
    Invoke-Native 'cmake.exe' @(
        '-S', $sourceDirectory,
        '-B', $buildDirectory,
        '-G', $generator,
        '-A', $Platform,
        "-DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreaded",
        '-DSTATIC_LINK_CRT=ON',
        '-DENABLE_SHARED=OFF',
        '-DENABLE_CLI=OFF',
        '-DENABLE_ASSEMBLY=OFF',
        '-DENABLE_HDR10_PLUS=OFF',
        '-DENABLE_LIBVMAF=OFF'
    )
    Invoke-Native 'cmake.exe' @('--build', $buildDirectory, '--config', 'Release', '--parallel', "$Jobs", '--target', 'x265-static')

    $libraries = @(Get-ChildItem -Path $buildDirectory -Filter 'x265-static.lib' -Recurse)
    if ($libraries.Count -ne 1) {
        throw "Expected one x265-static.lib, found $($libraries.Count)"
    }
    $generatedHeader = Join-Path $buildDirectory 'x265_config.h'
    if (-not (Test-Path (Join-Path $sourceDirectory 'x265.h')) -or
        -not (Test-Path $generatedHeader)) {
        throw 'The x265 public and generated configuration headers were not found'
    }

    return [pscustomobject]@{
        Version = $version
        SourceDirectory = $sourceDirectory
        BuildDirectory = $buildDirectory
        Library = $libraries[0].FullName
        SourceUrl = $Source.Url
        SourceSha256 = $Source.Sha256
    }
}

function Install-X265Source {
    $version = Get-X265ManifestValue 'version'
    $sourceUrl = Get-X265ManifestValue 'source_url'
    $expectedHash = Get-X265ManifestValue 'sha256'
    $archive = Join-Path $workspace "x265-$version.tar.gz"
    $sourceRoot = Join-Path $dependenciesDirectory 'x265-source'

    Invoke-Native 'curl.exe' @('--fail', '--location', '--retry', '3', '--output', $archive, $sourceUrl)
    $actualHash = (Get-FileHash -Algorithm SHA256 $archive).Hash.ToLowerInvariant()
    if ($actualHash -ne $expectedHash.ToLowerInvariant()) {
        throw "x265 $version checksum mismatch: expected $expectedHash, got $actualHash"
    }

    if (Test-Path $sourceRoot) { Remove-Item -Recurse -Force $sourceRoot }
    New-Item -ItemType Directory -Force -Path $sourceRoot | Out-Null
    Invoke-Native 'tar.exe' @('-xzf', $archive, '-C', $sourceRoot, '--strip-components=1')
    return [pscustomobject]@{
        Version = $version
        Url = $sourceUrl
        Sha256 = $actualHash
        Root = $sourceRoot
    }
}

function Enable-X265InLibheifSource {
    $patchPath = Join-Path $repositoryRoot 'patches\windows\libheif-enable-static-x265.patch'
    if (-not (Test-Path $patchPath)) { throw "Missing libheif x265 patch: $patchPath" }
    $patchText = Get-Content $patchPath -Raw
    if ($patchText -notmatch 'HAVE_X265 \|\| defined\(IMAGEMAGICK_ENABLE_X265\)') {
        throw "The libheif x265 patch does not enable the static encoder condition: $patchPath"
    }

    $registryFiles = @(Get-ChildItem -Path $dependenciesDirectory -Filter 'plugin_registry.cc' -Recurse |
        Where-Object { (Get-Content $_.FullName -Raw) -match '#if HAVE_X265' })
    if ($registryFiles.Count -ne 1) {
        throw "Expected one libheif plugin_registry.cc to patch, found $($registryFiles.Count)"
    }

    $heifRoot = Split-Path (Split-Path $registryFiles[0].FullName -Parent) -Parent
    Invoke-Native 'git.exe' @('-C', $heifRoot, 'apply', '--check', $patchPath)
    Invoke-Native 'git.exe' @('-C', $heifRoot, 'apply', $patchPath)
}

function Add-X265ToImageMagickBuild {
    param([Parameter(Mandatory = $true)]$X265)

    $encoderCandidates = @(Get-ChildItem -Path $workspace -Filter 'encoder_x265.cc' -Recurse -ErrorAction SilentlyContinue)
    if ($encoderCandidates.Count -ne 1) {
        throw "Expected one libheif x265 encoder source, found $($encoderCandidates.Count)"
    }
    $encoderSource = $encoderCandidates[0].FullName

    $projectFiles = @(Get-ChildItem -Path $workspace -Filter '*.vcxproj' -Recurse)
    $heifProjects = @($projectFiles | Where-Object {
        (Get-Content $_.FullName -Raw) -match 'plugin_registry\.cc'
    })
    if ($heifProjects.Count -ne 1) {
        throw "Expected one libheif project containing plugin_registry.cc, found $($heifProjects.Count)"
    }

    $projectPath = $heifProjects[0].FullName
    $document = New-Object System.Xml.XmlDocument
    $document.PreserveWhitespace = $true
    $document.Load($projectPath)

    if ((Get-Content $projectPath -Raw) -notmatch 'encoder_x265\.cc') {
        $registrySource = $document.SelectSingleNode("//*[local-name()='ClCompile' and contains(@Include, 'plugin_registry.cc')]")
        if ($null -eq $registrySource) { throw "Could not find plugin_registry.cc in $projectPath" }

        $encoderItem = $document.CreateElement('ClCompile', $registrySource.NamespaceURI)
        $encoderItem.SetAttribute('Include', $encoderSource)
        [void]$registrySource.ParentNode.AppendChild($encoderItem)
    }

    $compileSettings = @($document.SelectNodes("//*[local-name()='ItemDefinitionGroup']/*[local-name()='ClCompile']"))
    if ($compileSettings.Count -eq 0) { throw "No ClCompile settings were found in $projectPath" }
    foreach ($compileSetting in $compileSettings) {
        $includeNode = $compileSetting.SelectSingleNode("./*[local-name()='AdditionalIncludeDirectories']")
        if ($null -eq $includeNode) {
            $includeNode = $document.CreateElement('AdditionalIncludeDirectories', $compileSetting.NamespaceURI)
            [void]$compileSetting.AppendChild($includeNode)
        }
        $includeDirectories = $includeNode.InnerText.TrimEnd(';')
        if ($includeDirectories -ne '') { $includeDirectories += ';' }
        $includeNode.InnerText = "$includeDirectories$($X265.SourceDirectory);$($X265.BuildDirectory)"

        $defineNode = $compileSetting.SelectSingleNode("./*[local-name()='PreprocessorDefinitions']")
        if ($null -eq $defineNode) {
            $defineNode = $document.CreateElement('PreprocessorDefinitions', $compileSetting.NamespaceURI)
            [void]$compileSetting.AppendChild($defineNode)
        }
        $definitions = $defineNode.InnerText.TrimEnd(';')
        if ($definitions -ne '') { $definitions += ';' }
        $defineNode.InnerText = "${definitions}IMAGEMAGICK_ENABLE_X265=1"
    }
    $document.Save($projectPath)
}

function Register-X265PreBuildLibrary {
    param([Parameter(Mandatory = $true)]$X265)

    $artifactLibDirectory = Join-Path $workspace 'Artifacts\lib'
    New-Item -ItemType Directory -Force -Path $artifactLibDirectory | Out-Null
    Copy-Item $X265.Library (Join-Path $artifactLibDirectory 'x265-static.lib') -Force
    Set-Content -Path (Join-Path $workspace 'Artifacts\pre-build-libs.txt') -Value 'x265-static.lib'
}

$imageMagickDirectory = Join-Path $workspace 'ImageMagick'
$dependenciesDirectory = Join-Path $workspace 'Dependencies'

Invoke-Native 'git' @('clone', '--depth', '1', '--branch', $ImageMagickRef, 'https://github.com/ImageMagick/ImageMagick.git', $imageMagickDirectory)
Invoke-Native 'git' @('clone', '--filter=blob:none', 'https://github.com/ImageMagick/Dependencies.git', $dependenciesDirectory)
Invoke-Native 'git' @('-C', $dependenciesDirectory, 'fetch', '--depth', '1', 'origin', $DependenciesRef)
Invoke-Native 'git' @('-C', $dependenciesDirectory, 'checkout', '--detach', $DependenciesRef)

Invoke-Native 'cmd.exe' @('/d', '/s', '/c', "`"$imageMagickDirectory\.github\build\windows\download-configure.cmd`"")
Invoke-Native 'cmd.exe' @('/d', '/s', '/c', "`"$dependenciesDirectory\clone-dependencies.cmd`"") $dependenciesDirectory
$x265Source = Install-X265Source
Enable-X265InLibheifSource

$vsDevCmd = Get-VisualStudioTool
$vsVersion = Get-VisualStudioVersion $vsDevCmd
$x265Platform = if ($Architecture -eq 'ARM64') { 'ARM64' } else { 'x64' }
$x265 = Build-X265 $vsVersion $x265Platform $x265Source
Register-X265PreBuildLibrary $x265

$configure = Join-Path $workspace "Configure\Configure.Release.$configureHostArchitecture.exe"
if (-not (Test-Path $configure)) { throw "Configure executable was not downloaded: $configure" }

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
Add-X265ToImageMagickBuild $x265

$solutionPath = Join-Path $workspace $solution
if (-not (Test-Path $solutionPath)) { throw "Configure did not generate $solution" }

$platformName = if ($Architecture -eq 'ARM64') { 'ARM64' } else { 'x64' }
$msbuildCommand = "msbuild `"$solutionPath`" /verbosity:minimal /m:$Jobs /t:Rebuild /p:Configuration=Release,Platform=$platformName"
Invoke-VsCommand $vsDevCmd $msbuildCommand $vsHostArchitecture

$artifactRoot = Join-Path $workspace 'Artifacts'
$binary = Join-Path $artifactRoot 'bin\magick.exe'
if (-not (Test-Path $binary)) { throw "Expected executable was not produced: $binary" }

$pdbFiles = @(Get-ChildItem -Path $artifactRoot -Filter '*.pdb' -Recurse -ErrorAction SilentlyContinue)
if ($pdbFiles.Count -gt 0) {
    $pdbFiles | Remove-Item -Force
}
$pdbPresent = @(Get-ChildItem -Path $artifactRoot -Filter '*.pdb' -Recurse -ErrorAction SilentlyContinue).Count -gt 0
if ($pdbPresent) { throw 'PDB files remain in the artifact tree after cleanup' }

$assetArchitecture = if ($Architecture -eq 'ARM64') { 'arm64' } else { 'x86_64' }
$outputPrefix = "imagemagick-windows-$assetArchitecture-static-$Quantum"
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
    $versionOutput = @(& $isolatedBinary -version)
    if ($LASTEXITCODE -ne 0) { throw 'magick -version failed' }
    $versionOutput | Set-Content -Path (Join-Path $reportDirectory 'version.txt')
    $versionText = $versionOutput -join "`n"
    $quantumToken = if ($Quantum -eq 'Q16-HDRI') { 'Q16-HDRI' } else { $Quantum }
    if ($versionText -notmatch "(?m)(^|\s)$([regex]::Escape($quantumToken))(\s|$)") {
        throw "The executable does not report the expected quantum configuration $quantumToken"
    }
    $inputDimensions = [string](& $isolatedBinary identify -format '%wx%h' input.png)
    if ($LASTEXITCODE -ne 0 -or $inputDimensions.Trim() -eq '') {
        throw 'Could not identify the input fixture'
    }
    $formatListing = & $isolatedBinary -list format
    if ($LASTEXITCODE -ne 0) { throw 'magick -list format failed' }
    $formatListing | Tee-Object -FilePath (Join-Path $reportDirectory 'formats.txt') | Out-Null
    foreach ($format in @('AVIF', 'HEIC', 'HEIF')) {
        $formatLine = $formatListing | Where-Object { $_ -match "(?i)^\s*$format\*?\s+rw[+\-]" } | Select-Object -First 1
        if (-not $formatLine) { throw "$format is not advertised with both read and write support" }
    }
    & $isolatedBinary input.png output.jpg
    if ($LASTEXITCODE -ne 0) { throw 'JPEG write failed' }
    & $isolatedBinary input.png output.webp
    if ($LASTEXITCODE -ne 0) { throw 'WebP write failed' }
    & $isolatedBinary input.png output.tif
    if ($LASTEXITCODE -ne 0) { throw 'TIFF write failed' }
    foreach ($format in @('heic', 'heif', 'avif')) {
        & $isolatedBinary input.png "output.$format"
        if ($LASTEXITCODE -ne 0) { throw "$($format.ToUpperInvariant()) write failed" }
        $dimensions = [string](& $isolatedBinary identify -format '%wx%h' "output.$format")
        if ($LASTEXITCODE -ne 0 -or $dimensions.Trim() -ne $inputDimensions.Trim()) {
            throw "$($format.ToUpperInvariant()) write produced an unreadable image ($dimensions)"
        }
        & $isolatedBinary "output.$format" "verify-$format.png"
        if ($LASTEXITCODE -ne 0) { throw "$($format.ToUpperInvariant()) read failed" }
    }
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
Invoke-VsCommand $vsDevCmd "dumpbin /DEPENDENTS `"$binary`" > `"$dependencyReport`"" $vsHostArchitecture
$dependencyText = Get-Content $dependencyReport -Raw
if ($dependencyText -match '(?im)\b(CORE_RL_|IM_MOD_|VCRUNTIME|MSVCP|ucrtbase|api-ms-win-crt|zlib|png|jpeg|tiff|webp|heif|de265|x265|lcms)[^\r\n]*\.dll\b') {
    throw 'The Windows executable has a non-system DLL dependency'
}

$headerReport = Join-Path $reportDirectory 'headers.txt'
Invoke-VsCommand $vsDevCmd "dumpbin /HEADERS `"$binary`" > `"$headerReport`"" $vsHostArchitecture
$headerText = Get-Content $headerReport -Raw
$expectedMachine = if ($Architecture -eq 'ARM64') { 'ARM64' } else { 'x64' }
if ($headerText -notmatch "(?im)^\s*[0-9A-F]+\s+machine\s+\($([regex]::Escape($expectedMachine))\)") {
    throw "The executable does not contain the expected $expectedMachine PE machine header"
}

$hash = (Get-FileHash -Algorithm SHA256 $artifact).Hash.ToLowerInvariant()
Set-Content -Path "$artifact.sha256" -Value "$hash  $([IO.Path]::GetFileName($artifact))"
$report = [ordered]@{
    schema_version = 1
    phase = 2
    target = "windows-$assetArchitecture-$Quantum"
    status = 'passed'
    imagemagick_ref = $ImageMagickRef
    dependencies_ref = $DependenciesRef
    architecture = $Architecture
    quantum = $Quantum
    host_architecture = $vsHostArchitecture
    artifact = [ordered]@{
        filename = [IO.Path]::GetFileName($artifact)
        sha256 = $hash
        static_runtime = $true
        pdb_present = $pdbPresent
    }
    tests = [ordered]@{
        version = $true
        architecture = $true
        quantum = $true
        format_listing = $true
        jpeg_read_write = $true
        webp_read_write = $true
        tiff_read_write = $true
        avif_read_write = $true
        heic_read_write = $true
        heif_read_write = $true
        x265_version = $x265.Version
        x265_source_url = $x265.SourceUrl
        x265_source_sha256 = $x265.SourceSha256
        x265_patch_sha256 = (Get-FileHash -Algorithm SHA256 (Join-Path $repositoryRoot 'patches\windows\libheif-enable-static-x265.patch')).Hash.ToLowerInvariant()
        isolated_directory = $true
        third_party_dlls = $true
    }
}
$report | ConvertTo-Json -Depth 8 | Set-Content (Join-Path $reportDirectory 'phase2-report.json')
Write-Host "Phase 2 Windows build passed: $artifact"
