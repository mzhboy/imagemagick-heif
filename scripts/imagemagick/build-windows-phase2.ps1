param(
    [string]$ImageMagickRef = '',
    [string]$DependenciesRef = '',
    [ValidateSet('x64', 'ARM64')][string]$Architecture = 'x64',
    [ValidateSet('Q8', 'Q16', 'Q16-HDRI')][string]$Quantum = 'Q16',
    [ValidateSet('7z', 'zip')][string]$ArchiveFormat = '7z',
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

function Resolve-Archiver {
    param([Parameter(Mandatory = $true)][ValidateSet('7z', 'zip')][string]$ArchiveFormat)

    if ($ArchiveFormat -eq 'zip') { return '' }
    $command = Get-Command '7z.exe' -ErrorAction SilentlyContinue
    if ($null -ne $command) { return $command.Source }

    $candidates = @()
    if ($env:ProgramFiles) { $candidates += (Join-Path $env:ProgramFiles '7-Zip\7z.exe') }
    if (${env:ProgramFiles(x86)}) { $candidates += (Join-Path ${env:ProgramFiles(x86)} '7-Zip\7z.exe') }
    foreach ($candidate in $candidates) {
        if (Test-Path $candidate) { return $candidate }
    }
    throw '7z.exe is required when ArchiveFormat is 7z'
}

function Get-PythonInvocation {
    $candidates = @(
        [pscustomobject]@{ Name = 'python.exe'; Prefix = @() },
        [pscustomobject]@{ Name = 'python3.exe'; Prefix = @() },
        [pscustomobject]@{ Name = 'py.exe'; Prefix = @('-3') }
    )
    foreach ($candidate in $candidates) {
        $command = Get-Command $candidate.Name -ErrorAction SilentlyContinue
        if ($null -ne $command) {
            return [pscustomobject]@{
                Command = $command.Source
                Prefix = @($candidate.Prefix)
            }
        }
    }
    throw 'Python 3.12 or newer is required for Windows build and verification'
}

function Test-PythonVersion {
    param([Parameter(Mandatory = $true)]$Python)

    $arguments = @()
    if ($Python.Prefix.Count -gt 0) { $arguments += $Python.Prefix }
    $arguments += @('-c', 'import sys; raise SystemExit(0 if sys.version_info >= (3, 12) else 1)')
    & $Python.Command @arguments
    if ($LASTEXITCODE -ne 0) {
        throw 'Python 3.12 or newer is required for Windows build and verification'
    }
}

function Invoke-PythonScript {
    param(
        [Parameter(Mandatory = $true)][string]$Script,
        [string[]]$Arguments = @(),
        [string]$WorkingDirectory = $workspace
    )

    $python = Get-PythonInvocation
    $allArguments = @()
    if ($python.Prefix.Count -gt 0) { $allArguments += $python.Prefix }
    $allArguments += @($Script)
    $allArguments += $Arguments
    Invoke-Native $python.Command $allArguments $WorkingDirectory
}

function New-WindowsPortablePackage {
    param(
        [Parameter(Mandatory = $true)][string]$BinaryDirectory,
        [Parameter(Mandatory = $true)][string]$ArtifactRoot,
        [Parameter(Mandatory = $true)][string]$ImageMagickSource,
        [Parameter(Mandatory = $true)][string]$StagingDirectory,
        [Parameter(Mandatory = $true)][string]$OutputPath,
        [Parameter(Mandatory = $true)][ValidateSet('7z', 'zip')][string]$ArchiveFormat,
        [string]$SevenZipPath = ''
    )

    if (Test-Path $StagingDirectory) { Remove-Item -Recurse -Force $StagingDirectory }
    New-Item -ItemType Directory -Force -Path $StagingDirectory | Out-Null

    $executables = @(Get-ChildItem -Path $BinaryDirectory -Filter '*.exe' -File -ErrorAction SilentlyContinue | Sort-Object Name)
    $magickExecutable = $executables | Where-Object { $_.Name -ieq 'magick.exe' } | Select-Object -First 1
    if ($executables.Count -eq 0 -or $null -eq $magickExecutable) {
        throw "The build did not produce magick.exe in $BinaryDirectory"
    }
    foreach ($executable in $executables) {
        Copy-Item $executable.FullName (Join-Path $StagingDirectory $executable.Name) -Force
    }

    foreach ($profilePath in @(
        (Join-Path $BinaryDirectory 'sRGB.icc'),
        (Join-Path $ArtifactRoot 'sRGB.icc')
    )) {
        if (Test-Path $profilePath) {
            Copy-Item $profilePath (Join-Path $StagingDirectory 'sRGB.icc') -Force
            break
        }
    }

    foreach ($licensePath in @(
        (Join-Path $ImageMagickSource 'LICENSE'),
        (Join-Path $ImageMagickSource 'LICENSE.md')
    )) {
        if (Test-Path $licensePath) {
            Copy-Item $licensePath (Join-Path $StagingDirectory 'LICENSE.txt') -Force
            break
        }
    }

    foreach ($noticePath in @(
        (Join-Path $ArtifactRoot 'NOTICE.txt'),
        (Join-Path $ImageMagickSource 'NOTICE'),
        (Join-Path $ImageMagickSource 'NOTICE.txt')
    )) {
        if (Test-Path $noticePath) {
            Copy-Item $noticePath (Join-Path $StagingDirectory 'NOTICE.txt') -Force
            break
        }
    }

    foreach ($changeLogPath in @(
        (Join-Path $ImageMagickSource 'ChangeLog.md'),
        (Join-Path $ImageMagickSource 'ChangeLog')
    )) {
        if (Test-Path $changeLogPath) {
            Copy-Item $changeLogPath (Join-Path $StagingDirectory 'ChangeLog.md') -Force
            break
        }
    }

    $forbiddenFiles = @(Get-ChildItem -Path $StagingDirectory -Recurse -File | Where-Object {
        $_.Extension -ieq '.dll' -or $_.Extension -ieq '.pdb'
    })
    if ($forbiddenFiles.Count -gt 0) {
        throw "Forbidden DLL or PDB files were staged: $($forbiddenFiles.FullName -join ', ')"
    }

    if (Test-Path $OutputPath) { Remove-Item -Force $OutputPath }
    if ($ArchiveFormat -eq '7z') {
        if ([string]::IsNullOrWhiteSpace($SevenZipPath)) {
            throw 'The 7-Zip executable is required for 7z packaging'
        }
        Invoke-Native $SevenZipPath @('a', '-t7z', '-mx=9', $OutputPath, '*') $StagingDirectory
    }
    else {
        Compress-Archive -Path (Join-Path $StagingDirectory '*') -DestinationPath $OutputPath -CompressionLevel Optimal -Force
    }
    if (-not (Test-Path $OutputPath)) {
        throw "The Windows portable package was not created: $OutputPath"
    }
}

function Expand-PortablePackage {
    param(
        [Parameter(Mandatory = $true)][string]$ArchivePath,
        [Parameter(Mandatory = $true)][string]$Destination,
        [Parameter(Mandatory = $true)][ValidateSet('7z', 'zip')][string]$ArchiveFormat,
        [string]$SevenZipPath = ''
    )

    if (Test-Path $Destination) { Remove-Item -Recurse -Force $Destination }
    New-Item -ItemType Directory -Force -Path $Destination | Out-Null
    if ($ArchiveFormat -eq '7z') {
        if ([string]::IsNullOrWhiteSpace($SevenZipPath)) {
            throw 'The 7-Zip executable is required for 7z extraction'
        }
        Invoke-Native $SevenZipPath @('x', '-y', "-o$Destination", $ArchivePath) $buildRoot
    }
    else {
        Expand-Archive -LiteralPath $ArchivePath -DestinationPath $Destination -Force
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

function Get-DependencyManifest {
    $python = Get-PythonInvocation
    $arguments = @()
    if ($python.Prefix.Count -gt 0) { $arguments += $python.Prefix }
    $arguments += @(
        (Join-Path $repositoryRoot 'scripts\common\dependency-manifest.py'),
        (Join-Path $repositoryRoot 'manifests\dependencies.yml'),
        '--json'
    )
    $jsonLines = & $python.Command @arguments
    if ($LASTEXITCODE -ne 0) {
        throw 'Could not read manifests\dependencies.yml with the shared Python parser'
    }
    return (($jsonLines -join "`n") | ConvertFrom-Json)
}

function Get-ImageMagickManifestValue {
    param([Parameter(Mandatory = $true)][string]$Field)

    $python = Get-PythonInvocation
    $arguments = @()
    if ($python.Prefix.Count -gt 0) { $arguments += $python.Prefix }
    $arguments += @(
        (Join-Path $repositoryRoot 'scripts\common\imagemagick-manifest.py'),
        (Join-Path $repositoryRoot 'manifests\imagemagick.yml'),
        $Field
    )
    $value = ((& $python.Command @arguments) -join '').Trim()
    if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($value)) {
        throw "Could not read $Field from manifests\imagemagick.yml"
    }
    return $value
}

function Find-LibheifSourceDirectory {
    $candidates = @(
        Get-ChildItem -Path $workspace -Directory -Recurse -Filter 'heif' -ErrorAction SilentlyContinue |
            Where-Object {
                $cmake = Join-Path $_.FullName 'CMakeLists.txt'
                (Test-Path $cmake) -and
                    ((Get-Content -LiteralPath $cmake -Raw) -match '(?im)project\s*\(\s*libheif\b')
            } |
            ForEach-Object { $_.FullName } |
            Sort-Object -Unique
    )
    $withConfig = @($candidates | Where-Object { Test-Path (Join-Path $_ '.ImageMagick\Config.txt') })
    if ($withConfig.Count -eq 1) { return $withConfig[0] }
    if ($candidates.Count -ne 1) {
        throw "Expected one libheif source directory under $workspace, found $($candidates.Count)"
    }
    return $candidates[0]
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
        '-DENABLE_MULTILIB=ON',
        '-DENABLE_HDR10_PLUS=OFF',
        '-DENABLE_LIBVMAF=OFF'
    )
    Invoke-Native 'cmake.exe' @('--build', $buildDirectory, '--config', 'Release', '--parallel', "$Jobs", '--target', 'x265-static-archive')

    $library = Join-Path $buildDirectory 'Release\x265-static.lib'
    if (-not (Test-Path $library)) {
        throw "The merged multilib x265-static.lib was not produced: $library"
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
        Library = $library
        SourceUrl = $Source.Url
        SourceSha256 = $Source.Sha256
    }
}

function Install-X265Source {
    param(
        [Parameter(Mandatory = $true)][string]$Version,
        [Parameter(Mandatory = $true)][string]$SourceUrl,
        [Parameter(Mandatory = $true)][string]$ExpectedHash
    )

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

$python = Get-PythonInvocation
Test-PythonVersion $python
$pythonCommand = $python.Command
$pythonPrefix = @()
if ($python.Prefix.Count -gt 0) { $pythonPrefix = @($python.Prefix) }
$pythonVersionArguments = @($pythonPrefix + @('-c', 'import platform; print(platform.python_version())'))
$pythonVersion = ((& $python.Command @pythonVersionArguments) -join '').Trim()
if ([string]::IsNullOrWhiteSpace($ImageMagickRef)) {
    $ImageMagickRef = Get-ImageMagickManifestValue 'upstream.ref'
}
if ([string]::IsNullOrWhiteSpace($DependenciesRef)) {
    $DependenciesRef = Get-ImageMagickManifestValue 'windows.dependencies_ref'
}
$dependenciesRelease = Get-ImageMagickManifestValue 'windows.dependencies_release'
$configureRelease = Get-ImageMagickManifestValue 'windows.configure_release'
$dependencyManifest = Get-DependencyManifest

Invoke-Native 'git' @('clone', '--depth', '1', '--branch', $ImageMagickRef, 'https://github.com/ImageMagick/ImageMagick.git', $imageMagickDirectory)
Invoke-Native 'git' @('clone', '--filter=blob:none', 'https://github.com/ImageMagick/Dependencies.git', $dependenciesDirectory)
Invoke-Native 'git' @('-C', $dependenciesDirectory, 'fetch', '--depth', '1', 'origin', $DependenciesRef)
Invoke-Native 'git' @('-C', $dependenciesDirectory, 'checkout', '--detach', $DependenciesRef)

Invoke-Native 'cmd.exe' @('/d', '/s', '/c', "`"$imageMagickDirectory\.github\build\windows\download-configure.cmd`"")
Invoke-Native 'cmd.exe' @('/d', '/s', '/c', "`"$dependenciesDirectory\clone-dependencies.cmd`"") $dependenciesDirectory
$libheifSourceDirectory = Find-LibheifSourceDirectory
$heifSourceReport = Join-Path $reportDirectory 'heif-source.json'
Invoke-PythonScript -Script (Join-Path $repositoryRoot 'scripts\common\heif-version.py') -Arguments @(
    $libheifSourceDirectory,
    '--expected-version', [string]$dependencyManifest.libheif.version,
    '--output', $heifSourceReport,
    '--quiet'
)
$heifSourceInfo = Get-Content -LiteralPath $heifSourceReport -Raw | ConvertFrom-Json
if ((-not [bool]$heifSourceInfo.matches_expected) -or
    ([string]$heifSourceInfo.version -ne [string]$dependencyManifest.libheif.version)) {
    throw 'The Windows ImageMagick/heif version does not match manifests\dependencies.yml'
}

$x265Source = Install-X265Source `
    -Version ([string]$dependencyManifest.x265.version) `
    -SourceUrl ([string]$dependencyManifest.x265.source_url) `
    -ExpectedHash ([string]$dependencyManifest.x265.sha256)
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
$archiveExtension = if ($ArchiveFormat -eq 'zip') { 'zip' } else { '7z' }
$artifact = Join-Path $artifactDirectory "$outputPrefix.$archiveExtension"
$sevenZipPath = Resolve-Archiver $ArchiveFormat
$stagingDirectory = Join-Path $buildRoot 'portable'
New-WindowsPortablePackage `
    -BinaryDirectory (Join-Path $artifactRoot 'bin') `
    -ArtifactRoot $artifactRoot `
    -ImageMagickSource $imageMagickDirectory `
    -StagingDirectory $stagingDirectory `
    -OutputPath $artifact `
    -ArchiveFormat $ArchiveFormat `
    -SevenZipPath $sevenZipPath

$testDirectory = Join-Path $buildRoot 'isolated-package'
Expand-PortablePackage `
    -ArchivePath $artifact `
    -Destination $testDirectory `
    -ArchiveFormat $ArchiveFormat `
    -SevenZipPath $sevenZipPath
$isolatedBinary = Join-Path $testDirectory 'magick.exe'
if (-not (Test-Path $isolatedBinary)) {
    throw "magick.exe was not found at the root of the extracted package: $testDirectory"
}

$packageFiles = @(Get-ChildItem -Path $testDirectory -Recurse -File | Sort-Object FullName)
$forbiddenPackageFiles = @($packageFiles | Where-Object {
    $_.Extension -ieq '.dll' -or $_.Extension -ieq '.pdb'
})
if ($forbiddenPackageFiles.Count -gt 0) {
    throw "DLL or PDB files were found in the portable package: $($forbiddenPackageFiles.FullName -join ', ')"
}
$packagedExecutables = @($packageFiles | Where-Object { $_.Extension -ieq '.exe' } | Sort-Object Name)
$packagedMagick = $packagedExecutables | Where-Object { $_.Name -ieq 'magick.exe' } | Select-Object -First 1
if ($null -eq $packagedMagick) {
    throw 'The portable package does not contain magick.exe'
}
$packageMembers = @()
foreach ($file in $packageFiles) {
    $relativePath = $file.FullName.Substring($testDirectory.Length).TrimStart([char]'\').Replace('\', '/')
    $packageMembers += [ordered]@{
        path = $relativePath
        size = $file.Length
        sha256 = (Get-FileHash -Algorithm SHA256 $file.FullName).Hash.ToLowerInvariant()
    }
}

Remove-Item Env:MAGICK_HOME, Env:MAGICK_CONFIGURE_PATH, Env:MAGICK_CODER_MODULE_PATH, Env:MAGICK_FILTER_MODULE_PATH -ErrorAction SilentlyContinue
$verifyWorkDirectory = Join-Path $buildRoot 'verify-tmp'
New-Item -ItemType Directory -Force -Path $verifyWorkDirectory | Out-Null
$runtimeReport = Join-Path $reportDirectory 'RUNTIME.json'
$runtimeLog = Join-Path $reportDirectory 'runtime-verification.txt'
$runtimeArguments = @()
if ($python.Prefix.Count -gt 0) { $runtimeArguments += $python.Prefix }
$runtimeArguments += @(
    (Join-Path $repositoryRoot 'scripts\verify\verify-runtime.py'),
    $isolatedBinary,
    '--quantum', $Quantum,
    '--require-zero-configuration',
    '--require-delegate', 'heic',
    '--require-delegate', 'jxl',
    '--require-delegate', 'lcms',
    '--require-delegate', 'raw',
    '--require-delegate', 'jp2',
    '--require-format-rw', 'PNG',
    '--require-format-rw', 'JPEG',
    '--require-format-rw', 'TIFF',
    '--require-format-rw', 'WEBP',
    '--require-format-rw', 'AVIF',
    '--require-format-rw', 'HEIC',
    '--require-format-rw', 'HEIF',
    '--require-format-rw', 'GIF',
    '--require-format-rw', 'JXL',
    '--require-format-rw', 'JP2',
    '--require-format-rw', 'J2K',
    '--require-format-rw', 'BMP',
    '--work-directory', $verifyWorkDirectory,
    '--version-output', (Join-Path $reportDirectory 'version.txt'),
    '--format-list-output', (Join-Path $reportDirectory 'formats.txt'),
    '--output', $runtimeReport
)
& $python.Command @runtimeArguments 1> $runtimeLog 2>&1
if ($LASTEXITCODE -ne 0) { throw "Runtime verification failed; see $runtimeLog" }
$runtimeResult = Get-Content -LiteralPath $runtimeReport -Raw | ConvertFrom-Json
if (-not $runtimeResult.passed) { throw 'Runtime verification reported a failure' }

$companionResults = @()
$iccProfileTested = $false
Push-Location $testDirectory
try {
    foreach ($executable in $packagedExecutables) {
        $companionOutput = @(& $executable.FullName -version)
        if ($LASTEXITCODE -ne 0 -or ($companionOutput -join "`n") -notmatch 'ImageMagick') {
            throw "$($executable.Name) -version failed in the extracted package"
        }
        $companionResults += $executable.Name
    }

    $packageProfile = Join-Path $testDirectory 'sRGB.icc'
    if (Test-Path $packageProfile) {
        & $isolatedBinary -size 64x64 gradient:red-blue -depth 16 icc-source.tif
        if ($LASTEXITCODE -ne 0) { throw 'Could not generate the ICC test image' }
        & $isolatedBinary icc-source.tif -profile $packageProfile icc-assigned.tif
        if ($LASTEXITCODE -ne 0) { throw 'Could not attach the packaged sRGB ICC profile' }
        $iccProfiles = [string](& $isolatedBinary identify -format '%[profiles]' icc-assigned.tif)
        if ($LASTEXITCODE -ne 0 -or $iccProfiles -notmatch '(?i)\bicc\b') {
            throw "The packaged sRGB ICC profile was not preserved: $iccProfiles"
        }
        & $isolatedBinary icc-assigned.tif +profile icc icc-removed.tif
        if ($LASTEXITCODE -ne 0) { throw 'Could not remove the ICC profile' }
        $removedProfiles = [string](& $isolatedBinary identify -format '%[profiles]' icc-removed.tif 2>$null)
        if ($LASTEXITCODE -ne 0 -or $removedProfiles -match '(?i)\bicc\b') {
            throw "The ICC profile was not removed: $removedProfiles"
        }
        $iccProfileTested = $true
    }
}
finally {
    Pop-Location
}

$formatsReport = Join-Path $reportDirectory 'FORMATS.json'
$formatsLog = Join-Path $reportDirectory 'formats-verification.txt'
$pythonArguments = @()
if ($python.Prefix.Count -gt 0) { $pythonArguments += $python.Prefix }
$pythonArguments += @(
    (Join-Path $repositoryRoot 'scripts\verify\verify-formats.py'),
    $isolatedBinary,
    '--work-directory', $verifyWorkDirectory,
    '--output', $formatsReport
)
& $pythonCommand @pythonArguments 1> $formatsLog 2>&1
if ($LASTEXITCODE -ne 0) { throw "Format verification failed; see $formatsLog" }
$formatsResult = Get-Content -LiteralPath $formatsReport -Raw | ConvertFrom-Json
if (-not $formatsResult.all_required_passed) {
    throw 'Format verification reported a required failure'
}

$rawReport = Join-Path $reportDirectory 'RAW.json'
$rawLog = Join-Path $reportDirectory 'raw-verification.txt'
$rawArguments = @()
if ($python.Prefix.Count -gt 0) { $rawArguments += $python.Prefix }
$rawArguments += @(
    (Join-Path $repositoryRoot 'scripts\verify\verify-raw.py'),
    $isolatedBinary,
    (Join-Path $repositoryRoot 'tests\fixtures\raw'),
    '--work-directory', $verifyWorkDirectory,
    '--require',
    '--output', $rawReport
)
& $pythonCommand @rawArguments 1> $rawLog 2>&1
if ($LASTEXITCODE -ne 0) { throw "RAW verification failed; see $rawLog" }
$rawResult = Get-Content -LiteralPath $rawReport -Raw | ConvertFrom-Json
if (-not $rawResult.all_required_passed) {
    throw 'RAW verification reported a required failure'
}

$expectedMachine = if ($Architecture -eq 'ARM64') { 'ARM64' } else { 'x64' }
$thirdPartyDllPattern = '(?im)\b(CORE_RL_|IM_MOD_|VCRUNTIME|MSVCP|ucrtbase|api-ms-win-crt|zlib|png|jpeg|tiff|webp|heif|de265|x265|lcms|jxl|openjp|openjpeg|libraw|raw|aom|hwy|brotli|zstd|bzip|lzma|xml|exr|fftw|flif|rsvg|cairo|pango|raqm)[^\r\n]*\.dll\b'
$combinedDependencies = @()
$combinedHeaders = @()
foreach ($executable in $packagedExecutables) {
    $dependencyPath = Join-Path $reportDirectory ("dependents-{0}.txt" -f $executable.BaseName)
    Invoke-VsCommand $vsDevCmd "dumpbin /DEPENDENTS `"$($executable.FullName)`" > `"$dependencyPath`"" $vsHostArchitecture
    $dependencyText = Get-Content -LiteralPath $dependencyPath -Raw
    if ($dependencyText -match $thirdPartyDllPattern) {
        throw "The Windows executable $($executable.Name) has a non-system DLL dependency"
    }
    $combinedDependencies += "=== $($executable.Name) ===`n$dependencyText"

    $headerPath = Join-Path $reportDirectory ("headers-{0}.txt" -f $executable.BaseName)
    Invoke-VsCommand $vsDevCmd "dumpbin /HEADERS `"$($executable.FullName)`" > `"$headerPath`"" $vsHostArchitecture
    $headerText = Get-Content -LiteralPath $headerPath -Raw
    if ($headerText -notmatch "(?im)^\s*[0-9A-F]+\s+machine\s+\($([regex]::Escape($expectedMachine))\)") {
        throw "$($executable.Name) does not contain the expected $expectedMachine PE machine header"
    }
    $combinedHeaders += "=== $($executable.Name) ===`n$headerText"
}
Set-Content -Path (Join-Path $reportDirectory 'dependents.txt') -Value $combinedDependencies
Set-Content -Path (Join-Path $reportDirectory 'headers.txt') -Value $combinedHeaders

$hash = (Get-FileHash -Algorithm SHA256 $artifact).Hash.ToLowerInvariant()
Set-Content -Path "$artifact.sha256" -Value "$hash  $([IO.Path]::GetFileName($artifact))"
$advancedFailed = @()
if ($null -ne $formatsResult.advanced_failed) { $advancedFailed = @($formatsResult.advanced_failed) }
$heifConfigVersion = $null
if ($null -ne $heifSourceInfo.config_version) { $heifConfigVersion = [string]$heifSourceInfo.config_version }
$heifVersionVerified = [bool](
    $heifSourceInfo.matches_expected -and
    ([string]$heifSourceInfo.version -eq [string]$dependencyManifest.libheif.version)
)
$report = [ordered]@{
    schema_version = 1
    phase = 2
    target = "windows-$assetArchitecture-$Quantum"
    status = 'passed'
    imagemagick_ref = $ImageMagickRef
    dependencies_release = $dependenciesRelease
    dependencies_ref = $DependenciesRef
    configure_release = $configureRelease
    architecture = $Architecture
    quantum = $Quantum
    host_architecture = $vsHostArchitecture
    python_version = $pythonVersion
    libheif = [ordered]@{
        version = [string]$heifSourceInfo.version
        source = 'ImageMagick/heif'
        source_root = [string]$heifSourceInfo.source_root
        reported_by = @($heifSourceInfo.reported_by)
        cmake_version = [string]$heifSourceInfo.cmake_version
        config_version = $heifConfigVersion
        git_commit = $heifSourceInfo.git_commit
        commit_subject = $heifSourceInfo.commit_subject
        commit_subject_mentions_version = $heifSourceInfo.commit_subject_mentions_version
        dependencies_ref = $DependenciesRef
        matches_expected = $heifVersionVerified
    }
    artifact = [ordered]@{
        filename = [IO.Path]::GetFileName($artifact)
        archive_format = $ArchiveFormat
        sha256 = $hash
        size = (Get-Item $artifact).Length
        static_runtime = $true
        pdb_present = $pdbPresent
        members = $packageMembers
    }
    tests = [ordered]@{
        package_extracted = $true
        version = [bool]$runtimeResult.version_ok
        architecture = $true
        quantum = [bool]$runtimeResult.quantum_passed
        format_listing = [bool]$runtimeResult.format_listing_ok
        formats_all_required_passed = [bool]$formatsResult.all_required_passed
        advanced_format_tests_passed = [bool]($advancedFailed.Count -eq 0)
        raw_fixtures_passed = [bool]$rawResult.all_required_passed
        raw_fixture_count = [int]$rawResult.fixture_count
        lcms_delegate = [bool]$runtimeResult.required_delegates.lcms
        icc_profile_assignment = $iccProfileTested
        companion_executables = $companionResults
        magick_subcommand = [bool]$runtimeResult.subcommand_identify
        runtime_verification_passed = [bool]$runtimeResult.passed
        libheif_source_version_verified = $heifVersionVerified
        x265_version = $x265.Version
        x265_source_url = $x265.SourceUrl
        x265_source_sha256 = $x265.SourceSha256
        x265_patch_sha256 = (Get-FileHash -Algorithm SHA256 (Join-Path $repositoryRoot 'patches\windows\libheif-enable-static-x265.patch')).Hash.ToLowerInvariant()
        isolated_directory = $true
        third_party_dlls = $true
    }
}
$report | ConvertTo-Json -Depth 12 | Set-Content (Join-Path $reportDirectory 'phase2-report.json')
Write-Host "Windows portable build passed: $artifact"
