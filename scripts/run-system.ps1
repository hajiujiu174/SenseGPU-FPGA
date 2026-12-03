param(
 [ValidateSet('Build','Load','Verify','ProbeBuild','ProbeLoad')][string]$Action='Build',
 [string]$VivadoRoot='E:/Xilinx/Vivado/2024.2',
 [string]$VivadoExecutable=$env:SENSEGPU_VIVADO_EXE
)
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. "$PSScriptRoot/vivado-env.ps1" -VivadoRoot $VivadoRoot
$scriptName=switch($Action){'Build'{'build-system'} 'Load'{'load-system'} 'Verify'{'verify-step1-board'} 'ProbeBuild'{'build-ble-probe'} 'ProbeLoad'{'load-ble-probe'}}
$out="$root/build/system"
[void][IO.Directory]::CreateDirectory($out)
$exe="$VivadoRoot/bin/unwrapped/win64.o/vivado.exe"
if($VivadoExecutable){$exe=(Resolve-Path -LiteralPath $VivadoExecutable).Path}
$env:PATH="$(Split-Path $exe -Parent);$env:PATH"
$env:RDI_PROG='vivado'
$env:RDI_BASEROOT=Split-Path $VivadoRoot -Parent
Push-Location $out
try{
 & $exe -mode batch -source "$PSScriptRoot/$scriptName.tcl" -log "$out/$scriptName.log" -notrace
 if($LASTEXITCODE){throw "Vivado failed: $LASTEXITCODE"}
}finally{Pop-Location}
