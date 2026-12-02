param(
    [ValidateSet('Build','Inspect','Load','Verify','EraseAndLoad')][string]$Action='Build',
    [string]$VivadoRoot='E:/Xilinx/Vivado/2024.2',
    [string]$VivadoExecutable=$env:SENSEGPU_VIVADO_EXE
)
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. "$PSScriptRoot/vivado-env.ps1" -VivadoRoot $VivadoRoot
$scriptName=switch($Action){'Build'{'build-step1'} 'Inspect'{'inspect-board-step1'} 'Load'{'load-step1'} 'Verify'{'verify-step1-board'} 'EraseAndLoad'{'backup-erase-step1'}}
$out="$root/build/step1"
[void][IO.Directory]::CreateDirectory($out)
# Optional launcher override for installations requiring a local runtime workaround.
$exe="$VivadoRoot/bin/unwrapped/win64.o/vivado.exe"
if($VivadoExecutable){$exe=(Resolve-Path -LiteralPath $VivadoExecutable).Path}
$env:PATH="$(Split-Path $exe -Parent);$env:PATH"
$env:RDI_PROG='vivado'
$env:RDI_BASEROOT=Split-Path $VivadoRoot -Parent
Push-Location $out
try {
    & $exe -mode batch -source "$PSScriptRoot/$scriptName.tcl" -log "$out/$scriptName.log" -notrace
    if($LASTEXITCODE){throw "Vivado failed: $LASTEXITCODE"}
} finally {Pop-Location}
