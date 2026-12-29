param(
    [Parameter(Mandatory = $true)][string]$ArtifactsRoot,
    [Parameter(Mandatory = $true)][ValidateSet('x86_64', 'arm64')][string]$TargetArchitecture
)

$ErrorActionPreference = 'Stop'
$repositoryRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$artifactDirectories = @(
    Get-ChildItem -Path $ArtifactsRoot -Directory -Filter "imagemagick-windows-$TargetArchitecture-static-*" -ErrorAction SilentlyContinue |
        Sort-Object Name
)
if ($artifactDirectories.Count -eq 0) {
    throw "No Windows artifacts found for $TargetArchitecture under $ArtifactsRoot"
}

function Resolve-Python {
    foreach ($name in @('python.exe', 'python3.exe')) {
        $command = Get-Command $name -ErrorAction SilentlyContinue
        if ($null -ne $command) { return $command.Source }
    }
    $launcher = Get-Command 'py.exe' -ErrorAction SilentlyContinue
    if ($null -ne $launcher) { return $launcher.Source }
    throw 'Python 3.12 or newer is required to re-test Windows artifacts'
}

function Resolve-SevenZip {
    $command = Get-Command '7z.exe' -ErrorAction SilentlyContinue
    if ($null -ne $command) { return $command.Source }
    $candidates = @()
    if ($env:ProgramFiles) { $candidates += (Join-Path $env:ProgramFiles '7-Zip\7z.exe') }
    if (${env:ProgramFiles(x86)}) { $candidates += (Join-Path ${env:ProgramFiles(x86)} '7-Zip\7z.exe') }
    foreach ($candidate in $candidates) {
        if (Test-Path $candidate) { return $candidate }
    }
    throw '7z.exe is required to extract the Windows artifacts'
}

$python = Resolve-Python
$sevenZip = Resolve-SevenZip
$workRoot = Join-Path $repositoryRoot 'tmp\retest-windows'
New-Item -ItemType Directory -Force -Path $workRoot | Out-Null
$summary = @()

foreach ($artifactDirectory in $artifactDirectories) {
    $packages = @(Get-ChildItem -Path $artifactDirectory.FullName -Recurse -File | Where-Object {
        $_.Extension -ieq '.7z' -or $_.Extension -ieq '.zip'
    })
    if ($packages.Count -ne 1) {
        throw "Expected one portable package in $($artifactDirectory.FullName), found $($packages.Count)"
    }
    $package = $packages[0]
    $packageHash = (Get-FileHash -Algorithm SHA256 $package.FullName).Hash.ToLowerInvariant()
    $checksumFile = Get-ChildItem -Path $artifactDirectory.FullName -Recurse -File -Filter "$($package.Name).sha256" | Select-Object -First 1
    if ($null -eq $checksumFile) {
        throw "Checksum file not found for $($package.Name)"
    }
    $recordedHash = ((Get-Content -LiteralPath $checksumFile.FullName -Raw).Trim() -split '\s+')[0].ToLowerInvariant()
    if ($recordedHash -ne $packageHash) {
        throw "Checksum mismatch for $($package.Name)"
    }

    $extractDirectory = Join-Path $workRoot $artifactDirectory.Name
    if (Test-Path $extractDirectory) { Remove-Item -Recurse -Force $extractDirectory }
    New-Item -ItemType Directory -Force -Path $extractDirectory | Out-Null
    if ($package.Extension -ieq '.7z') {
        & $sevenZip x -y "-o$extractDirectory" $package.FullName | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "Could not extract $($package.Name)" }
    }
    else {
        Expand-Archive -LiteralPath $package.FullName -DestinationPath $extractDirectory -Force
    }

    $magick = Join-Path $extractDirectory 'magick.exe'
    if (-not (Test-Path $magick)) {
        throw "magick.exe was not found at the root of $($package.Name)"
    }
    $forbidden = @(Get-ChildItem -Path $extractDirectory -Recurse -File | Where-Object {
        $_.Extension -ieq '.dll' -or $_.Extension -ieq '.pdb'
    })
    if ($forbidden.Count -gt 0) {
        throw "DLL or PDB files found after extracting $($package.Name)"
    }

    $quantum = $null
    if ($artifactDirectory.Name -match '-(Q8|Q16-HDRI|Q16)$') { $quantum = $Matches[1] }
    $runtimeReport = Join-Path $artifactDirectory.FullName 'retest-RUNTIME.json'
    $runtimeArguments = @(
        (Join-Path $repositoryRoot 'scripts\verify\verify-runtime.py'),
        $magick
    )
    if ($null -ne $quantum) { $runtimeArguments += @('--quantum', $quantum) }
    $runtimeArguments += @(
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
        '--work-directory', $workRoot,
        '--output', $runtimeReport
    )
    & $python @runtimeArguments | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Runtime verification failed for $($package.Name)" }

    $formatsReport = Join-Path $artifactDirectory.FullName 'retest-FORMATS.json'
    & $python (Join-Path $repositoryRoot 'scripts\verify\verify-formats.py') $magick `
        --work-directory $workRoot --output $formatsReport | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Format verification failed for $($package.Name)" }

    $rawReport = Join-Path $artifactDirectory.FullName 'retest-RAW.json'
    & $python (Join-Path $repositoryRoot 'scripts\verify\verify-raw.py') $magick `
        (Join-Path $repositoryRoot 'tests\fixtures\raw') `
        --work-directory $workRoot --require --output $rawReport | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "RAW verification failed for $($package.Name)" }

    $phase2Report = Get-ChildItem -Path $artifactDirectory.FullName -Recurse -File -Filter 'phase2-report.json' | Select-Object -First 1
    if ($null -ne $phase2Report) {
        $phase2 = Get-Content -LiteralPath $phase2Report.FullName -Raw | ConvertFrom-Json
        if ($phase2.status -ne 'passed') {
            throw "Original phase2-report.json did not pass for $($package.Name)"
        }
    }

    $summary += [ordered]@{
        artifact = $artifactDirectory.Name
        package = $package.Name
        sha256 = $packageHash
        archive_format = $package.Extension.TrimStart('.').ToLowerInvariant()
        runtime_passed = $true
        formats_passed = $true
        raw_passed = $true
        no_dll_or_pdb = $true
    }
}

$summary | ConvertTo-Json -Depth 8 | Set-Content -Path (Join-Path $ArtifactsRoot 'retest-summary.json')
Write-Host "Windows artifact re-test passed for $($artifactDirectories.Count) artifacts"
