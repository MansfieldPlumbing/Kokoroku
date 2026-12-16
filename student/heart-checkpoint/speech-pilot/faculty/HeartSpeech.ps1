#requires -Version 7.7
# Dot-source after Open-FastHeartFrontend and Open-FastHeartPacked.
# Observed speech is admitted as a typed score, not as a new generator.
class HeartWave {
 [int]$Rate
 [float[]]$Samples
 static [HeartWave] Read([string]$Path) {
  $r=[IO.BinaryReader]::new([IO.File]::OpenRead($Path));try{
   if([Text.Encoding]::ASCII.GetString($r.ReadBytes(4)) -cne 'RIFF'){throw 'Expected RIFF'}
   $null=$r.ReadUInt32();if([Text.Encoding]::ASCII.GetString($r.ReadBytes(4)) -cne 'WAVE'){throw 'Expected WAVE'}
   [int]$fmt=0;[int]$channels=0;[int]$sampleRate=0;[int]$bits=0;[byte[]]$data=$null
   while($r.BaseStream.Position+8 -le $r.BaseStream.Length){
    $kind=[Text.Encoding]::ASCII.GetString($r.ReadBytes(4));[long]$size=$r.ReadUInt32();[long]$end=$r.BaseStream.Position+$size
    if($end -gt $r.BaseStream.Length -or $size -gt [int]::MaxValue){throw 'Invalid WAV chunk'}
    if($kind -ceq 'fmt '){if($size -lt 16){throw 'Short WAV format'};$fmt=$r.ReadUInt16();$channels=$r.ReadUInt16();$sampleRate=$r.ReadInt32();$null=$r.ReadInt32();$null=$r.ReadUInt16();$bits=$r.ReadUInt16()}
    elseif($kind -ceq 'data'){$data=$r.ReadBytes([int]$size)}
    $r.BaseStream.Position=$end+($size%2)
   }
   if($channels -ne 1 -or $sampleRate -lt 8000 -or $sampleRate -gt 96000 -or $null -eq $data){throw 'Expected mono PCM or float WAV'}
   if($fmt -eq 1 -and $bits -eq 16 -and $data.Length%2 -eq 0){$pcm=[float[]]::new($data.Length/2);for($i=0;$i -lt $pcm.Length;$i++){$pcm[$i]=[BitConverter]::ToInt16($data,2*$i)/32768.0}}
   elseif($fmt -eq 3 -and $bits -eq 32 -and $data.Length%4 -eq 0){$pcm=[float[]]::new($data.Length/4);[Buffer]::BlockCopy($data,0,$pcm,0,$data.Length)}
   else{throw 'Unsupported WAV encoding'}
   foreach($v in $pcm){if(![float]::IsFinite($v)){throw 'Nonfinite audio'}}
   return [HeartWave]@{Rate=$sampleRate;Samples=$pcm}
  }finally{$r.Dispose()}
 }
}
class HeartPitchTrack {
 [double]$Hop=0.0125
 [float[]]$Hz
 [float[]]$Confidence
 [float[]]$Rms
}
class HeartSpeechSpan {
 [int]$FirstToken
 [int]$EndToken # exclusive, indices in ^phones$
 [double]$StartSeconds
 [double]$EndSeconds
}
class HeartTransferResult {
 [HeartScoreInput]$Score
 [double]$SourcePitchMedian
 [double]$TargetPitchMedian
 [int]$TransferredTicks
 [int]$MappedTicks
 [int]$ClampedTicks
 [double[]]$SourceSeconds
 [float[]]$ObservedHz
}
# Typed numerical operations deliberately separated from IO; portable PSC candidates.
class HeartPitchMath {
 static [double] Median([double[]]$a){if($a.Length -eq 0){throw 'Empty pitch population'};[double[]]$b=$a.Clone();[Array]::Sort($b);$i=[int][math]::Floor($b.Length/2.0);if($b.Length%2){return $b[$i]};return ($b[$i-1]+$b[$i])/2.0}
 static [float] Interpolate([float[]]$a,[int]$start,[int]$length,[double]$x){$x=[math]::Max(0.0,[math]::Min($length-1.0,$x));$i=[int][math]::Floor($x);$j=[math]::Min($length-1,$i+1);$w=$x-$i;return [float]((1.0-$w)*$a[$start+$i]+$w*$a[$start+$j])}
}
# Compile just the autocorrelation inner loop using the same PS expression helpers
# as the indexed frontend; source remains PowerShell. No external analysis model.
function New-HeartPitchCorrelation {
 $x=EVar ([double[]]) x;$lag=EVar int lag;$i=EVar int i;$a=EVar double a;$b=EVar double b;$aa=EVar double aa;$bb=EVar double bb;$ab=EVar double ab;$zero=EConst 0.0
 $loop=ELoop $i (EOp Subtract ([System.Linq.Expressions.Expression]::ArrayLength($x)) $lag) @((ESet $a (EIdx $x $i)),(ESet $b (EIdx $x (EOp Add $i $lag))),[System.Linq.Expressions.Expression]::AddAssign($aa,(EOp Multiply $a $a)),[System.Linq.Expressions.Expression]::AddAssign($bb,(EOp Multiply $b $b)),[System.Linq.Expressions.Expression]::AddAssign($ab,(EOp Multiply $a $b)))
 $body=[System.Linq.Expressions.Expression]::Block([System.Linq.Expressions.ParameterExpression[]]@($i,$a,$b,$aa,$bb,$ab),[System.Linq.Expressions.Expression[]]@((ESet $aa $zero),(ESet $bb $zero),(ESet $ab $zero),$loop,[System.Linq.Expressions.Expression]::Condition((EOp GreaterThan (EOp Multiply $aa $bb) (EConst 1e-18)),(EOp Divide $ab (EMath Sqrt @([double]) @((EOp Multiply $aa $bb)))),$zero)))
 [System.Linq.Expressions.Expression]::Lambda([Func[double[],int,double]],$body,[System.Linq.Expressions.ParameterExpression[]]@($x,$lag)).Compile()
}
$heartPitchCorrelation=New-HeartPitchCorrelation
function Measure-HeartPitch([HeartWave]$Wave,[double]$MinHz=65,[double]$MaxHz=400){
 if($MinHz -lt 40 -or $MaxHz -le $MinHz -or $MaxHz -gt 600){throw 'Invalid pitch bounds'}
 $step=[math]::Max(1,[int][math]::Floor($Wave.Rate/8000.0));$rate=$Wave.Rate/[double]$step
 $half=[int][math]::Round(0.025*$rate);$window=2*$half+1;$minLag=[int][math]::Floor($rate/$MaxHz);$maxLag=[int][math]::Ceiling($rate/$MinHz)
 $count=[int][math]::Ceiling($Wave.Samples.Length/$Wave.Rate*80);$track=[HeartPitchTrack]@{Hz=[float[]]::new($count);Confidence=[float[]]::new($count);Rms=[float[]]::new($count)}
 $x=[double[]]::new($window);$corr=[double[]]::new($maxLag+2)
 for($t=0;$t -lt $count;$t++){
  $center=[int][math]::Round(($t+0.5)*0.0125*$Wave.Rate);$sum=0.0
  for($i=0;$i -lt $window;$i++){$at=$center+($i-$half)*$step;$v=0.0;for($j=0;$j -lt $step;$j++){if($at+$j -ge 0 -and $at+$j -lt $Wave.Samples.Length){$v+=$Wave.Samples[$at+$j]}};$x[$i]=$v/$step;$sum+=$x[$i]}
  $mean=$sum/$window;$power=0.0;for($i=0;$i -lt $window;$i++){$x[$i]-=$mean;$power+=$x[$i]*$x[$i]};$rms=[math]::Sqrt($power/$window);$track.Rms[$t]=$rms
  if($rms -lt 0.003){continue}
  $peak=0.0;for($lag=$minLag-1;$lag -le $maxLag+1;$lag++){$corr[$lag]=$heartPitchCorrelation.Invoke($x,$lag);if($lag -ge $minLag -and $lag -le $maxLag -and $corr[$lag] -gt $peak){$peak=$corr[$lag]}}
  if($peak -lt 0.65){continue};$chosen=0
  for($lag=$minLag;$lag -le $maxLag;$lag++){if($corr[$lag] -ge 0.9*$peak -and $corr[$lag] -ge $corr[$lag-1] -and $corr[$lag] -ge $corr[$lag+1]){$chosen=$lag;break}}
  if(!$chosen){continue};$a=$corr[$chosen-1];$b=$corr[$chosen];$c=$corr[$chosen+1];$den=$a-2*$b+$c;$offset=if([math]::Abs($den) -gt 1e-12){[math]::Max(-0.5,[math]::Min(0.5,0.5*($a-$c)/$den))}else{0.0}
  $hz=$rate/($chosen+$offset);if($hz -ge $MinHz -and $hz -le $MaxHz){$track.Hz[$t]=$hz;$track.Confidence[$t]=$b}
 }
 return $track
}
function Convert-HeartObservedScore {
 param([Parameter(Mandatory)][HeartScoreInput]$Base,[Parameter(Mandatory)][HeartPitchTrack]$Pitch,[Parameter(Mandatory)][HeartSpeechSpan[]]$Spans,[switch]$Timing,[switch]$TransferPitch,[ValidateRange(0.0,1.0)][double]$Strength=1.0)
 $d=[int[]]$Base.Durations.Clone();$tokens=$d.Length;$sourceLength=$Pitch.Hz.Length*$Pitch.Hop
 if($tokens -ne $Base.Phones.Length+2 -or $Base.N.Length -ne $Base.F0.Length -or $Base.Style.Length -ne 128 -or $Pitch.Hop -ne 0.0125 -or $Pitch.Hz.Length -ne $Pitch.Confidence.Length){throw 'Invalid score or pitch shape'}
 $oldStart=[int[]]::new($tokens+1);for($i=0;$i -lt $tokens;$i++){if($d[$i] -lt 1){throw 'Invalid reference duration'};$oldStart[$i+1]=$oldStart[$i]+2*$d[$i]};if($oldStart[$tokens] -ne $Base.F0.Length){throw 'Invalid reference clock'}
 $prevToken=0;$prevTime=0.0;$sourceVoiced=[Collections.Generic.List[double]]::new();$targetVoiced=[Collections.Generic.List[double]]::new()
 foreach($span in $Spans){
  if($span.FirstToken -le 0 -or $span.EndToken -gt $tokens-1 -or $span.FirstToken -lt $prevToken -or $span.EndToken -le $span.FirstToken -or ![double]::IsFinite($span.StartSeconds) -or ![double]::IsFinite($span.EndSeconds) -or $span.StartSeconds -lt $prevTime -or $span.EndSeconds -le $span.StartSeconds -or $span.EndSeconds -gt $sourceLength){throw 'Invalid or overlapping alignment span'}
  $prevToken=$span.EndToken;$prevTime=$span.EndSeconds
  $oldUnits=($oldStart[$span.EndToken]-$oldStart[$span.FirstToken])/2;$n=$span.EndToken-$span.FirstToken
  if($Timing){
   $units=[math]::Max($n,[int][math]::Round(($span.EndSeconds-$span.StartSeconds)*40.0));$remaining=$units-$n;$weights=$oldUnits-$n;$assigned=0;$cumulative=0.0
   for($i=$span.FirstToken;$i -lt $span.EndToken;$i++){$weight=if($weights -gt 0){($Base.Durations[$i]-1)/$weights}else{1.0/$n};$cumulative+=$remaining*$weight;$take=if($i -eq $span.EndToken-1){$remaining-$assigned}else{[int][math]::Round($cumulative)-$assigned};$d[$i]=1+$take;$assigned+=$take}
  }
  for($t=$oldStart[$span.FirstToken];$t -lt $oldStart[$span.EndToken];$t++){if($Base.F0[$t] -gt 75){$targetVoiced.Add($Base.F0[$t])}}
  for($t=0;$t -lt $Pitch.Hz.Length;$t++){$sec=($t+0.5)*$Pitch.Hop;if($sec -ge $span.StartSeconds -and $sec -lt $span.EndSeconds -and $Pitch.Hz[$t] -gt 0 -and $Pitch.Confidence[$t] -ge 0.65){$sourceVoiced.Add($Pitch.Hz[$t])}}
 }
 $sourceMedian=0.0;$targetMedian=0.0;if($TransferPitch){$sourceMedian=[HeartPitchMath]::Median($sourceVoiced.ToArray());$targetMedian=[HeartPitchMath]::Median($targetVoiced.ToArray())}
 $start=[int[]]::new($tokens+1);for($i=0;$i -lt $tokens;$i++){$start[$i+1]=$start[$i]+2*$d[$i]};$ticks=$start[$tokens]
 $f=[float[]]::new($ticks);$n=[float[]]::new($ticks);$src=[double[]]::new($ticks);[Array]::Fill($src,-1.0);$obs=[float[]]::new($ticks)
 for($i=0;$i -lt $tokens;$i++){$len=2*$d[$i];$old=2*$Base.Durations[$i];for($j=0;$j -lt $len;$j++){$at=$start[$i]+$j;if($len -eq $old){$f[$at]=$Base.F0[$oldStart[$i]+$j];$n[$at]=$Base.N[$oldStart[$i]+$j]}else{$x=($j+0.5)*$old/$len-0.5;$f[$at]=[HeartPitchMath]::Interpolate($Base.F0,$oldStart[$i],$old,$x);$n[$at]=[HeartPitchMath]::Interpolate($Base.N,$oldStart[$i],$old,$x)}}}
 $transferred=0;$mapped=0;$clamped=0
 foreach($span in $Spans){$first=$start[$span.FirstToken];$last=$start[$span.EndToken];for($t=$first;$t -lt $last;$t++){
  $sec=$span.StartSeconds+($t-$first+0.5)/($last-$first)*($span.EndSeconds-$span.StartSeconds);$src[$t]=$sec;$mapped++
  $ix=[math]::Min($Pitch.Hz.Length-1,[int][math]::Floor($sec/$Pitch.Hop));$hz=$Pitch.Hz[$ix];if($Pitch.Confidence[$ix] -lt 0.65 -or $hz -le 0){continue};$obs[$t]=$hz
  # Preserve the target's learned unvoiced states and N. Transfer relative contour only.
  if($TransferPitch -and $f[$t] -gt 75){$desired=$targetMedian*$hz/$sourceMedian;$bounded=[math]::Max(90.0,[math]::Min(320.0,$desired));if($desired -ne $bounded){$clamped++};$f[$t]=[float][math]::Exp((1.0-$Strength)*[math]::Log($f[$t])+$Strength*[math]::Log($bounded));$transferred++}
 }}
 return [HeartTransferResult]@{Score=[HeartScoreInput]@{Text=$Base.Text;Phones=$Base.Phones;Durations=$d;F0=$f;N=$n;Style=[float[]]$Base.Style.Clone()};SourcePitchMedian=$sourceMedian;TargetPitchMedian=$targetMedian;TransferredTicks=$transferred;MappedTicks=$mapped;ClampedTicks=$clamped;SourceSeconds=$src;ObservedHz=$obs}
}
function Convert-HeartScoreToField([HeartScoreInput]$Score){
 if($Score.Durations.Length -ne $Score.Phones.Length+2 -or $Score.F0.Length -ne $Score.N.Length -or $Score.Style.Length -ne 128){throw 'Invalid generator score extent'}
 $ticks=0L;foreach($v in $Score.Durations){if($v -lt 1){throw 'Invalid duration'};$ticks+=2L*$v};if($ticks -ne $Score.F0.Length -or $ticks -gt [int]::MaxValue/512){throw 'Invalid generator score clock'}
 foreach($v in $Score.F0){if(![float]::IsFinite($v)){throw 'Nonfinite F0'}};foreach($v in $Score.N){if(![float]::IsFinite($v)){throw 'Nonfinite N'}};foreach($v in $Score.Style){if(![float]::IsFinite($v)){throw 'Nonfinite style'}}
 $missing=[Collections.Generic.List[string]]::new();$field=$heartFieldKernel.Invoke(('^'+$Score.Phones+'$').ToCharArray(),$Score.Durations,$Score.F0,$Score.N,$heartIndexedPrimary,$heartIndexedCoverage,$missing)
 return ,$field
}
# Recognizers can submit Kokoro phonetic tokens directly, without text or G2P.
function New-HeartPhoneticScore([string]$Phones){
 if([string]::IsNullOrEmpty($Phones) -or $Phones.Length -gt 510 -or $Phones.Contains('^') -or $Phones.Contains('$')){throw 'Invalid unpadded Kokoro phoneme sequence'}
 $score=Invoke-FastHeartScore $heartScoreBank $Phones
 $style=[float[]]::new(128);[Array]::Copy($heartStyles,128*($Phones.Length-1),$style,0,128)
 return [HeartScoreInput]@{Phones=$Phones;Durations=$score.D;F0=$score.F;N=$score.N;Style=$style}
}
