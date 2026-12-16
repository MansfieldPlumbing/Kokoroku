class ScoreRow {
 [string]$Seq
 [double[][]]$Values
 [string[][]]$Keys
 ScoreRow([string]$s,[int[]]$d,[float[]]$f,[float[]]$en) {
  $this.Seq=$s; $n=$s.Length
  $this.Values=[double[][]]::new($n);$this.Keys=[string[][]]::new($n)
  $at=0; $start=0; $end=0; $ws=0;$we=0
  for($i=0;$i -lt $n;$i++){
   $p=[string]$s[$i];$l=if($i){[string]$s[$i-1]}else{'#'};$r=if($i+1 -lt $n){[string]$s[$i+1]}else{'#'}
   if($i -gt $end){$start=$end+1;$end=$i};while($end -lt $n-1 -and '.,;:!?—$'.IndexOf($s[$end]) -lt 0){$end++}
   if($i -gt $we){$ws=$we+1;$we=$i};while($we -lt $n-1 -and $s[$we] -ne ' ' -and '.,;:!?—$'.IndexOf($s[$we]) -lt 0){$we++}
   $last=[math]::Min(5,$end-$i);$first=[math]::Min(5,$i-$start);$wordEnd=[math]::Min(4,$we-$i);$wordStart=[math]::Min(4,$i-$ws)
   $q=[int][math]::Floor(5.0*($i-$start)/[math]::Max(1,$end-$start+1));$u=[int][math]::Floor(5.0*$i/$n)
   $stress='0';for($k=$i-1;$k -ge $ws;$k--){if($s[$k] -eq 'ˈ' -or $s[$k] -eq 'ˌ'){$stress=[string]$s[$k];break}}
   $punct=[string]$s[$end]
   $this.Keys[$i]=[string[]]@($p,"L$l$p","R$p$r","T$l$p$r","A$p/$first","B$p/$last","C$p/$q","D$p/$wordStart","E$p/$wordEnd","F$p/$stress","G$p/$u","H$p/$punct/$last","I$p/$q/$punct","J$p/$wordEnd/$stress","K$p/$([math]::Min(5,$n-1-$i))","M$p/$q/$wordEnd")
   if($null -ne $d -and $d.Length){
    $v=[double[]]::new(17);$v[0]=$d[$i]
    for($k=0;$k -lt 8;$k++){$t=$at+[int][math]::Floor(($k+.5)*$d[$i]/4);$v[1+$k]=$f[$t];$v[9+$k]=$en[$t]}
    $at+=2*$d[$i];$this.Values[$i]=$v
   }
  }
  if($null -ne $d -and $d.Length -and ($at -ne $f.Length -or $at -ne $en.Length)){throw 'score shape'}
 }
}
function New-Map { return ,([Collections.Generic.Dictionary[string,double[]]]::new([StringComparer]::Ordinal)) }
function Add-Vector($map,[string]$key,[double[]]$v){if(!$map.ContainsKey($key)){$map[$key]=[double[]]::new(18)};$a=$map[$key];for($j=0;$j -lt 17;$j++){$a[$j]+=$v[$j]};$a[17]++}
function Get-Base($map,[string[]]$keys,[bool]$context){
 if(!$map.ContainsKey($keys[0])){return $null};$a=$map[$keys[0]];$v=[double[]]::new(17)
 for($j=0;$j -lt 17;$j++){$v[$j]=$a[$j]/$a[17]}
 if($context){foreach($k in 1,2){if($map.ContainsKey($keys[$k])){$b=$map[$keys[$k]];$w=.9*$b[17]/($b[17]+2);for($j=0;$j -lt 17;$j++){$v[$j]+=$w*($b[$j]/$b[17]-$a[$j]/$a[17])}}};if($map.ContainsKey($keys[3])){$b=$map[$keys[3]];if($b[17] -ge 3){$w=$b[17]/($b[17]+5);for($j=0;$j -lt 17;$j++){$v[$j]=(1-$w)*$v[$j]+$w*$b[$j]/$b[17]}}}}
 return ,$v
}
function Fit-Views([ScoreRow[]]$rows){
 $base=New-Map; $res=New-Map
 foreach($row in $rows){for($i=0;$i -lt $row.Seq.Length;$i++){foreach($k in 0..3){Add-Vector $base $row.Keys[$i][$k] $row.Values[$i]}}}
 foreach($row in $rows){for($i=0;$i -lt $row.Seq.Length;$i++){$b=Get-Base $base $row.Keys[$i] $true;$v=[double[]]::new(17);for($j=0;$j -lt 17;$j++){$v[$j]=$row.Values[$i][$j]-$b[$j]};foreach($k in 4..15){Add-Vector $res $row.Keys[$i][$k] $v}}}
 return @{Base=$base;Residual=$res}
}
function Apply-View($model,[string[]]$keys,[int]$view,[double]$shrink){
 $v=Get-Base $model.Base $keys ($view -ne 0);if($null -eq $v){return $null};if($view -ge 4 -and $model.Residual.ContainsKey($keys[$view])){$b=$model.Residual[$keys[$view]];for($j=0;$j -lt 17;$j++){$v[$j]+=$b[$j]/($b[17]+$shrink)}};return ,$v
}
function Measure-Views($model,[ScoreRow[]]$rows,[object[]]$candidates){
 $results=[Collections.Generic.List[object]]::new()
 foreach($candidate in $candidates){$sse=[double[]]::new(3);$cnt=[int[]]::new(3);$unknown=0
  foreach($row in $rows){for($i=0;$i -lt $row.Seq.Length;$i++){$v=Apply-View $model $row.Keys[$i] $candidate.View $candidate.Shrink;if($null -eq $v){$unknown++;continue};$a=$row.Values[$i];for($j=0;$j -lt 17;$j++){$g=if($j -eq 0){0}elseif($j -le 8){1}else{2};$delta=if($j -eq 0){[math]::Max(1,[math]::Round($v[$j]))-$a[$j]}else{$v[$j]-$a[$j]};$sse[$g]+=$delta*$delta;$cnt[$g]++}}}
  $results.Add([pscustomobject]@{View=$candidate.View;Shrink=$candidate.Shrink;D=[math]::Sqrt($sse[0]/$cnt[0]);F=[math]::Sqrt($sse[1]/$cnt[1]);N=[math]::Sqrt($sse[2]/$cnt[2]);Tokens=$cnt[0];Unknown=$unknown})
 }
 return $results.ToArray()
}
function Get-AcquiredScore($model,[ScoreRow]$row,$choice){
 $n=$row.Seq.Length;$dur=[int[]]::new($n);$vs=[double[][]]::new($n);$total=0
 for($i=0;$i -lt $n;$i++){$v=[double[]]::new(17);foreach($g in 0..2){$c=$choice[$g];$a=Apply-View $model $row.Keys[$i] $c.View $c.Shrink;if($null -eq $a){throw "unobserved phone $($row.Seq[$i])"};$lo=if($g -eq 0){0}elseif($g -eq 1){1}else{9};$hi=if($g -eq 0){0}elseif($g -eq 1){8}else{16};for($j=$lo;$j -le $hi;$j++){$v[$j]=$a[$j]}};$dur[$i]=[math]::Max(1,[math]::Round($v[0]));$total+=2*$dur[$i];$vs[$i]=$v}
 $f=[float[]]::new($total);$e=[float[]]::new($total);$at=0
 for($i=0;$i -lt $n;$i++){$v=$vs[$i];$m=2*$dur[$i];for($j=0;$j -lt $m;$j++){$p=[math]::Max(0.0,[math]::Min(7.0,8*($j+.5)/$m-.5));$k=[int][math]::Floor($p);$h=[math]::Min(7,$k+1);$w=$p-$k;$f[$at+$j]=[float]((1-$w)*$v[1+$k]+$w*$v[1+$h]);$e[$at+$j]=[float]((1-$w)*$v[9+$k]+$w*$v[9+$h])};$at+=$m}
 return @{D=$dur;F=$f;N=$e}
}
