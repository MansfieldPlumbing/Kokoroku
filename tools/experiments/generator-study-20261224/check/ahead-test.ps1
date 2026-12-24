$ErrorActionPreference='Stop'; [Diagnostics.Process]::GetCurrentProcess().PriorityClass='BelowNormal'
$env:KOKOROKU_ASSETS='C:/Dev/Kokoroku-Heart-release-assets'; . C:/Dev/tmp/gen-edit/Invoke-HexagonDevelopment.ps1; . C:/Dev/tmp/gen-edit/src/jobs/Kokoro.Generator60x16Run.ps1
$n=0; $l=[Collections.Generic.List[hashtable]]::new(); foreach($line in [IO.File]::ReadLines('C:/Dev/tmp/live-state/i-all.tsv')){ $n++; if($n -lt 250000 -or $n -gt 270000){ if($n -gt 270000){break}; continue }
  $a=$line.Split("`t"); $h=@{Op=$a[1]}; foreach($kv in $a[2].Split(' ')){ $e=$kv.IndexOf('='); if($e -gt 0){ $x=$kv.Substring($e+1); $v=0L; $h[$kv.Substring(0,$e)]=if([long]::TryParse($x,[ref]$v)){$v}else{$x} } }; $l.Add($h) }
"parsed $((Get-Date)-[Diagnostics.Process]::GetCurrentProcess().StartTime) $($l.Count)"
$w=Add-KokoroCodeAhead $l; "steps $($l.Count) asked $($w.Asked)"; $isa=Get-InstructionSet; $b=0L; foreach($s in $l){ if($s.Op -cne 'label'){ $b+=& $isa.Length $s } }; "bytes $b"
if(!$w.Asked){"none"; exit}; $k=0; while($w.Steps[$k].Op -cne 'l2fetch'){ $k++ }; ($w.Steps[($k-9)..($k+6)] | % { $s=$_; $s.Op+'('+(($s.Keys | ? { $_ -ne 'Op' } | % { "$_=$($s[$_])" }) -join ',')+')' }) -join ' '
$enc=New-HexagonEncoder; $enc | Get-Member -MemberType Method | % Name | select -First 20
