param([switch]$LoadBoard,[string]$Port='COM10',[string]$PythonExecutable=$env:SENSEGPU_PYTHON)
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
if($LoadBoard){
 & "$PSScriptRoot/run-system.ps1" -Action Load
 if($LASTEXITCODE){throw 'JTAG download failed'}
}
if(!$PythonExecutable){$PythonExecutable=(Get-Command python -ErrorAction Stop).Source}
$arguments=@(('"{0}"' -f "$root/tools/usb_preview.py"))
Add-Type -AssemblyName System.IO.Ports
if([IO.Ports.SerialPort]::GetPortNames() -contains $Port){$arguments+=@('--port',$Port)}
Start-Process -FilePath $PythonExecutable -ArgumentList $arguments -WorkingDirectory $root -WindowStyle Hidden
