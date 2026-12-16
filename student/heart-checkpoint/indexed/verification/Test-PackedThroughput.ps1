#requires -Version 7.7
param([ValidateRange(1,20)][int]$Rounds=3)
$ErrorActionPreference='Stop';$root=Split-Path $PSScriptRoot -Parent
. "$root/faculty/Open-FastHeartFrontend.ps1" -heartRoot $root
Import-Module "$PSScriptRoot/Kokoro.CaptureKernels-690c81b.psm1" -Force
. "$root/faculty/Open-FastHeartPacked.ps1"
. "$root/faculty/Convert-HeartHexagonInput.ps1"
$scales=[double[]]::new(512);for($c=0;$c -lt 512;$c++){$scales[$c]=0.008+0.00001*$c}
$cases=Import-Csv "$PSScriptRoot/FP32-coverage-reference.csv"
function Get-TestLayout([int]$d){
 $noiseAt=32768L*[long][math]::Ceiling($d/32.0)+128L*[long][math]::Ceiling(4*$d/128.0)
 [pscustomobject]@{Frames=60L*$d+1;Samples=300L*$d;InputBytes=$noiseAt+128;SourceNoise=[pscustomobject]@{Seeded=$true;InputOffset=$noiseAt}}
}
function Invoke-Path([string]$text,[string]$mode){
 if($mode -ceq 'Reference'){$a=Get-HeartGeneratorInput $text;$layout=Get-TestLayout $a.F0.Length;Convert-HeartHexagonInput -Prepared $a -DecoderScales $scales -Layout $layout}
 else{$a=Get-FastHeartScoreInput $text;$layout=Get-TestLayout $a.F0.Length;Convert-FastHeartPackedInput -Prepared $a -DecoderScales $scales -Layout $layout}
}
# One complete warm-up for both paths; no timing or caching of text outputs.
foreach($x in $cases){$null=Invoke-Path $x.Text Reference;$null=Invoke-Path $x.Text Direct}
$rows=foreach($round in 1..$Rounds){foreach($x in $cases){$order=if($round%2){@('Reference','Direct')}else{@('Direct','Reference')};foreach($mode in $order){
 $sw=[Diagnostics.Stopwatch]::StartNew();$p=Invoke-Path $x.Text $mode;$ms=$sw.Elapsed.TotalMilliseconds
 [pscustomobject]@{Round=$round;Id=$x.Id;Mode=$mode;Ticks=$p.Ticks;Bytes=$p.Activation.Length;TotalMs=$ms}
}}}
$rows|Export-Csv "$PSScriptRoot/packed-throughput.csv"
$rows|Group-Object Mode|ForEach-Object{$sec=($_.Group|Measure-Object Ticks -Sum).Sum/80;$ms=($_.Group|Measure-Object TotalMs -Sum).Sum;"$($_.Name): $sec seconds / $ms ms = $([math]::Round(1000*$sec/$ms,2))x"}
