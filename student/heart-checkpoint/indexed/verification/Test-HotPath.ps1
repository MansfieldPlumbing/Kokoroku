#requires -Version 7.7
param([int]$Rounds=3)
$ErrorActionPreference='Stop';$root=Split-Path $PSScriptRoot -Parent
$init=[Diagnostics.Stopwatch]::StartNew();. "$root/faculty/Open-FastHeartFrontend.ps1" -heartRoot $root;"Init $($init.Elapsed.TotalMilliseconds) ms"
function Hash-Array([Array]$v){$b=[byte[]]::new([Buffer]::ByteLength($v));[Buffer]::BlockCopy($v,0,$b,0,$b.Length);[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($b))}
$cases=@(Import-Csv "$PSScriptRoot/FP32-coverage-reference.csv")
$compact=@{};foreach($r in Import-Csv "$PSScriptRoot/compact-frontend.csv"){$compact[$r.Id]=$r.FieldHash}
# Cold OOV probe before any ordinary reference call. The original bank's
# phoneme receipt is the oracle; the build-time G2P statistics must already be loaded.
$coldOov=Get-FastHeartGeneratorInput $cases[12].Text
if($coldOov.Phones -cne $cases[12].Phones -or $phonicsType.GetField('Trained',$phonicsFlags).GetValue($null) -or !$phonicsType.GetField('Loaded',$phonicsFlags).GetValue($null)){throw 'Cold OOV preloaded-statistics gate failed'}
"Cold OOV (includes first lexical initialization) $($coldOov.PhonemizerMs) ms; Loaded=True; Trained=False; exact phones"

$rows=foreach($x in $cases){
 $a=Get-HeartGeneratorInput $x.Text;$b=Get-FastHeartGeneratorInput $x.Text
 if($b.Phones -cne $x.Phones -or (Hash-Array $b.Field) -cne $compact[$x.Id] -or (Hash-Array $b.F0) -cne $x.F0Hash -or (Hash-Array $b.Style) -cne $x.StyleHash){throw "$($x.Id) stored reference mismatch"}
 foreach($prop in 'Phones','Precision'){if($a.$prop -cne $b.$prop){throw "$($x.Id) mismatch $prop"}}
 if(($a.MissingPrimary -join '|') -cne ($b.MissingPrimary -join '|')){throw "$($x.Id) missing primary mismatch"}
 foreach($prop in 'Durations','F0','N','Style','Field'){if((Hash-Array $a.$prop) -cne (Hash-Array $b.$prop)){throw "$($x.Id) mismatch $prop"}}
 [pscustomobject]@{Id=$x.Id;Text=$x.Text;Ticks=$b.F0.Length;Precision=$b.Precision;FieldHash=(Hash-Array $b.Field);Status='PASS'}
 Write-Host "PASS $($x.Id) score $([math]::Round($a.ScoreMs,2)) -> $([math]::Round($b.ScoreMs,2)) ms, field $([math]::Round($a.FieldMs,2)) -> $([math]::Round($b.FieldMs,2)) ms"
}
if($phonicsType.GetField('Trained',$phonicsFlags).GetValue($null)){throw 'Runtime G2P unexpectedly trained'}
$rows|Export-Csv "$PSScriptRoot/hotpath-parity.csv"
# Alternate paths per utterance per round; initialization and verification excluded.
$times=foreach($round in 1..$Rounds){foreach($x in $cases){
 $order=if($round%2){@('Reference','Indexed')}else{@('Indexed','Reference')}
 foreach($mode in $order){$sw=[Diagnostics.Stopwatch]::StartNew();$a=if($mode -ceq 'Reference'){Get-HeartGeneratorInput $x.Text}else{Get-FastHeartGeneratorInput $x.Text};$ms=$sw.Elapsed.TotalMilliseconds;[pscustomobject]@{Round=$round;Id=$x.Id;Mode=$mode;Ticks=$a.F0.Length;TotalMs=$ms;PhoneMs=$a.PhonemizerMs;ScoreMs=$a.ScoreMs;FieldMs=$a.FieldMs;StyleMs=$a.StyleMs}}
}}
$times|Export-Csv "$PSScriptRoot/hotpath-timing.csv"
$times|Group-Object Mode|ForEach-Object{$sec=($_.Group|Measure-Object Ticks -Sum).Sum/80;$ms=($_.Group|Measure-Object TotalMs -Sum).Sum;"$($_.Name): $sec seconds / $ms ms = $([math]::Round(1000*$sec/$ms,2))x"}
