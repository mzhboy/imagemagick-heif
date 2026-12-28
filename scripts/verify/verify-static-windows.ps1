param(
    [Parameter(Mandatory = $true)][string]$Binary
)

$ErrorActionPreference = 'Stop'
if (-not (Test-Path $Binary)) { throw "Executable not found: $Binary" }
$dumpbin = Get-Command dumpbin.exe -ErrorAction SilentlyContinue
if (-not $dumpbin) { throw 'dumpbin.exe is required for Windows dependency verification' }
$dependencies = & $dumpbin.Source /DEPENDENTS $Binary
$unexpected = $dependencies | Select-String -Pattern '(?i)(libjpeg|libpng|libheif|libde265|x265|zlib|lcms|ImageMagick)' 
if ($unexpected) { throw "Third-party dependency detected in $Binary`n$unexpected" }
Write-Host "No known third-party DLL dependency reported for $Binary"
