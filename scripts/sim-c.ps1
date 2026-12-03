param([string]$VivadoRoot='E:/Xilinx/Vivado/2024.2',[string[]]$Bench,[switch]$All,[string]$WorkTag='c_sim')
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. "$PSScriptRoot/vivado-env.ps1" -VivadoRoot $VivadoRoot
$bin="$VivadoRoot/bin/unwrapped/win64.o"
$work="$root/build/$WorkTag"
[void][IO.Directory]::CreateDirectory($work)
[void][IO.Directory]::CreateDirectory("$work/results")
$tests=@('tb_ble_protocol','tb_ble_link','tb_uart_rx','tb_game_engine','tb_level_rom','tb_orientation_matrix','tb_command_router','tb_input_control','tb_pixel_fetch','tb_scene_renderer','tb_mode_controller','tb_collision_detect','tb_collision_pipeline','tb_seg_display','tb_display_status')
if($All){$tests=@(Get-ChildItem "$root/sim" -Recurse -Filter tb_*.v | Where-Object BaseName -ne 'tb_vga_step1' | ForEach-Object BaseName)}
if($Bench){$tests=$Bench}
$rtl=@(Get-ChildItem "$root/rtl" -Recurse -Filter *.v | ForEach-Object FullName)+@("$root/board/uart_tx.v")
$tb=@($tests | ForEach-Object {$name=$_;$found=@(Get-ChildItem "$root/sim" -Recurse -Filter "$name.v");if($found.Count -ne 1){throw "Unknown or duplicate bench $name"};$found[0].FullName})
$models=@(Get-ChildItem "$root/sim/models" -Filter *.v | ForEach-Object FullName)
function Run([string]$command,[string[]]$arguments){& $command @arguments;if($LASTEXITCODE){throw "$command failed $LASTEXITCODE"}}
Push-Location $work
try {
 Run "$bin/xvlog.exe" (@('-sv')+$rtl+$models+$tb+@("$VivadoRoot/data/verilog/src/glbl.v"))
 Set-Content run.tcl @('run all','quit')
 foreach($t in $tests){
  Run "$bin/xelab.exe" @($t,'glbl','-L','unisims_ver','-s',$t)
  Run "$bin/xsim.exe" @($t,'-tclbatch','run.tcl','-log',"$t.log")
  $log=Get-Content -LiteralPath "$t.log" -Raw
  if($log -match 'Fatal:|\[FAIL\]|FAILED with|ERROR:'){throw "Simulation failure $t"}
  if($log -notmatch "PASS $t|ALL $t TESTS PASSED"){throw "Missing PASS $t"}
 }
 Write-Output "PASS C: $($tests.Count) suites"
}finally{Pop-Location}
