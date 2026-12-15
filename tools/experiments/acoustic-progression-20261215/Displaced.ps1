using namespace System.Linq.Expressions
# Scatter one acquired operation into its channel range, retaining the original token order.
function New-DisplacementWorker {
 $module=Import-Module "$PSScriptRoot/../../Kokoro.CaptureKernels.psm1" -PassThru
 & $module {
  $y=[Expression]::Parameter([float[]],'output')
  $table=[Expression]::Parameter([float[]],'table')
  $indices=[Expression]::Parameter([int[]],'indices')
  $offset=[Expression]::Parameter([int],'offset')
  $width=[Expression]::Parameter([int],'width')
  $i=[Expression]::Variable([int],'i');$c=[Expression]::Variable([int],'c')
  $dst=[Expression]::ArrayAccess($y,[Expression]::Add([Expression]::Multiply($i,(New-Int 529)),[Expression]::Add($offset,$c)))
  $src=[Expression]::ArrayIndex($table,[Expression]::Add([Expression]::Multiply([Expression]::ArrayIndex($indices,$i),$width),$c))
  $body=New-For $i (New-Int 0) ([Expression]::ArrayLength($indices)) (New-For $c (New-Int 0) $width ([Expression]::AddAssign($dst,$src)))
  $block=[Expression]::Block([ParameterExpression[]]@($i,$c),[Expression[]]@($body))
  [Expression]::Lambda[Action[float[],float[],int[],int,int]]($block,[ParameterExpression[]]@($y,$table,$indices,$offset,$width)).Compile()
 }
}
function Open-DisplacementScore([string]$Path){
 $r=[IO.BinaryReader]::new([IO.File]::OpenRead($Path))
 $ops=[Collections.Generic.List[object]]::new()
 try{
  $abc=$r.ReadString();$m=$abc.Length;$count=$r.ReadInt32()
  if($m -gt 256 -or !$m -or $count -notin (1..128)){throw 'Invalid score header'}
  for($j=0;$j -lt $count;$j++){
   $first=$r.ReadInt32();$width=$r.ReadInt32();$lag=$r.ReadInt32();$pivot=$r.ReadInt32()
   if($first -lt 0 -or $width -le 0 -or $first+$width -gt 529 -or [math]::Abs($lag) -gt 6 -or [math]::Abs($pivot) -gt 6){throw 'Invalid operation'}
   $mask=$null;$size=$m
   if($r.ReadBoolean()){$mask=$r.ReadBytes($m);$size*=2}
   $values=[float[]]::new($size*$width)
   [Buffer]::BlockCopy($r.ReadBytes(4*$values.Length),0,$values,0,4*$values.Length)
   $ops.Add(@{First=$first;Width=$width;Lag=$lag;Pivot=$pivot;Mask=$mask;Values=$values})
  }
  if($r.BaseStream.Position -ne $r.BaseStream.Length){throw 'Unexpected trailing data'}
 }finally{$r.Dispose()}
 @{Alphabet=$abc;Steps=$ops;Run=(New-DisplacementWorker)}
}
function Get-DisplacedRows($Model,[string]$Sequence,[switch]$AllowUnknown){
 $n=$Sequence.Length;$abc=$Model.Alphabet;$m=$abc.Length
 $ids=[int[]]::new($n+12);$picks=[int[]]::new($n)
 for($i=0;$i -lt $n;$i++){
  $symbol=$abc.IndexOf($Sequence[$i])
  if($symbol -lt 1 -and !$AllowUnknown){throw "Unobserved symbol $($Sequence[$i])"}
  $ids[$i+6]=[math]::Max(0,$symbol)
 }
 $out=[float[]]::new(529*$n)
 foreach($step in $Model.Steps){
  [array]::Copy($ids,6+$step.Lag,$picks,0,$n)
  $mask=$step.Mask
  if($null -ne $mask){
   $at=6+$step.Pivot
   for($i=0;$i -lt $n;$i++){$picks[$i]+=$m*$mask[$ids[$at+$i]]}
  }
  $Model.Run.Invoke($out,$step.Values,$picks,$step.First,$step.Width)
 }
 return ,$out
}
function ConvertFrom-DisplacedRows([float[]]$Rows,[string]$Phones){
 $s='^'+$Phones+'$';$n=$s.Length
 $d=[int[]]::new($n);$x=[float[]]::new(512*$n)
 $f=[Collections.Generic.List[float]]::new();$e=[Collections.Generic.List[float]]::new()
 for($i=0;$i -lt $n;$i++){
  $p=[string]$s[$i];$l=if($i){[string]$s[$i-1]}else{'#'}
  $h=if($i+1 -lt $n){[string]$s[$i+1]}else{'#'}
  $v=[float[]]::new(529);[Array]::Copy($Rows,$i*529,$v,0,529)
  for($k=0;$k -lt 512;$k++){$x[$k*$n+$i]=$v[$k]}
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

function New-DisplacementStream($Model){
 $past=0;$future=0
 foreach($op in $Model.Steps){
  foreach($shift in $op.Lag,$op.Pivot){
   $past=[math]::Max($past,-$shift);$future=[math]::Max($future,$shift)
  }
 }
 @{Model=$Model;Past=$past;Future=$future;History='';Pending='^';Emitted=0;Complete=$false}
}

function Add-DisplacementPhones($State,[string]$Phones,[switch]$End){
 if($State.Complete){throw 'Score stream has ended'}
 if($Phones.Contains('^') -or $Phones.Contains('$')){throw 'Boundary markers are reserved'}
 foreach($ch in $Phones.ToCharArray()){if($State.Model.Alphabet.IndexOf($ch) -lt 1){throw "Unknown phoneme $ch"}}
 $tail=$State.Pending+$Phones
 if($End){$tail+='$'}
 $ready=if($End){$tail.Length}else{[math]::Max(0,$tail.Length-$State.Future)}
 $values=[float[]]::new($ready*529)
 if($ready){
  $window=$State.History+$tail
  $block=Get-DisplacedRows $State.Model $window
  [array]::Copy($block,$State.History.Length*529,$values,0,$values.Length)
  $edge=$State.History.Length+$ready
  $keep=[math]::Min($State.Past,$edge)
  $State.History=$window.Substring($edge-$keep,$keep)
 }
 $start=$State.Emitted
 $State.Pending=$tail.Substring($ready);$State.Complete=$End.IsPresent;$State.Emitted+=$ready
 @{Start=$start;Count=$ready;Values=$values}
}
