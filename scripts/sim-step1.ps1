param([string]$VivadoRoot='E:/Xilinx/Vivado/2024.2')
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. "$PSScriptRoot/vivado-env.ps1" -VivadoRoot $VivadoRoot
$bin="$VivadoRoot/bin/unwrapped/win64.o"
$work="$root/build/step1/sim"
[void][IO.Directory]::CreateDirectory($work)
function Run([string]$command,[string[]]$arguments) {
    & $command @arguments
    if($LASTEXITCODE){throw "$command failed: $LASTEXITCODE"}
}
Push-Location $work
try {
    Run "$bin/xvlog.exe" @('-sv',"$root/rtl/top/clock_reset.v","$root/rtl/top/vga_step1_top.v",
        "$root/rtl/display/vga_timing.v","$root/sim/system/tb_vga_step1.v","$VivadoRoot/data/verilog/src/glbl.v")
    Run "$bin/xelab.exe" @('tb_vga_step1','glbl','-L','unisims_ver','-s','step1')
    Set-Content run.tcl @('run all','quit')
    Run "$bin/xsim.exe" @('step1','-tclbatch','run.tcl','-log','tb_vga_step1.log')
    if(!(Select-String -LiteralPath tb_vga_step1.log -Pattern 'PASS tb_vga_step1' -SimpleMatch -Quiet)) {throw 'Missing pass marker'}
} finally {Pop-Location}
