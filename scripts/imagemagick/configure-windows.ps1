param(
    [Parameter(Mandatory = $true)][string]$Source,
    [Parameter(Mandatory = $true)][string]$BuildDirectory,
    [Parameter(Mandatory = $true)][ValidateSet('Q8', 'Q16', 'Q16-HDRI')][string]$Quantum,
    [ValidateSet('x64', 'ARM64')][string]$Architecture = 'x64'
)

$ErrorActionPreference = 'Stop'
$quantumDepth = if ($Quantum -eq 'Q8') { 8 } else { 16 }
$hdri = if ($Quantum -eq 'Q16-HDRI') { 'ON' } else { 'OFF' }

New-Item -ItemType Directory -Force -Path $BuildDirectory | Out-Null
cmake -S $Source -B $BuildDirectory -G Ninja `
    -DCMAKE_BUILD_TYPE=Release `
    -DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreaded `
    -DCMAKE_SYSTEM_PROCESSOR=$Architecture `
    -DWITH_MODULES=OFF `
    -DQUANTUM_DEPTH=$quantumDepth `
    -DHDRI_ENABLE=$hdri
