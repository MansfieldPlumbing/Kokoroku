#requires -Version 7.7
# Dot-source after Open-FastHeartFrontend and importing the existing capture kernels.
$heartPackedKernel=New-IndexedFieldKernel -PackCroutons
class HeartScoreInput {
 [string]$Text
 [string]$Phones
 [int[]]$Durations
 [float[]]$F0
 [float[]]$N
 [float[]]$Style
 [double]$PhonemizerMs
 [double]$ScoreMs
 [double]$StyleMs
}
class HeartPackedInput {
 [byte[]]$Activation
 [float[]]$Style
 [string]$Precision
 [string[]]$MissingPrimary
 [int]$Ticks
 [long]$Samples
 [int]$Tiles
 [long]$CroutonBytes
 [long]$F0Offset
 [long]$NoiseOffset
 [bool]$CoefficientAdmission=$false
 [double]$PackMs
}
function Get-FastHeartScoreInput([string]$Sentence){
 $timer=[Diagnostics.Stopwatch]::StartNew();$result=$heartPronounce.Invoke($Sentence);$phones=[string]$result.KokoroPhones;$phoneMs=$timer.Elapsed.TotalMilliseconds
 if(!$result.Complete -or !$phones -or $phones.Length -gt 510){throw 'Incomplete or oversized phoneme sequence'}
 $timer.Restart();$score=Invoke-FastHeartScore $heartScoreBank $phones;$scoreMs=$timer.Elapsed.TotalMilliseconds
 $timer.Restart();$voice=[float[]]::new(128);[Array]::Copy($heartStyles,128*($phones.Length-1),$voice,0,128);$styleMs=$timer.Elapsed.TotalMilliseconds
 return [HeartScoreInput]@{Text=$Sentence;Phones=$phones;Durations=$score.D;F0=$score.F;N=$score.N;Style=$voice;PhonemizerMs=$phoneMs;ScoreMs=$scoreMs;StyleMs=$styleMs}
}
function Convert-FastHeartPackedInput {
 [CmdletBinding()]
 param([Parameter(Mandatory)][HeartScoreInput]$Prepared,[Parameter(Mandatory)][double[]]$DecoderScales,[Parameter(Mandatory)]$Layout,[uint32]$Seed=17,[int]$NoiseScale=5417)
 $timer=[Diagnostics.Stopwatch]::StartNew()
 $d=$Prepared.F0.Length
 if(!$Prepared.Phones -or $Prepared.Phones.Length -gt 510 -or $d -lt 1 -or $Prepared.N.Length -ne $d -or $Prepared.Durations.Length -ne $Prepared.Phones.Length+2 -or $Prepared.Style.Length -ne 128 -or $DecoderScales.Length -ne 512){throw 'Heart generator input extent mismatch'}
 $clock=0L;foreach($v in $Prepared.Durations){if($v -lt 1){throw 'Invalid duration'};$clock+=2L*$v};if($clock -ne $d){throw 'Invalid score clock'}
 if(!$Layout.SourceNoise.Seeded -or $Layout.Frames -ne 60L*$d+1 -or $Layout.Samples -ne 300L*$d){throw 'An exact-length seeded generator-only layout is required'}
 $xBytes=32768L*[long][math]::Ceiling($d/32.0);$f0Bytes=128L*[long][math]::Ceiling(4.0*$d/128.0)
 $noiseOffset=[long]$Layout.SourceNoise.InputOffset;$inputBytes=[long]$Layout.InputBytes
 if($noiseOffset-$f0Bytes -lt $xBytes -or $noiseOffset+8 -gt $inputBytes -or $noiseOffset%128 -ne 0 -or $xBytes -gt [int]::MaxValue -or $inputBytes -gt [int]::MaxValue){throw 'Invalid generator input regions'}
 foreach($scale in $DecoderScales){if(![double]::IsFinite($scale) -or $scale -le 0){throw 'Invalid calibrated scale'}}
 foreach($f in $Prepared.F0){if(![float]::IsFinite($f) -or ([double]$f*65536) -lt [int]::MinValue -or ([double]$f*65536) -gt [int]::MaxValue){throw 'Pitch cannot be represented as signed Q16 Hz'}}
 foreach($v in $Prepared.N){if(![float]::IsFinite($v)){throw 'Nonfinite envelope'}}
 foreach($v in $Prepared.Style){if(![float]::IsFinite($v)){throw 'Nonfinite acoustic style'}}
 $missing=[Collections.Generic.List[string]]::new();$croutons=$heartPackedKernel.Invoke(('^'+$Prepared.Phones+'$').ToCharArray(),$Prepared.Durations,$Prepared.F0,$Prepared.N,$heartIndexedPrimary,$heartIndexedCoverage,$missing,$DecoderScales)
 if($croutons.Length -ne $xBytes){throw 'Packed extent mismatch'}
 $act=ConvertTo-KokoroGeneratorInput -XCroutons $croutons -Pitch $Prepared.F0 -Ticks $d -InputBytes $inputBytes -NoiseOffset $noiseOffset -Seed $Seed -NoiseScale $NoiseScale
 $precision=if($missing.Count){'Coverage-Q8'}else{'Q8'}
 return [HeartPackedInput]@{Activation=$act;Style=[float[]]$Prepared.Style.Clone();Precision=$precision;MissingPrimary=$missing.ToArray();Ticks=$d;Samples=300L*$d;Tiles=[int][math]::Ceiling((60.0*$d+1)/32);CroutonBytes=$xBytes;F0Offset=$noiseOffset-$f0Bytes;NoiseOffset=$noiseOffset;CoefficientAdmission=$false;PackMs=$timer.Elapsed.TotalMilliseconds}
}
