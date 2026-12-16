param([string]$IndexedRoot='/mnt/data/Heart-HotPath',[string]$BridgeRoot='/mnt/data/recovered/Kokoroku-Heart-Bridge',[string]$Destination="$PSScriptRoot/output",[int]$Threads=4)
$ErrorActionPreference='Stop'
. "$BridgeRoot/tools/Invoke-KokoroGeneratorOnly.ps1" -Mode Library -CompiledAssembly "$BridgeRoot/Kokoro.OfflineRender.dll" -Threads $Threads -Seed 17
. "$IndexedRoot/faculty/Open-FastHeartFrontend.ps1" -heartRoot $IndexedRoot
Import-Module "$IndexedRoot/verification/Kokoro.CaptureKernels-690c81b.psm1" -Force
. "$IndexedRoot/faculty/Open-FastHeartPacked.ps1"
. "$IndexedRoot/faculty/Convert-HeartHexagonInput.ps1"
. "$PSScriptRoot/../faculty/HeartSpeech.ps1"
$null=[IO.Directory]::CreateDirectory($Destination)
function HashArray([array]$a){$b=[byte[]]::new([Buffer]::ByteLength($a));[Buffer]::BlockCopy($a,0,$b,0,$b.Length);[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($b))}
$controls=@(foreach($hz in 90,150,220,320,0){$a=[float[]]::new(8000);for($i=0;$i -lt $a.Length;$i++){if($hz){$a[$i]=0.2*[math]::Sin(2*[math]::PI*$hz*$i/16000)+0.08*[math]::Sin(4*[math]::PI*$hz*$i/16000)}};$tr=Measure-HeartPitch ([HeartWave]@{Rate=16000;Samples=$a});$valid=@($tr.Hz|Where-Object {$_ -gt 0});$median=if($valid.Count){[HeartPitchMath]::Median([double[]]$valid)}else{0};if(($hz -eq 0 -and $valid.Count) -or ($hz -gt 0 -and ([math]::Abs($median-$hz) -gt 1 -or $valid.Count -lt 36))){throw "Pitch calibration failed: $hz $median"};[pscustomobject]@{ExpectedHz=$hz;MedianHz=$median;VoicedTicks=$valid.Count;Ticks=$tr.Hz.Length}})
$controls|Export-Csv "$Destination/pitch-controls.csv"; $controls|Format-Table
$sentence='We need more time.';$base=Get-FastHeartScoreInput $sentence;$ref=Get-FastHeartGeneratorInput $sentence
if($base.Phones -cne 'wi nˈid mˈOɹ tˈIm .'){throw "Unexpected phonemes $($base.Phones)"}
if((HashArray (Convert-HeartScoreToField $base)) -cne (HashArray $ref.Field)){throw 'Baseline score to field parity failed'}
$baselineHash=HashArray $base.F0;$baselineN=HashArray $base.N;$baselineD=HashArray $base.Durations;$baselineStyle=HashArray $base.Style
$direct=New-HeartPhoneticScore 'wi nˈid mˈOɹ tˈIm .'
if((HashArray $direct.Durations) -cne $baselineD -or (HashArray $direct.F0) -cne $baselineHash -or (HashArray $direct.N) -cne $baselineN -or (HashArray $direct.Style) -cne $baselineStyle -or $direct.Text){throw 'Direct phonetic score mismatch'}
$packRows=[Collections.Generic.List[object]]::new()
$scales=[double[]]::new(512);for($c=0;$c -lt 512;$c++){$scales[$c]=0.008+0.00001*$c}
$results=[Collections.Generic.List[object]]::new();$spanRows=[Collections.Generic.List[object]]::new();$tickRows=[Collections.Generic.List[object]]::new()
function Render($score,[string]$name,$mapping){
 $field=Convert-HeartScoreToField $score
 $ticks=$score.F0.Length;$noiseAt=32768L*[long][math]::Ceiling($ticks/32.0)+128L*[long][math]::Ceiling(4*$ticks/128.0)
 $layout=[pscustomobject]@{Frames=60L*$ticks+1;Samples=300L*$ticks;InputBytes=$noiseAt+128;SourceNoise=[pscustomobject]@{Seeded=$true;InputOffset=$noiseAt}}
 $full=[HeartGeneratorInput]@{Text=$score.Text;Phones=$score.Phones;Durations=$score.Durations;F0=$score.F0;N=$score.N;Style=$score.Style;Field=$field}
 $refPack=Convert-HeartHexagonInput -Prepared $full -DecoderScales $scales -Layout $layout
 $fastPack=Convert-FastHeartPackedInput -Prepared $score -DecoderScales $scales -Layout $layout
 if(!( [Linq.Enumerable]::SequenceEqual[byte]($refPack.Activation,$fastPack.Activation)) -or $fastPack.CoefficientAdmission){throw 'Native input packing parity failed'}
 $packRows.Add([pscustomobject]@{Case=$name;Ticks=$ticks;Bytes=$fastPack.Activation.Length;Hash=HashArray $fastPack.Activation;CoefficientAdmission=$fastPack.CoefficientAdmission})
 $draw=New-OfflineDraws ($score.F0.Length*300);$watch=[Diagnostics.Stopwatch]::StartNew();$pcm=Invoke-OfflineGenerator $field $score.Style $score.F0 $draw.Uniform $draw.Harmonic $draw.Extra;$ms=$watch.Elapsed.TotalMilliseconds
 if($pcm.Length -ne 300*$score.F0.Length){throw 'PCM extent mismatch'};foreach($v in $pcm){if(![float]::IsFinite($v)){throw 'Nonfinite PCM'}}
 $file="$Destination/$name.wav";Write-OfflineWave $file $pcm;$outPitch=Measure-HeartPitch ([HeartWave]@{Rate=24000;Samples=$pcm})
 for($i=0;$i -lt $score.F0.Length;$i++){$tickRows.Add([pscustomobject]@{Case=$name;Tick=$i;TargetF0=$score.F0[$i];TargetN=$score.N[$i];SourceHz=if($mapping){$mapping.ObservedHz[$i]}else{0};SourceSeconds=if($mapping){$mapping.SourceSeconds[$i]}else{-1};OutputHz=$outPitch.Hz[$i];OutputConfidence=$outPitch.Confidence[$i]})}
 $row=[pscustomobject]@{Case=$name;Seconds=$pcm.Length/24000;Ticks=$score.F0.Length;MappedTicks=if($mapping){$mapping.MappedTicks}else{0};TransferredTicks=if($mapping){$mapping.TransferredTicks}else{0};ClampedTicks=if($mapping){$mapping.ClampedTicks}else{0};SourceMedianHz=if($mapping){$mapping.SourcePitchMedian}else{0};TargetMedianHz=if($mapping){$mapping.TargetPitchMedian}else{0};GeneratorMs=$ms;FieldHash=HashArray $field;WaveHash=(Get-FileHash $file).Hash;File=$file};$results.Add($row);$row|Format-List
}
Render $base 'baseline' $null
foreach($name in 'plain','emphasis'){
 $wave=[HeartWave]::Read("$PSScriptRoot/fixtures/$name.wav");$timer=[Diagnostics.Stopwatch]::StartNew();$pitch=Measure-HeartPitch $wave;Write-Host "Source $name analysis ms $($timer.Elapsed.TotalMilliseconds)"
 $events=Import-Csv "$PSScriptRoot/fixtures/$name-events.csv";$word=@($events|Where-Object Type -eq 1);$end=@($events|Where-Object {$_.Type -eq 7 -and $_.Phone -eq ''})[0];if($word.Count -ne 4){throw 'Fixture word count changed'}
 $boundary=@(1,4,9,14,18);$spans=@(for($i=0;$i -lt 4;$i++){[HeartSpeechSpan]@{FirstToken=$boundary[$i];EndToken=$boundary[$i+1];StartSeconds=[double]$word[$i].Sample/$wave.Rate;EndSeconds=if($i -lt 3){[double]$word[$i+1].Sample/$wave.Rate}else{[double]$end.Sample/$wave.Rate}}})
 $identity=Convert-HeartObservedScore -Base $base -Pitch $pitch -Spans $spans
 if((HashArray $identity.Score.F0) -cne $baselineHash -or (HashArray $identity.Score.N) -cne $baselineN -or (HashArray $identity.Score.Durations) -cne $baselineD -or (HashArray $identity.Score.Style) -cne $baselineStyle){throw 'No-op changed score'}
 $baselinePitch=Measure-HeartPitch ([HeartWave]::Read("$Destination/baseline.wav"))
 for($i=0;$i -lt $base.F0.Length;$i++){$tickRows.Add([pscustomobject]@{Case="$name-reference";Tick=$i;TargetF0=$base.F0[$i];TargetN=$base.N[$i];SourceHz=$identity.ObservedHz[$i];SourceSeconds=$identity.SourceSeconds[$i];OutputHz=$baselinePitch.Hz[$i];OutputConfidence=$baselinePitch.Confidence[$i]})}
 foreach($variant in 'timing','pitch','combined'){
  $transfer=Convert-HeartObservedScore -Base $base -Pitch $pitch -Spans $spans -Timing:($variant -ne 'pitch') -TransferPitch:($variant -ne 'timing');$s=$transfer.Score
  if((HashArray $s.Style) -cne $baselineStyle){throw 'Style changed'}
  if($variant -eq 'pitch' -and ((HashArray $s.N) -cne $baselineN -or (HashArray $s.Durations) -cne $baselineD)){throw 'Pitch-only changed timing or N'}
  if($variant -ne 'timing' -and $transfer.TransferredTicks -lt 10){throw 'Insufficient observed voiced pitch'}
  for($i=0;$i -lt 4;$i++){$span=$spans[$i];$units=0;$refUnits=0;for($j=$span.FirstToken;$j -lt $span.EndToken;$j++){$units+=$s.Durations[$j];$refUnits+=$base.Durations[$j]};$spanRows.Add([pscustomobject]@{Case="$name-$variant";Word=@('We','need','more','time')[$i];SourceMs=1000*($span.EndSeconds-$span.StartSeconds);BaselineMs=25*$refUnits;OutputScoreMs=25*$units})}
  Render $s "$name-$variant" $transfer
 }
 $bad=[HeartSpeechSpan]@{FirstToken=1;EndToken=4;StartSeconds=0;EndSeconds=100};$rejected=$false;try{$null=Convert-HeartObservedScore -Base $base -Pitch $pitch -Spans @($bad) -Timing}catch{$rejected=$true};if(!$rejected){throw 'Bad alignment admitted'}
}
if((HashArray $base.F0) -cne $baselineHash -or (HashArray $base.N) -cne $baselineN -or (HashArray $base.Durations) -cne $baselineD){throw 'Reference mutated'}
$packRows|Export-Csv "$Destination/packing.csv";$results|Export-Csv "$Destination/render.csv";$spanRows|Export-Csv "$Destination/spans.csv";$tickRows|Export-Csv "$Destination/ticks.csv";Write-Host 'PASS: pitch controls, no-op, baseline parity, transfer isolation, finite PCM, direct phones, synthetic native packing, alignment rejection'
