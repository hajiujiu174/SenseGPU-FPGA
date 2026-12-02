param([string]$VivadoRoot)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$work = Join-Path $root 'build/hud'
[void][IO.Directory]::CreateDirectory($work)
$vivado = 'vivado'
if ($VivadoRoot) {
    . (Join-Path $PSScriptRoot 'vivado-env.ps1') -VivadoRoot $VivadoRoot
    $vivado = "$VivadoRoot/bin/unwrapped/win64.o/vivado.exe"
}
Push-Location $work
try {
    & $vivado -mode batch -source (Join-Path $PSScriptRoot 'verify-hud.tcl')
    if ($LASTEXITCODE -ne 0) { throw "HUD verification exited with code $LASTEXITCODE" }
} finally { Pop-Location }
