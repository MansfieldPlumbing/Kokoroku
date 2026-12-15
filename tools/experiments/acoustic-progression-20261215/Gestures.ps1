function Open-Gestures([string]$Path){
 $r=[IO.BinaryReader]::new([IO.File]::OpenRead($Path))
 $g=[Collections.Generic.Dictionary[string,float[]]]::new([StringComparer]::Ordinal)
 try{
  while($r.BaseStream.Position -lt $r.BaseStream.Length){
   $id=$r.ReadString();$v=[float[]]::new(530)
   [Buffer]::BlockCopy($r.ReadBytes(2120),0,$v,0,2120);$g.Add($id,$v)
  }
 }finally{$r.Dispose()}
 return $g
}

function Get-GestureSpeech($g,[string]$Phones,[switch]$CenterOnly){
 $s='^'+$Phones+'$';$n=$s.Length
 $d=[int[]]::new($n);$x=[float[]]::new(512*$n)
 $f=[Collections.Generic.List[float]]::new();$e=[Collections.Generic.List[float]]::new()
 for($i=0;$i -lt $n;$i++){
  $p=[string]$s[$i];$l=if($i){[string]$s[$i-1]}else{'#'}
  $h=if($i+1 -lt $n){[string]$s[$i+1]}else{'#'}
  if(!$g.ContainsKey($p)){throw "Missing phone $p"}
  $a=$g[$p];$b=$g["<$l$p"]??$a;$c=$g[">$p$h"]??$a;$tr=$g["=$l$p$h"]??$a
  $wl=.9*$b[529]/($b[529]+2);$wr=.9*$c[529]/($c[529]+2)
  $wt=if($tr -eq $null -or [object]::ReferenceEquals($a,$tr)){0}else{$tr[529]/($tr[529]+5)}
  $v=[float[]]::new(529)
  for($k=0;$k -lt 529;$k++){
   $base=$a[$k]
   $v[$k]=(1-$wt)*($base+$wl*($b[$k]-$base)+$wr*($c[$k]-$base))+$wt*$tr[$k]
  }
  for($k=0;$k -lt 512;$k++){
   if($CenterOnly){$x[$k*$n+$i]=$a[$k]}else{$x[$k*$n+$i]=$v[$k]}
  }
  $d[$i]=[math]::Max(1,[int][math]::Round($v[512]))
  for($k=0;$k -lt 2*$d[$i];$k++){
   $bin=[int][math]::Floor(($k+.5)*4/$d[$i])
   $hz=$v[513+$bin];$u=($i+($k+.5)/(2*$d[$i]))/$n
   $contour=222-52*$u
   if($s.Contains('?')){$contour+=95*[math]::Max(0,($u-.68)/.32)}
   if($p -ceq 'ˈ' -or $l -ceq 'ˈ'){$contour+=16}
   if($hz -lt 86){$hz=0}else{$hz=.52*$contour+.48*[math]::Clamp([double]$hz,155,300)}
   $f.Add($hz);$e.Add($v[521+$bin])
  }
 }
 @{D=$d;F=$f.ToArray();N=$e.ToArray();X=$x}
}
