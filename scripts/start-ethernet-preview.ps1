param([switch]$LoadBoard,[string]$AdapterName='以太网',[string]$PythonExecutable=$env:SENSEGPU_PYTHON)
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
# Replace only this directory's viewer; leave Python tools in other projects alone.
$scriptTag=$root.Replace('\','/')+'/tools/ethernet_preview.py'
Get-CimInstance Win32_Process -Filter "Name='python.exe'" | Where-Object {
 $_.CommandLine -and $_.CommandLine.Replace('\','/').Contains($scriptTag) -and $_.CommandLine -notmatch '--frames|--self-test'
} | ForEach-Object {Stop-Process -Id $_.ProcessId}
if($LoadBoard){
 & "$PSScriptRoot/run-system.ps1" -Action Load
 if($LASTEXITCODE){throw 'JTAG download failed'}
}
$adapter=Get-NetAdapter -Name $AdapterName -ErrorAction Stop
$deadline=(Get-Date).AddSeconds(60)
do{
 $adapter=Get-NetAdapter -Name $AdapterName -ErrorAction Stop
 $ip=$null
 if($adapter.Status -eq 'Up'){
  $ip=Get-NetIPAddress -InterfaceIndex $adapter.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue |
    Where-Object {$_.IPAddress -like '169.254.*' -and $_.AddressState -eq 'Preferred'} | Select-Object -First 1
 }
 if($ip){break}
 Write-Host '等待有线网卡取得直连地址…'
 Start-Sleep -Seconds 2
}while((Get-Date)-lt $deadline)
if(!$ip){throw '网线直连尚未取得 169.254.x.x 地址。请确认开发板已加载网口版程序、网线连接两端。'}
if(!$PythonExecutable){$PythonExecutable=(Get-Command python -ErrorAction Stop).Source}
Start-Process -FilePath $PythonExecutable -ArgumentList @(('"{0}"' -f "$root/tools/ethernet_preview.py"),'--local-ip',$ip.IPAddress,'--interface',$adapter.ifIndex) -WorkingDirectory $root -WindowStyle Hidden
