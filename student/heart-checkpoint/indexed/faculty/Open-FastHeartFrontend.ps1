#requires -Version 7.7
# Explicit opt-in compact Q8 frontend. The reference entry point is retained.
param([string]$heartRoot=(Split-Path $PSScriptRoot -Parent))
. "$heartRoot/faculty/Open-HeartFrontend.ps1" -heartRoot $heartRoot -heartPrecision Q8 -heartCoveragePrecision Q8
# The pinned assembly has an empty EmbeddedStatistics() and otherwise trains lazily
# on the first OOV. Reuse its own existing statistics loader; no new G2P policy.
$phonicsPath="$heartRoot/faculty/PhonicsStatistics.txt"
if((Get-FileHash $phonicsPath).Hash -cne '9FB6338EFA4B3750A017F50C20CCACCC17C6ACECFB01E41137EC382CF13C3781'){throw 'Phonics statistics pin mismatch'}
$phonicsType=$heartPronounce.Method.DeclaringType.Assembly.GetType('CorePhonics',$true)
$phonicsFlags=[Reflection.BindingFlags]'Public,NonPublic,Static'
if(!$phonicsType.GetField('Trained',$phonicsFlags).GetValue($null) -and !$phonicsType.GetField('Loaded',$phonicsFlags).GetValue($null)){
 $phonicsType.GetMethod('LoadStatistics').Invoke($null,[object[]]@([IO.File]::ReadAllText($phonicsPath)))
 if(!$phonicsType.GetField('Loaded',$phonicsFlags).GetValue($null)){throw 'Phonics statistics not admitted'}
}
. "$heartRoot/faculty/FastOperations.ps1"
. "$heartRoot/faculty/FastScore.ps1"
if(($heartScoreBank.Choice.View -join ',') -cne '5,15,15' -or ($heartScoreBank.Choice.Shrink -join ',') -cne '10,2,2'){throw 'Unsupported Heart score policy'}
$heartIndexedPrimary=Open-IndexedOperations $heartFieldBank
$heartIndexedCoverage=Open-IndexedOperations $heartCoverageBank
$heartFieldKernel=New-IndexedFieldKernel
$heartScoreKernel=New-HeartScoreKernel
function Get-FastHeartGeneratorInput([string]$Sentence){
 $timer=[Diagnostics.Stopwatch]::StartNew();$result=$heartPronounce.Invoke($Sentence);$phones=[string]$result.KokoroPhones;$phoneMs=$timer.Elapsed.TotalMilliseconds
 if(!$result.Complete -or !$phones -or $phones.Length -gt 510){throw 'Incomplete or oversized phoneme sequence'}
 $timer.Restart();$score=Invoke-FastHeartScore $heartScoreBank $phones;$scoreMs=$timer.Elapsed.TotalMilliseconds
 $timer.Restart();$unseen=[Collections.Generic.List[string]]::new();$field=$heartFieldKernel.Invoke(('^'+$phones+'$').ToCharArray(),$score.D,$score.F,$score.N,$heartIndexedPrimary,$heartIndexedCoverage,$unseen);$fieldMs=$timer.Elapsed.TotalMilliseconds
 $timer.Restart();$voice=[float[]]::new(128);[Array]::Copy($heartStyles,128*($phones.Length-1),$voice,0,128);$styleMs=$timer.Elapsed.TotalMilliseconds
 if($field.Length -ne 512*$score.F.Length -or $score.N.Length -ne $score.F.Length){throw 'Generator input extent mismatch'}
 $pathUsed=if($unseen.Count){'Coverage-Q8'}else{'Q8'}
 return [HeartGeneratorInput]@{Text=$Sentence;Phones=$phones;Precision=$pathUsed;MissingPrimary=$unseen.ToArray();Durations=$score.D;F0=$score.F;N=$score.N;Field=$field;Style=$voice;PhonemizerMs=$phoneMs;ScoreMs=$scoreMs;FieldMs=$fieldMs;StyleMs=$styleMs}
}
