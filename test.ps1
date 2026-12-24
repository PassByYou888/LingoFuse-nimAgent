param(
    [switch]$SkipBuild,
    [switch]$Clean
)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
if (-not $SkipBuild) {
    & (Join-Path $root 'build.ps1') -Clean:$Clean
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

$testExe = Join-Path $root 'temp\build\client_self_test.exe'
if (-not (Test-Path -LiteralPath $testExe)) {
    Write-Error 'client_self_test.exe not found; run build.ps1 first'
    exit 1
}
& $testExe
if ($LASTEXITCODE -ne 0) {
    Write-Error 'client self test failed'
    exit $LASTEXITCODE
}
Write-Host 'Nim client self test passed.'
exit 0