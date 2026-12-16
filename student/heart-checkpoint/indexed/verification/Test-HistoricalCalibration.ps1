#requires -Version 7.7
$ErrorActionPreference='Stop';$root=Split-Path $PSScriptRoot -Parent
. "$root/faculty/Open-FastHeartFrontend.ps1" -heartRoot $root
Import-Module "$PSScriptRoot/Kokoro.CaptureKernels-690c81b.psm1" -Force
. "$root/faculty/Open-FastHeartPacked.ps1"
. "$root/faculty/Convert-HeartHexagonInput.ps1"
# Historical October fixture: its calibrated scales, NOT its fixed job or a current job.
$fixture=Get-Content "$PSScriptRoot/calibration/front10-20261008-fixture.json" -Raw|ConvertFrom-Json
$scales=[double[]]$fixture.DecoderScales
$rows=foreach($x in Import-Csv "$PSScriptRoot/FP32-coverage-reference.csv"){
 $a=Get-FastHeartGeneratorInput $x.Text;$b=Get-FastHeartScoreInput $x.Text;$d=$a.F0.Length
 $peak=[double[]]::new(512);$sum=[double[]]::new(512);$sq=[double[]]::new(512);(Get-ChannelStatsKernel).Invoke($a.Field,512,$peak,$sum,$sq)
 $maxRatio=0.0;$worst=-1;$risk=0
 for($c=0;$c -lt 512;$c++){$ratio=$peak[$c]/$scales[$c];if($ratio -gt $maxRatio){$maxRatio=$ratio;$worst=$c};if($ratio -ge 32767.5){$risk++}}
 $noiseAt=32768L*[long][math]::Ceiling($d/32.0)+128L*[long][math]::Ceiling(4*$d/128.0)
 $layout=[pscustomobject]@{Frames=60L*$d+1;Samples=300L*$d;InputBytes=$noiseAt+128;SourceNoise=[pscustomobject]@{Seeded=$true;InputOffset=$noiseAt}}
 $status='';$bytes=0;$packMs=0.0
 if($risk){$refRejected=$false;$directRejected=$false;try{$null=Convert-HeartHexagonInput -Prepared $a -DecoderScales $scales -Layout $layout}catch{$refRejected=$true};try{$null=Convert-FastHeartPackedInput -Prepared $b -DecoderScales $scales -Layout $layout}catch{$directRejected=$true};if(!$refRejected -or !$directRejected){throw 'Mismatched saturation rejection'};$status='RangeRejected'}
 else{$ref=Convert-HeartHexagonInput -Prepared $a -DecoderScales $scales -Layout $layout;$p=Convert-FastHeartPackedInput -Prepared $b -DecoderScales $scales -Layout $layout;if(![Linq.Enumerable]::SequenceEqual[byte]($ref.Activation,$p.Activation)){throw "Historical scale mismatch $($x.Id)"};$status='PackedExact';$bytes=$p.Activation.Length;$packMs=$p.PackMs}
 Write-Host "$($x.Id) $status max ratio $([math]::Round($maxRatio,1)) risk $risk"
 [pscustomobject]@{Id=$x.Id;Ticks=$d;Precision=$a.Precision;MaxQuantizerCode=$maxRatio;WorstChannel=$worst;RiskChannels=$risk;ExactBytes=$bytes;DirectPackMs=$packMs;Status=$status}
}
$rows|Export-Csv "$PSScriptRoot/historical-calibration.csv"
$rows|Group-Object Status|Select-Object Name,Count|Format-Table
"Max code $(($rows|Measure-Object MaxQuantizerCode -Maximum).Maximum); total exact bytes $(($rows|Measure-Object ExactBytes -Sum).Sum)"
