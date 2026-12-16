#requires -Version 7.7
$ErrorActionPreference='Stop';$root=Split-Path $PSScriptRoot -Parent
. "$root/faculty/Open-FastHeartFrontend.ps1" -heartRoot $root
Import-Module "$PSScriptRoot/Kokoro.CaptureKernels-690c81b.psm1" -Force
. "$root/faculty/Open-FastHeartPacked.ps1"
. "$root/faculty/Convert-HeartHexagonInput.ps1"
function Hash-Array([Array]$v){$b=[byte[]]::new([Buffer]::ByteLength($v));[Buffer]::BlockCopy($v,0,$b,0,$b.Length);[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($b))}
# Deliberately synthetic scales and layout, not a calibrated native fixture.
$scales=[double[]]::new(512);for($c=0;$c -lt 512;$c++){$scales[$c]=0.008+0.00001*$c}
$cases=Import-Csv "$PSScriptRoot/FP32-coverage-reference.csv"
$rows=foreach($x in $cases){
 $a=Get-FastHeartGeneratorInput $x.Text;$b=Get-FastHeartScoreInput $x.Text;$d=$b.F0.Length
 $noiseAt=32768L*[long][math]::Ceiling($d/32.0)+128L*[long][math]::Ceiling(4*$d/128.0)
 $layout=[pscustomobject]@{Frames=60L*$d+1;Samples=300L*$d;InputBytes=$noiseAt+128;SourceNoise=[pscustomobject]@{Seeded=$true;InputOffset=$noiseAt}}
 $sw=[Diagnostics.Stopwatch]::StartNew();$ref=Convert-HeartHexagonInput -Prepared $a -DecoderScales $scales -Layout $layout;$refMs=$sw.Elapsed.TotalMilliseconds
 $p=Convert-FastHeartPackedInput -Prepared $b -DecoderScales $scales -Layout $layout
 if(!( [Linq.Enumerable]::SequenceEqual[byte]($ref.Activation,$p.Activation)) -or (Hash-Array $ref.Style) -cne (Hash-Array $p.Style) -or $p.Precision -cne $a.Precision -or ($p.MissingPrimary -join '|') -cne ($a.MissingPrimary -join '|')){throw "Packed mismatch $($x.Id)"}
 if($p.CoefficientAdmission){throw 'False coefficient admission'}
 Write-Host "PASS $($x.Id) $($p.Activation.Length) bytes, direct $([math]::Round($p.PackMs,3)) ms"
 [pscustomobject]@{Id=$x.Id;Ticks=$d;Bytes=$p.Activation.Length;Halfwords=$p.CroutonBytes/2;Boundary=($d%16 -eq 0);Precision=$p.Precision;ReferencePackMs=$refMs;ReferenceFieldMs=$a.FieldMs;DirectPackMs=$p.PackMs;Hash=(Hash-Array $p.Activation);Status='PASS'}
}
# Negative controls: invalid scale, finite but clipping scale, clock mismatch, bad layout.
$reject=0
foreach($mode in 'ZeroScale','Saturation','Clock','Layout','NonfiniteEnvelope'){
 $sc=[double[]]$scales.Clone();$s=Get-FastHeartScoreInput $cases[-1].Text;$job=$layout.PSObject.Copy();switch($mode){'ZeroScale'{$sc[0]=0};'Saturation'{[Array]::Fill($sc,1e-10)};'Clock'{$s.Durations[0]++};'Layout'{$job.Frames++};'NonfiniteEnvelope'{$s.N[0]=[float]::NaN}}
 $rejected=$false;try{$null=Convert-FastHeartPackedInput -Prepared $s -DecoderScales $sc -Layout $job}catch{$rejected=$true;Write-Host "REJECT $mode : $($_.Exception.Message)"};if(!$rejected){throw "Failed to reject $mode"};$reject++
}
$rows|Export-Csv "$PSScriptRoot/direct-croutons.csv"
"PASS $($rows.Count)/$($rows.Count), $reject/5 negative controls; $((($rows|Measure-Object Bytes -Sum).Sum)) identical activation bytes"
