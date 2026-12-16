#requires -Version 7.7
$ErrorActionPreference='Stop';$root=Split-Path $PSScriptRoot -Parent
foreach($name in 'Generator.bin','Kokoro.OfflineRender.dll','faculty/Operations.bin','faculty/Operations-q16.bin','faculty/Operations-coverage.bin'){if(Test-Path "$root/$name"){throw "Compact isolation failed: $name"}}
. "$root/faculty/Open-HeartFrontend.ps1" -heartRoot $root -heartPrecision Q8 -heartCoveragePrecision Q8
function Hash-Array([Array]$v){$b=[byte[]]::new([Buffer]::ByteLength($v));[Buffer]::BlockCopy($v,0,$b,0,$b.Length);[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($b))}
$rows=foreach($expected in Import-Csv "$PSScriptRoot/FP32-coverage-reference.csv"){
 $a=Get-HeartGeneratorInput $expected.Text;$b=Get-HeartGeneratorInput $expected.Text
 $field=Hash-Array $a.Field;$path=if($expected.Precision -ceq 'Coverage-FP32'){'Coverage-Q8'}else{'Q8'}
 if($a.Precision -cne $path -or $a.F0.Length -ne [int]$expected.Ticks -or (Hash-Array $a.F0) -cne $expected.F0Hash -or (Hash-Array $a.Style) -cne $expected.StyleHash){throw "Clock or bank regression $($expected.Id)"}
 if($field -cne (Hash-Array $b.Field)){throw "Field nondeterminism $($expected.Id)"}
 if($path -ceq 'Q8' -and $field -cne $expected.FieldHash){throw "Primary field regression $($expected.Id)"}
 [pscustomobject]@{Id=$expected.Id;Text=$expected.Text;Precision=$a.Precision;Ticks=$a.F0.Length;WarmMs=$b.PhonemizerMs+$b.ScoreMs+$b.FieldMs+$b.StyleMs;FieldHash=$field;OriginalFieldUnchanged=($field -ceq $expected.FieldHash);Status='PASS'}
}
$rows|Export-Csv "$PSScriptRoot/compact-frontend.csv"
"PASS: $($rows.Count) / $($rows.Count); primary exact: $(@($rows|Where-Object OriginalFieldUnchanged).Count); compact coverage: $(@($rows|Where-Object Precision -eq Coverage-Q8).Count)"
