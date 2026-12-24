param(
    [switch]$Clean,
    [string]$NimPath,
    [string]$GccDir,
    [string]$BinaryDir
)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$tempDir = Join-Path $root 'temp'
$buildDir = Join-Path $tempDir 'build'
$cacheRoot = Join-Path $tempDir 'nimcache'

if ($Clean -and (Test-Path -LiteralPath $tempDir)) {
    Get-ChildItem -LiteralPath $tempDir -Force -ErrorAction SilentlyContinue | ForEach-Object {
        Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue
    }
}
New-Item -ItemType Directory -Force -Path $buildDir, $cacheRoot | Out-Null

function Resolve-Nim {
    $candidates = @()
    if ($NimPath) { $candidates += $NimPath }
    if ($env:LF_NIM) { $candidates += $env:LF_NIM }
    $cmd = Get-Command nim.exe -ErrorAction SilentlyContinue
    if ($cmd) { $candidates += $cmd.Source }
    foreach ($item in $candidates) {
        if ($item -and (Test-Path -LiteralPath $item)) { return (Resolve-Path -LiteralPath $item).Path }
    }
    throw 'nim.exe not found; set LF_NIM or install Nim 2.x'
}

function Resolve-GccDir {
    $candidates = @()
    if ($GccDir) { $candidates += (Join-Path $GccDir 'gcc.exe') }
    if ($env:LF_GCC_DIR) { $candidates += (Join-Path $env:LF_GCC_DIR 'gcc.exe') }
    $cmds = Get-Command gcc.exe -All -ErrorAction SilentlyContinue
    if ($cmds) { $candidates += ($cmds | ForEach-Object { $_.Source }) }
    $probeC = Join-Path $tempDir 'gcc_probe.c'
    $probeObj = Join-Path $tempDir 'gcc_probe.o'
    Set-Content -LiteralPath $probeC -Value '#include <windows.h>' -Encoding ASCII
    foreach ($gcc in ($candidates | Select-Object -Unique)) {
        if (-not $gcc -or -not (Test-Path -LiteralPath $gcc)) { continue }
        $dir = Split-Path -Parent $gcc
        & $gcc -c $probeC -o $probeObj 2>$null
        if ($LASTEXITCODE -eq 0) { return $dir }
    }
    throw 'No mingw-w64 gcc found (FPC gcc 2.95 is not supported); set LF_GCC_DIR'
}

function Resolve-BinaryDir {
    $candidates = @()
    if ($BinaryDir) { $candidates += $BinaryDir }
    if ($env:LF_BINARY) { $candidates += $env:LF_BINARY }
    foreach ($entry in ($env:PATH -split ';')) {
        if ($entry -and (Test-Path -LiteralPath (Join-Path $entry 'LingoFuse64.dll'))) {
            $candidates += $entry
        }
    }
    foreach ($dir in $candidates) {
        if ($dir -and (Test-Path -LiteralPath (Join-Path $dir 'LingoFuse64.dll'))) {
            return (Resolve-Path -LiteralPath $dir).Path
        }
    }
    throw 'LingoFuse64.dll not found; add it to PATH or set LF_BINARY'
}

$nim = Resolve-Nim
$gccDir = Resolve-GccDir
$binaryDir = Resolve-BinaryDir
$env:PATH = "$gccDir;$binaryDir;$env:PATH"

$targets = @(
    @{ Name = 'z_agenthub_probe'; Src = (Join-Path $root 'src\z_agenthub_probe.nim') },
    @{ Name = 'client_self_test'; Src = (Join-Path $root 'tests\client_self_test.nim') }
)

$failed = @()
foreach ($target in $targets) {
    $out = Join-Path $buildDir ($target.Name + '.exe')
    $cache = Join-Path $cacheRoot $target.Name
    New-Item -ItemType Directory -Force -Path $cache | Out-Null
    & $nim c -d:release --cc:gcc "--path:$(Join-Path $root 'src')" "--nimcache:$cache" "--out:$out" $target.Src
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $out)) {
        $failed += $target.Name
    } else {
        $size = (Get-Item -LiteralPath $out).Length
        Write-Host ("[OK] {0}.exe {1:N0} bytes" -f $target.Name, $size)
    }
}

foreach ($dll in @('LingoFuse64.dll', 'z_ipc_64.dll', 'mimalloc64.dll')) {
    $src = Join-Path $binaryDir $dll
    if (Test-Path -LiteralPath $src) {
        Copy-Item -LiteralPath $src -Destination $buildDir -Force
    }
}

if ($failed.Count -gt 0) {
    Write-Error ("Build failed: " + ($failed -join ', '))
    exit 1
}
Write-Host 'Build complete.'
exit 0