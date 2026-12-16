param([string]$Data="$PSScriptRoot/classroom",[string]$Bank="$PSScriptRoot/Operations.bin",[switch]$Fit)
$ErrorActionPreference='Stop'
function Get-Bearings([string]$phones,$score){
 $s='^'+$phones+'$';$t=0
 if($s.Length -ne $score.D.Length){throw 'token extent'}
 $labels=foreach($i in 0..($s.Length-1)){for($j=0;$j -lt 2*$score.D[$i];$j++){[string]$s[$i]}}
 if($labels.Length -ne $score.F.Length){throw 'clock'}
 for($i=0;$i -lt $s.Length;$i++){
  $n=2*$score.D[$i]
  for($j=0;$j -lt $n;$j++){
   $phase=$t%2;$p=$labels[$t];$pos=[int][math]::Floor(3*($j+.5)/$n)
   $a=if($t -ge 4){$labels[$t-4]}else{'#'}
   $b=if($t+4 -lt $labels.Length){$labels[$t+4]}else{'#'}
   $e=[math]::Round($score.N[$t]/2);$f=[math]::Round($score.F[$t]/40)
   $l=if($i){$s[$i-1]}else{'#'}
   $r=if($i+1 -lt $s.Length){$s[$i+1]}else{'#'}
   ,@("P$phase$p","T$phase$p$pos","L$phase$a","R$phase$b","N$phase$e","F$phase$f","A$phase$l$([math]::Min(3,($j -shr 1)))","B$phase$r$([math]::Min(3,(($n-1-$j) -shr 1)))","C$phase$l$p","D$phase$p$r")
   $t++
  }
 }
}
function New-Field($ops,[string]$phones,$score,[int]$depth=10,$Bearings=$null){
 $keys=if($null -ne $Bearings){$Bearings}else{Get-Bearings $phones $score}
 $m=$keys.Count;$out=[float[]]::new(512*$m)
 for($t=0;$t -lt $m;$t++){
  if(!$ops.ContainsKey($keys[$t][0])){throw "unseen $($keys[$t][0])"}
  for($k=0;$k -lt $depth;$k++){
   $v=$ops[$keys[$t][$k]];if(!$v){continue}
   if($sumKernel){$sumKernel.Invoke($out,$v,$m,$t)}else{for($c=0;$c -lt 512;$c++){$out[$c*$m+$t]+=$v[$c]}}
  }
 }
 return ,$out
}
function Open-Operations($file){
 $ops=[Collections.Generic.Dictionary[string,float[]]]::new([StringComparer]::Ordinal)
 $rd=[IO.BinaryReader]::new([IO.File]::OpenRead($file))
 try{while($rd.BaseStream.Position -lt $rd.BaseStream.Length){
 $key=$rd.ReadString();$v=[float[]]::new(512);[Buffer]::BlockCopy($rd.ReadBytes(2048),0,$v,0,2048);$ops.Add($key,$v)
 }}finally{$rd.Dispose()}
 return ,$ops
}
if($Fit){
 $rows=[Collections.Generic.List[object]]::new()
 foreach($id in 1..48){
  $base="$Data/$id-Fused";$s=Get-Content "$base.json" -Raw|ConvertFrom-Json
  $keys=Get-Bearings $s.Phones @{D=$s.Durations;F=$s.F0;N=$s.N}
  $m=$keys.Count;$x=[float[]]::new(512*$m);$raw=[IO.File]::ReadAllBytes("$base.bin")
  if($raw.Length -ne 2048*$m){throw 'extent'}
  [Buffer]::BlockCopy($raw,0,$x,0,$raw.Length)
  for($t=0;$t -lt $m;$t++){
   $v=[float[]]::new(512)
   for($c=0;$c -lt 512;$c++){$v[$c]=$x[$c*$m+$t]}
   $rows.Add(@{Keys=$keys[$t];V=$v})
  }
 }
 $wr=[IO.BinaryWriter]::new([IO.File]::Open($Bank,'CreateNew'))
 try{
 foreach($k in 0..9){
  $groups=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
  foreach($row in $rows){
   $key=$row.Keys[$k]
   if(!$groups.ContainsKey($key)){$groups.Add($key,[Collections.Generic.List[object]]::new())}
   $groups[$key].Add($row.V)
  }
  foreach($key in $groups.Keys){
   $group=$groups[$key];$v=[float[]]::new(512)
   foreach($z in $group){for($c=0;$c -lt 512;$c++){$v[$c]+=$z[$c]}}
   $den=$group.Count+@(0,3,5,5,8,8,8,8,12,12)[$k]
   for($c=0;$c -lt 512;$c++){$v[$c]/=$den}
   foreach($z in $group){for($c=0;$c -lt 512;$c++){$z[$c]-=$v[$c]}}
   $buf=[byte[]]::new(2048);[Buffer]::BlockCopy($v,0,$buf,0,2048);$wr.Write($key);$wr.Write($buf)
  }
  "$k $($groups.Count)"
 }
 }finally{$wr.Dispose()}
}

