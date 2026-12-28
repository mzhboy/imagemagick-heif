param(
    [Parameter(Mandatory = $true)][string]$BuildDirectory,
    [Parameter(Mandatory = $true)][string]$Prefix,
    [int]$Jobs = 0
)

$ErrorActionPreference = 'Stop'
if ($Jobs -le 0) { $Jobs = [Environment]::ProcessorCount }
cmake --build $BuildDirectory --parallel $Jobs --target install
$binary = Join-Path $Prefix 'bin/magick.exe'
if (-not (Test-Path $binary)) { throw "Expected executable was not produced: $binary" }
Write-Host "Built $binary"
