param([string]$Trial='pilot',[string[]]$Cases=@('1-direct','2-direct','3-direct','3-decoder'),[string]$Name='phone1')
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath("$PSScriptRoot/../../..")
$lab="$repo/build/progression"
foreach($part in @($Trial,$Name)+$Cases){
 if($part -notmatch '^[a-zA-Z0-9_-][a-zA-Z0-9_.-]*$'){throw 'Expected a simple name'}
}
Import-Module "$repo/tools/Kokoro.CaptureKernels.psm1"
$em="$repo/build/rt80-1795102334443/section-front-pack"
$fixture="$repo/build/lighthouse-60x-20261119T092441/fixture"
$dest=(New-Item -ItemType Directory "$lab/$Name").FullName
foreach($entry in @(
 @("$em/libkokoro_generator_tail_skel.so",'2124DCDE4B7BB6D442D0FAA0660DDF81A71879FF4A36AB308622ECC9D33203DA'),
 @("$fixture/weights.bin",'74FE3CDA2B681588517B85ACED79093A9354FDF12C8F8A80ADFBB530D3AF375A'),
 @("$fixture/tables.bin",'0CECC381D7F0FC692CA958C4AC890FD2B32F0DA699A34EF2BA8898B0785985A5'))){
 if((Get-FileHash $entry[0]).Hash -cne $entry[1]){throw 'Artifact mismatch'}
 Copy-Item -LiteralPath $entry[0] -Destination $dest
}
Copy-Item "$em/runner-layout.json" $dest
$scales=[double[]](Get-Content "$repo/build/front10-fixture-20261008/fixture.json" -Raw|ConvertFrom-Json).DecoderScales
$packed=Test-Path "$lab/$Trial/$($Cases[0]).native"
$native=[byte[]]::new(983040)
$blank=[uint16[]]::new(491520)
[array]::Fill[uint16]($blank,32768)
[Buffer]::BlockCopy($blank,0,$native,0,$native.Length)
$x=[float[]]::new(512*942);$hz=[float[]]::new(942);$i=0
foreach($case in $Cases){
 $src="$lab/$Trial/$case"
 $info=Get-Content "$src.json" -Raw|ConvertFrom-Json
 if($packed){
  $buf=[IO.File]::ReadAllBytes("$src.native");$m=$info.F0.Count
  if($m+$i -gt 942 -or $m%2 -or $buf.Length -ne [math]::Ceiling($m/32)*32768){throw 'Native extent'}
  for($t=0;$t -lt $m;$t+=2){
   $q=$t+$i
   $a=($t -shr 5)*32768+($t -band 31)*64
   $b=($q -shr 5)*32768+($q -band 31)*64
   for($c=0;$c -lt 16;$c++){[Buffer]::BlockCopy($buf,$a+$c*2048,$native,$b+$c*2048,128)}
  }
 }else{
 $buf=[IO.File]::ReadAllBytes("$src.bin")
 $m=$info.F0.Count
 if($m+$i -gt 942 -or $buf.Length -ne 2048*$m){throw 'Capacity or input mismatch'}
 for($c=0;$c -lt 512;$c++){[Buffer]::BlockCopy($buf,4*$m*$c,$x,4*(942*$c+$i),4*$m)}
 }
 [array]::Copy([float[]]$info.F0,0,$hz,$i,$m)
 "$case $i $m" | Add-Content "$dest/spans.txt"
 $i+=$m
}

$quantize=Get-QuantizeCroutons16Kernel
$watch=[Diagnostics.Stopwatch]::StartNew()
if(!$packed){$quantize.Invoke($x,942,$scales,$native)}
$bytes=ConvertTo-KokoroGeneratorInput $native $hz 942 1552128 986880 1 5417
"PackMs=$($watch.Elapsed.TotalMilliseconds)" | Add-Content "$dest/spans.txt"
[IO.File]::WriteAllBytes("$dest/activations.bin",$bytes)
# adb.ps1 accesses optional response fields. Isolate it from the decoder library's StrictMode Latest.
& {
 Set-StrictMode -Version 1.0
 & "$repo/tools/Invoke-GeneratorTailProbe.ps1" -EmissionDirectory $dest -FixtureDirectory $dest -Runs 5 -CapturePcm -Adb C:/Dev/Pwsh/scripts/adb.ps1
} | Tee-Object -FilePath "$dest/phone.log"
$log=Get-Content "$dest/phone.log" -Raw
if($log -notmatch 'StartupRestored=True' -or $log -notmatch 'Passed=True'){throw 'Incomplete device receipt'}
$pcm=[IO.File]::ReadAllBytes((Get-Item "$dest/device-pcm*.bin").FullName)
if($pcm.Length -ne 565200){throw 'PCM extent'}
$w=[IO.BinaryWriter]::new([IO.File]::Open("$dest/$Name.wav",'CreateNew'))
try{
 $w.Write([Text.Encoding]::ASCII.GetBytes('RIFF'));$w.Write([int](36+$i*600))
 $w.Write([Text.Encoding]::ASCII.GetBytes('WAVEfmt '));$w.Write(16);$w.Write([short]1);$w.Write([short]1);$w.Write(24000);$w.Write(48000);$w.Write([short]2);$w.Write([short]16)
 $w.Write([Text.Encoding]::ASCII.GetBytes('data'));$w.Write([int]($i*600));$w.Write($pcm,0,$i*600)
}finally{$w.Dispose()}
