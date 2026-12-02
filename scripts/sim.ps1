param(
    [string]$VivadoRoot,
    [string[]]$Bench,
    [ValidateSet('XSim','Icarus')][string]$Simulator = 'XSim'
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$work = Join-Path $root 'build/sim'
[void][IO.Directory]::CreateDirectory($work)
$rtl = @(Get-ChildItem -LiteralPath "$root/rtl" -Filter *.v | ForEach-Object FullName)
$models = @(Get-ChildItem -LiteralPath "$root/sim/models" -Filter *.v -ErrorAction SilentlyContinue | ForEach-Object FullName)
$tests = @(Get-ChildItem -LiteralPath "$root/sim" -Filter tb_*.v)
$framebuffer = Join-Path $root 'rtl/display/framebuffer.v'
if (Test-Path -LiteralPath $framebuffer) {
    $rtl += $framebuffer
    $tests += Get-Item -LiteralPath "$root/sim/integration/tb_hud_fb_bridge.v"
}
if ($Bench) {
    $tests = @($tests | Where-Object { $_.BaseName -in $Bench })
    if ($tests.Count -ne $Bench.Count) { throw 'Unknown or duplicate testbench name' }
}

function Invoke-SimCommand([string]$Command, [string[]]$Arguments) {
    & $Command @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Command exited with code $LASTEXITCODE" }
}
if ($Simulator -eq 'XSim' -and $VivadoRoot) {
    . (Join-Path $PSScriptRoot 'vivado-env.ps1') -VivadoRoot $VivadoRoot
}
Push-Location $work
try {
    if ($Simulator -eq 'XSim') {
        $xvlog = 'xvlog'
        $xelab = 'xelab'
        $xsim = 'xsim'
        if ($VivadoRoot) {
            $xvlog = "$VivadoRoot/bin/unwrapped/win64.o/xvlog.exe"
            $xelab = "$VivadoRoot/bin/unwrapped/win64.o/xelab.exe"
            $xsim = "$VivadoRoot/bin/unwrapped/win64.o/xsim.exe"
        }
        Set-Content -LiteralPath 'run.tcl' -Value @('run all', 'quit') -Encoding ascii
        Invoke-SimCommand $xvlog (@('-sv') + $rtl + $models + $tests.FullName)
    }
    foreach ($test in $tests) {
        $top = $test.BaseName
        $log = Join-Path $work "$top.log"
        if ($Simulator -eq 'XSim') {
            Invoke-SimCommand $xelab @($top, '-s', $top)
            Invoke-SimCommand $xsim @($top, '-tclbatch', 'run.tcl', '-log', $log)
        } else {
            Invoke-SimCommand 'iverilog' (@('-g2012','-s',$top,'-o',"$top.vvp") + $rtl + $models + @($test.FullName))
            Invoke-SimCommand 'vvp' @('-l',$log,"$top.vvp")
        }
        if (Select-String -LiteralPath $log -Pattern 'Fatal:|\$fatal|ERROR:' -Quiet) {
            throw "Simulation failed in $log"
        }
        if (!(Select-String -LiteralPath $log -SimpleMatch "PASS $top" -Quiet)) {
            throw "Missing pass marker in $log"
        }
    }
    Write-Output "PASS $($tests.Count) testbenches"
} finally { Pop-Location }
