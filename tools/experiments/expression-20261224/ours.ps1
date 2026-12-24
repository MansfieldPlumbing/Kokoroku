param($Out,$Relations='Sentence') (Get-Process -Id $PID).PriorityClass='BelowNormal'; $src="$PWD/Kokoroku.ps1"; . $src; $all=(Open-Kokoroku $src "$PWD/build/test-assets" 'Preferred').With(@{Relations=$Relations}); $o=[IO.StreamWriter]::new("$PWD/$Out"); $bad=@{}; $n=0
foreach($l in [IO.File]::ReadAllLines("$PWD/build/lit/clause.txt")){ $n++; try{ $x=Invoke-KokorokuStages $all $l @{} $null $false ([StudentReading]::new(42)) }catch{ $bad["$_"]=@($bad["$_"])+$l; continue }
 $c=$x.Contexts; if(!$c){continue}; $s=[int[]]::new($x.Durations.Count+1); for($i=0;$i -lt $x.Durations.Count;$i++){$s[$i+1]=$s[$i]+2*$x.Durations[$i]}
 $A=foreach($f in $c.From){$s[$f+1]}; $Z=foreach($f in $c.To){$s[$f+2]}; $o.WriteLine((@{T=$l;W=[string[]]$c.Words;A=[int[]]$A;Z=[int[]]$Z;F=[float[]]$x.F0}|ConvertTo-Json -Compress)) }
$o.Dispose(); "$n lines"; $bad.GetEnumerator()|%{ "$($_.Value.Count-0) x $($_.Key)  e.g. $(@($_.Value|?{$_})[0])" }
