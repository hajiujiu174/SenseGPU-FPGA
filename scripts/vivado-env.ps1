param([string]$VivadoRoot)
$VivadoRoot = (Resolve-Path -LiteralPath $VivadoRoot).Path.Replace('\','/')
$env:XILINX_VIVADO = $VivadoRoot
$env:RDI_APPROOT = $VivadoRoot
$env:HDI_APPROOT = $VivadoRoot
$env:RDI_DATADIR = "$VivadoRoot/data"
$env:RDI_LIBDIR = "$VivadoRoot/lib/win64.o"
$env:RDI_BINDIR = "$VivadoRoot/bin"
$env:RDI_PLATFORM = 'win64'
$env:RDI_OPT_EXT = '.o'
$env:TCL_LIBRARY = "$VivadoRoot/tps/tcl/tcl8.6"
$env:RT_LIBPATH = "$VivadoRoot/scripts/rt/data"
$env:RT_TCL_PATH = "$VivadoRoot/scripts/rt/base_tcl/tcl"
$env:SYNTH_COMMON = $env:RT_LIBPATH
$env:PATH = "$VivadoRoot/bin;$VivadoRoot/lib/win64.o;$VivadoRoot/tps/win64/jre21.0.1_12/bin/server;$VivadoRoot/tps/win64/jre21.0.1_12/bin;$env:PATH"
