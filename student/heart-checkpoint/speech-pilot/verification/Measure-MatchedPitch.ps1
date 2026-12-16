param([string]$Destination="$PSScriptRoot/output")
$ErrorActionPreference='Stop'
function Get-Correlation([double[]]$X,[double[]]$Y){if($X.Length -lt 3 -or $X.Length -ne $Y.Length){throw 'Invalid correlation extent'};$mx=($X|Measure-Object -Average).Average;$my=($Y|Measure-Object -Average).Average;$xx=0.0;$yy=0.0;$xy=0.0;for($i=0;$i -lt $X.Length;$i++){$a=$X[$i]-$mx;$b=$Y[$i]-$my;$xx+=$a*$a;$yy+=$b*$b;$xy+=$a*$b};if($xx*$yy -le 0){throw 'Degenerate variance'};return $xy/[math]::Sqrt($xx*$yy)}
$rows=Import-Csv "$Destination/ticks.csv"
$result=foreach($source in 'plain','emphasis'){foreach($pair in @(@('reference','pitch'),@('timing','combined'))){
 $a=@($rows|Where-Object Case -ceq "$source-$($pair[0])");$b=@($rows|Where-Object Case -ceq "$source-$($pair[1])")
 if($a.Length -ne $b.Length){throw 'Comparison clock mismatch'}
 $s=[Collections.Generic.List[double]]::new();$ref=[Collections.Generic.List[double]]::new();$out=[Collections.Generic.List[double]]::new();$errors=[Collections.Generic.List[double]]::new()
 for($i=0;$i -lt $a.Length;$i++){
 if($a[$i].Tick -ne $b[$i].Tick -or $a[$i].SourceHz -ne $b[$i].SourceHz){throw 'Comparison alignment mismatch'}
 if([double]$a[$i].SourceHz -gt 0 -and [double]$a[$i].OutputHz -gt 0 -and [double]$b[$i].OutputHz -gt 0 -and [double]$a[$i].TargetF0 -gt 75 -and [double]$b[$i].TargetF0 -gt 75){$s.Add([double]$a[$i].SourceHz);$ref.Add([double]$a[$i].OutputHz);$out.Add([double]$b[$i].OutputHz);$errors.Add([math]::Abs([double]$b[$i].TargetF0-[double]$b[$i].OutputHz))}}
 $e=$errors.ToArray();[Array]::Sort($e);$mid=[int][math]::Floor($e.Length/2.0);$median=if($e.Length%2){$e[$mid]}else{($e[$mid-1]+$e[$mid])/2}
 [pscustomobject]@{Source=$source;Control=$pair[0];Transfer=$pair[1];MatchedTicks=$s.Count;ControlCorrelation=Get-Correlation $s.ToArray() $ref.ToArray();TransferCorrelation=Get-Correlation $s.ToArray() $out.ToArray();TransferMedianAbsHzError=$median}
}}
$result|Export-Csv "$Destination/matched-pitch.csv";$result|Format-Table
