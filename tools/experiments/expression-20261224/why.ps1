param([string]$Line) $src="$PWD/Kokoroku.ps1"; . $src; $all=Open-Kokoroku $src "C:/Dev/Kokoroku-Heart-release-assets" 'Related'
$rd=[StudentReading]::new(42); $null=Invoke-KokorokuStages $all 'Yes.' @{} $null $false $rd; $rd.Relations.Because=[Collections.Generic.List[StudentReason]]::new(); $x=Invoke-KokorokuStages $all $Line @{} $null $false $rd
$i=0; foreach($w in $x.Contexts.Words){ "$w bits $($rd.Relations.Bits[$i]) shape $($rd.Relations.Ids.Shape($rd.Relations.WordId[$i])) bears $($rd.Relations.Ids.Bears[$rd.Relations.WordId[$i]])"; $i++ }; $rd.Relations.Because|%{ "$($x.Contexts.Words[$_.Word]) $($_.Clue) x$($_.Share)" }
$rr=$rd.Relations; "roots " + ($rr.RootId -join ' '); "asked " + (($rr.Asked|%{"[$($_.Weight): $($_.Roots -join ' ') until $($_.Until)]"}) -join ' ')
