#requires -Version 7.7
# Dot-source once per runspace. No renderer or generator assets are required.
param([string]$heartRoot=(Split-Path $PSScriptRoot -Parent),[ValidateSet('FP32','Q16','Q8')][string]$heartPrecision='Q8',[ValidateSet('FP32','Q8')][string]$heartCoveragePrecision='FP32')
$ErrorActionPreference='Stop'
$stylePath=Join-Path $heartRoot 'faculty/HeartStyle.bin'
if((Get-FileHash -LiteralPath $stylePath).Hash -cne '30DAF9BD0E322352EEE4ADF65D9B2F2ED8AC344248F6353A26ADE3EE9A6C755F'){throw 'Heart style pin mismatch'}
$styleBytes=[IO.File]::ReadAllBytes($stylePath)
if($styleBytes.Length -ne 510*128*4){throw 'Heart style extent mismatch'}
$heartStyles=[float[]]::new(510*128)
[Buffer]::BlockCopy($styleBytes,0,$heartStyles,0,$styleBytes.Length)
Remove-Variable styleBytes
if((Get-FileHash "$heartRoot/Phonemizer.dll").Hash -cne '0E42E746E5B076874CFD2BB1D79DC1BE694633901B39D12C8D393B46AFA6781B'){throw 'Phonemizer pin mismatch'}
$heartPronounce=[Reflection.Assembly]::LoadFrom("$heartRoot/Phonemizer.dll").GetType('CoreDriver',$true).GetMethod('Run').CreateDelegate([Func[string,object]])
. "$heartRoot/faculty/Sum.ps1"
. "$heartRoot/faculty/Operations.ps1"
. "$heartRoot/faculty/HeartScore.ps1"
. "$heartRoot/faculty/Open-QuantizedOperations.ps1"
. "$heartRoot/faculty/CompactOperations.ps1"
$heartExpectedBanks=@{'HeartScore.bin'='965DEB72452CF7FE2576BDD758756798965E7BBCB272E9D3782FAFE3A91BCD5A';'Operations.bin'='DDF73BBEB3F6F062B50816E7A7633EB03FE4F5326120D59A1FCE002117AACC B2';'Operations-q16.bin'='BA649D003462B8DB5A23B7D620DF30825820C437B7404B54E961002F0484B772';'Operations-q8.bin'='99544119B3514B95B7329640FFC09CE7C DCEF8EF5B1534107786F8895EB32484'}
$heartBankFile=switch($heartPrecision){'FP32'{'Operations.bin'};'Q16'{'Operations-q16.bin'};'Q8'{'Operations-q8.bin'}}
foreach($name in @("HeartScore.bin",$heartBankFile)){if((Get-FileHash "$heartRoot/faculty/$name").Hash -cne ($heartExpectedBanks[$name].Replace(" ",""))){throw "Faculty pin mismatch: $name"}}
$heartScoreBank=Open-HeartScore "$heartRoot/faculty/HeartScore.bin"
$heartFieldBank=switch($heartPrecision){'FP32'{Open-Operations "$heartRoot/faculty/Operations.bin"};'Q16'{Open-QuantizedOperations "$heartRoot/faculty/Operations-q16.bin" 16};'Q8'{Open-CompactOperations "$heartRoot/faculty/Operations-q8.bin"}}
if($heartCoveragePrecision -ceq 'Q8'){
 $heartCoveragePath="$heartRoot/faculty/Operations-coverage-q8.bin"
 if((Get-FileHash $heartCoveragePath).Hash -cne 'DEAED44DB4E8371CA7821E0EA6A8160CDF1E05A4D81C9AEB68EFA6ACC642AFEB'){throw 'Compact coverage bank pin mismatch'}
 $heartCoverageBank=Open-CompactOperations $heartCoveragePath
}else{
 $heartCoveragePath="$heartRoot/faculty/Operations-coverage.bin"
 if((Get-FileHash $heartCoveragePath).Hash -cne '7C36E6FEFE63CA2ECAB2881822568453A285927C20EB4DB46B53E9EDD553CFE0'){throw 'Coverage bank pin mismatch'}
 $heartCoverageBank=Open-Operations $heartCoveragePath
}
# The procedural faculty returns generator inputs without drawing noise, executing
# the CPU generator, or writing audio. The backend owns realization.
class HeartGeneratorInput {
 [string]$Text
 [string]$Phones
 [string]$Precision
 [string[]]$MissingPrimary
 [int[]]$Durations
 [float[]]$F0
 [float[]]$N
 [float[]]$Field
 [float[]]$Style
 [double]$PhonemizerMs
 [double]$ScoreMs
 [double]$FieldMs
 [double]$StyleMs
}
function Get-HeartGeneratorInput([string]$Sentence){
 $timer=[Diagnostics.Stopwatch]::StartNew();$result=$heartPronounce.Invoke($Sentence);$phones=[string]$result.KokoroPhones
 $phoneMs=$timer.Elapsed.TotalMilliseconds
 if(!$result.Complete -or !$phones -or $phones.Length -gt 510){throw 'Incomplete or oversized phoneme sequence'}
 $timer.Restart();$score=Invoke-HeartScore $heartScoreBank $phones;$scoreMs=$timer.Elapsed.TotalMilliseconds
 $timer.Restart();$unseen=[Collections.Generic.List[string]]::new()
 $bearings=Get-Bearings $phones $score
 foreach($key in $bearings){if(!$heartFieldBank.ContainsKey($key[0]) -and !$unseen.Contains($key[0])){$unseen.Add($key[0])}}
 $pathUsed=$heartPrecision
 if($unseen.Count){
  $pathUsed='Coverage-'+$heartCoveragePrecision
  $field=if($heartCoveragePrecision -ceq 'Q8'){New-CompactField $heartCoverageBank $phones $score 10 $bearings}else{New-Field $heartCoverageBank $phones $score 10 $bearings}
 }
 elseif($heartPrecision -ceq 'Q8'){$field=New-CompactField $heartFieldBank $phones $score 10 $bearings}
 else{$field=New-Field $heartFieldBank $phones $score 10 $bearings}
 $fieldMs=$timer.Elapsed.TotalMilliseconds
 $timer.Restart();$voice=[float[]]::new(128);[Array]::Copy($heartStyles,128*($phones.Length-1),$voice,0,128);$styleMs=$timer.Elapsed.TotalMilliseconds
 if($field.Length -ne 512*$score.F.Length -or $voice.Length -ne 128 -or $score.N.Length -ne $score.F.Length){throw 'Generator input extent mismatch'}
 return [HeartGeneratorInput]@{Text=$Sentence;Phones=$phones;Precision=$pathUsed;MissingPrimary=$unseen.ToArray();Durations=$score.D;F0=$score.F;N=$score.N;Field=$field;Style=$voice;PhonemizerMs=$phoneMs;ScoreMs=$scoreMs;FieldMs=$fieldMs;StyleMs=$styleMs}
}
