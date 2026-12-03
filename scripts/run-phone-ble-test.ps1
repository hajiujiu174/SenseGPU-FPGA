param(
 [Parameter(Mandatory)][ValidatePattern('^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$')][string]$Address,
 [Parameter(Mandatory)][string]$TestFile,
 [string]$Adb='adb',
 [string]$Device,
 [int]$TimeoutSeconds=60
)
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$source=(Resolve-Path -LiteralPath $TestFile).Path
$name=[IO.Path]::GetFileName($source)
if($name -notmatch '^[A-Za-z0-9_.-]+\.xml$'){throw 'Use a simple XML filename containing letters, digits, underscores or hyphens.'}
$base=[IO.Path]::GetFileNameWithoutExtension($source)
$phone='/sdcard/Android/data/no.nordicsemi.android.mcp/files/Test'
$out=Join-Path $root 'build/phone-ble'
[void][IO.Directory]::CreateDirectory($out)
$result=Join-Path $out "${base}_result.txt"
$selector=@();if($Device){$selector=@('-s',$Device)}
function Invoke-Adb([string[]]$Arguments){
 & $Adb @selector @Arguments
 if($LASTEXITCODE){throw "ADB failed: $($Arguments[0])"}
}
Invoke-Adb @('shell','mkdir','-p',$phone)
# The app creates result files as 0660. Inherit ext_data_rw so ADB can read
# this test directory's output on Android versions with separate app UIDs.
Invoke-Adb @('shell','chmod','2777',$phone)
Invoke-Adb @('shell','rm','-f',"$phone/${base}_result.txt")
Invoke-Adb @('push',$source,"$phone/$name")
Invoke-Adb @('shell','am','start-foreground-service','-a','no.nordicsemi.android.action.START_TEST',
 '-e','EXTRA_ADDRESS',$Address,'-e','no.nordicsemi.android.test.extra.EXTRA_FILE_PATH',"$phone/$name")
$deadline=[DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
do {
 Start-Sleep -Seconds 2
 & $Adb @selector pull "$phone/${base}_result.txt" $result 2>$null | Out-Null
 if($LASTEXITCODE -eq 0 -and (Get-Item -LiteralPath $result).Length -gt 0){
  $report=Get-Content -LiteralPath $result -Raw
  Write-Output $report
  if($report -match '(?m)^.*\.\.\.FAIL:?\s*$|^\s*FAIL:'){throw 'nRF Connect test reported FAIL; inspect the result above.'}
  return
 }
}while([DateTime]::UtcNow -lt $deadline)
throw 'No test result returned before timeout. Check nRF Connect permissions and test notification.'
