param([string]$Repo='/mnt/data/host-nov22/repo',[string]$Package='/mnt/data/phonics-direct',[string]$Audit='/mnt/data/phonics-audit',[string]$Destination=$PSScriptRoot,[int[]]$Ids=@(1),[int]$WorkerCount=4)
$ErrorActionPreference='Stop'
$clock=[Diagnostics.Stopwatch]::StartNew()
$kernel=(Get-ChildItem "$Repo/build/experiment-first-slice" -Recurse -Filter Kokoro.OfflineRender.dll | Select-Object -First 1).FullName
. "$Repo/tools/Invoke-KokoroPrecomputedDecoder.ps1" -Mode Library -CompiledAssembly $kernel -Threads $WorkerCount
"Renderer loaded $($clock.Elapsed.TotalSeconds)s"
. "$Package/Sum.ps1"
. "$Package/Operations.ps1"
. "$Package/HeartScore.ps1"
. "$Audit/Open-QuantizedOperations.ps1"
$banks=[ordered]@{FP32=(Open-Operations "$Package/Operations.bin");Q16=(Open-QuantizedOperations "$Audit/Operations-q16.bin" 16);Q8=(Open-QuantizedOperations "$Audit/Operations-q8.bin" 8)}
$scorebank=Open-HeartScore "$Package/HeartScore.bin"
foreach($caseId in $Ids){
 $stem="$Package/direct/$caseId"; $meta=Get-Content "$stem.json" -Raw|ConvertFrom-Json
 $score=Invoke-HeartScore $scorebank $meta.Phones
 $m=$score.F.Length
 $style=[float[]]$meta.Style;$pitch=[float[]]$meta.F0
 if(![Linq.Enumerable]::SequenceEqual[float]([float[]]$score.F,$pitch)){throw 'Pitch mismatch'}
 $u=Read-OfflineArray "$stem.uniform" ([float]) 9
 $harmonicDraw=Read-OfflineArray "$stem.harmonic" ([float]) (9*300*$m)
 $extra=Read-OfflineArray "$stem.extra" ([float]) (300*$m)
 $refbytes=[IO.File]::ReadAllBytes("$stem-10.wav")
 $ref=[float[]]::new(($refbytes.Length-44)/4);[Buffer]::BlockCopy($refbytes,44,$ref,0,$refbytes.Length-44)
 $baseline=$null;$fieldBaseline=$null
 foreach($variant in $banks.Keys){
  $clock.Restart();$field=New-Field $banks[$variant] $meta.Phones $score 10;$fieldMs=$clock.Elapsed.TotalMilliseconds
  if($variant -eq 'FP32'){
   $fieldBaseline=$field
   $saved=Read-OfflineArray "$stem-10.bin" ([float]) (512*$m)
   if(![Linq.Enumerable]::SequenceEqual[float]($field,$saved)){throw 'Baseline field mismatch'}
  }
  $clock.Restart();$pcm=Invoke-OfflineGenerator $field $style $pitch $u $harmonicDraw $extra;$renderMs=$clock.Elapsed.TotalMilliseconds
  if($variant -eq 'FP32'){$baseline=$pcm}
  $match=$compare.Invoke($pcm,$baseline);$arch=$compare.Invoke($pcm,$ref);$fieldMatch=$compare.Invoke($field,$fieldBaseline)
  $file="$Destination/$caseId-$variant.wav";Write-OfflineWave $file $pcm
  [pscustomobject]@{Id=$caseId;Variant=$variant;Frames=$m;Seconds=$pcm.Length/24000;FieldMs=$fieldMs;RenderMs=$renderMs;PCMvsBaselineSNR=$match[0];PCMvsBaselineMax=$match[1];PCMvsArchivedSNR=$arch[0];PCMvsArchivedMax=$arch[1];FieldSNR=$fieldMatch[0];FieldMax=$fieldMatch[1];Hash=(Get-FileHash $file).Hash}|Export-Csv "$Destination/render.csv" -Append
  "Case $caseId $variant render $renderMs ms SNR vs same draws $($match[0]) archive $($arch[0])"
 }
}
