param(
 [string]$JavaHome='C:/Program Files/Microsoft/jdk-17.0.14.7-hotspot',
 [string]$BuildTools,
 [string]$AndroidJar
)
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
if(!$BuildTools){$BuildTools="$root/build/android-sdk/build-tools_r35_windows/android-15"}
if(!$AndroidJar){$AndroidJar="$root/build/android-sdk/platform-35_r02/android-35/android.jar"}
$out="$root/build/phone-app"
New-Item -ItemType Directory -Force "$out/classes","$out/dex" | Out-Null
$env:JAVA_HOME=$JavaHome
$env:PATH="$JavaHome/bin;$env:PATH"
function Run([string]$exe,[string[]]$arguments){& $exe @arguments;if($LASTEXITCODE){throw "$exe failed: $LASTEXITCODE"}}
$sources=@(Get-ChildItem "$PSScriptRoot/src" -Recurse -Filter *.java | ForEach-Object FullName)
Run "$JavaHome/bin/javac.exe" (@('-encoding','UTF-8','-source','8','-target','8','-classpath',$AndroidJar,'-d',"$out/classes")+$sources)
Run "$BuildTools/aapt2.exe" @('link','-o',"$out/base.apk",'-I',$AndroidJar,'--manifest',"$PSScriptRoot/AndroidManifest.xml",'--min-sdk-version','26','--target-sdk-version','35')
$classes=@(Get-ChildItem "$out/classes" -Recurse -Filter *.class | ForEach-Object FullName)
Run "$BuildTools/d8.bat" (@('--lib',$AndroidJar,'--min-api','26','--output',"$out/dex")+$classes)
Copy-Item -LiteralPath "$out/base.apk" -Destination "$out/unsigned.apk" -Force
Push-Location "$out/dex"
try {Run "$JavaHome/bin/jar.exe" @('uf',"$out/unsigned.apk",'classes.dex')}finally{Pop-Location}
Run "$BuildTools/zipalign.exe" @('-f','-p','4',"$out/unsigned.apk","$out/aligned.apk")
if(!(Test-Path "$out/local-debug.jks")){
 Run "$JavaHome/bin/keytool.exe" @('-genkeypair','-keystore',"$out/local-debug.jks",'-alias','sensegpu','-storepass','android','-keypass','android','-dname','CN=SenseGPU Local Development','-keyalg','RSA','-keysize','2048','-validity','3650')
}
Run "$BuildTools/apksigner.bat" @('sign','--ks',"$out/local-debug.jks",'--ks-key-alias','sensegpu','--ks-pass','pass:android','--key-pass','pass:android','--out',"$out/SenseGPU-controller.apk","$out/aligned.apk")
Run "$BuildTools/apksigner.bat" @('verify','--verbose',"$out/SenseGPU-controller.apk")
Get-FileHash -LiteralPath "$out/SenseGPU-controller.apk" -Algorithm SHA256
Write-Output "PASS Android build: $out/SenseGPU-controller.apk"
