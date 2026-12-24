param($Root='') $src="$PWD$Root/Kokoroku.ps1"; . $src; $all=Open-Kokoroku $src "C:/Dev/Kokoroku-Heart-release-assets" 'Related'; $ok=0; $n=0
foreach($l in [IO.File]::ReadAllLines("$PWD/build/lit/ask.tsv")){ $want,$t=$l.Split("`t"); $x=Invoke-KokorokuStages $all $t; $w=$x.Contexts.Words; $last=0; for($i=1;$i -lt $w.Count;$i++){ if($x.Contexts.Gaps -and $x.Contexts.Gaps[$i] -match '[.?!]'){$last=$i} }
 $got=@($x.Related|?{$_.Lean -gt 0 -and $_.Word -ge $last -and ([int]$_.Kind -band [int]([StudentDoing]::Answer))}|%{$w[$_.Word]}) -join '+'; if(!$got){$got='.'}; $n++; if($got -ceq $want){$ok++}else{"  wanted $want got $got : $t  [" + (($x.Related|?{$_.Lean -gt 0}|%{"$($w[$_.Word]) $($_.Kind) $([Math]::Round($_.Lean,1))"}) -join '; ')+']'} }
"$ok of $n right"
