param([string]$Faculty="$PSScriptRoot/portable/faculty",[string]$Package='/mnt/data/phonics-direct',[int]$Repetitions=25)
$ErrorActionPreference='Stop'
. "$Faculty/Sum.ps1"
. "$Faculty/Operations.ps1"
. "$Faculty/HeartScore.ps1"
. "$Faculty/Open-QuantizedOperations.ps1"
. "$Faculty/CompactOperations.ps1"
$timer=[Diagnostics.Stopwatch]::StartNew();$old=Open-QuantizedOperations "$Faculty/Operations-q8.bin" 8;$expandedLoadMs=$timer.Elapsed.TotalMilliseconds
$timer.Restart();$compact=Open-CompactOperations "$Faculty/Operations-q8.bin";$compactLoadMs=$timer.Elapsed.TotalMilliseconds
$scoreBank=Open-HeartScore "$Faculty/HeartScore.bin"
if($compact.Count -ne $old.Count){throw 'Vector count mismatch'}
[pscustomobject]@{Vectors=$compact.Count;ExpandedPayload=$old.Count*512*4;CompactPayload=$compact.Count*(512+4);ExpandedLoadMs=$expandedLoadMs;CompactLoadMs=$compactLoadMs}|Export-Csv "$PSScriptRoot/compact-load.csv"
$rows=[Collections.Generic.List[object]]::new()
foreach($case in 1..6){
 $phones=Get-Content "$Package/direct/$case.txt";$score=Invoke-HeartScore $scoreBank $phones
 foreach($depth in 1,6,10){
  $a=New-Field $old $phones $score $depth;$b=New-CompactField $compact $phones $score $depth
  if(![Linq.Enumerable]::SequenceEqual[float]($a,$b)){throw "Mismatch case=$case depth=$depth"}
  $buf=[byte[]]::new(4*$b.Length);[Buffer]::BlockCopy($b,0,$buf,0,$buf.Length)
  $hash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($buf))
  $aTimes=[double[]]::new($Repetitions);$bTimes=[double[]]::new($Repetitions)
  for($run=0;$run -lt $Repetitions;$run++){
    if($run%2 -eq 0){$timer.Restart();$null=New-Field $old $phones $score $depth;$aTimes[$run]=$timer.Elapsed.TotalMilliseconds;$timer.Restart();$null=New-CompactField $compact $phones $score $depth;$bTimes[$run]=$timer.Elapsed.TotalMilliseconds}
    else{$timer.Restart();$null=New-CompactField $compact $phones $score $depth;$bTimes[$run]=$timer.Elapsed.TotalMilliseconds;$timer.Restart();$null=New-Field $old $phones $score $depth;$aTimes[$run]=$timer.Elapsed.TotalMilliseconds}
  }
  [Array]::Sort($aTimes);[Array]::Sort($bTimes);$mid=[int][math]::Floor($Repetitions/2)
  $rows.Add([pscustomobject]@{Case=$case;Depth=$depth;Ticks=$score.F.Length;ExpandedMedianMs=$aTimes[$mid];CompactMedianMs=$bTimes[$mid];Hash=$hash;Exact=$true})
 }
}
$rows|Export-Csv "$PSScriptRoot/compact-field.csv"; $rows|Format-Table -Property Case,Depth,Ticks,ExpandedMedianMs,CompactMedianMs,Exact
