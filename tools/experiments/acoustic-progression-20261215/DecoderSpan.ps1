# Use the real continuing score on both sides of each processing boundary.
# This stage consumes supplied controls, it does not infer any silence or terminal symbols.
function Invoke-DecoderSpan($Score,[float[]]$Style,[int]$Start,[int]$Stop){
 $frames=$Stop-$Start
 $x=[float[]]::new(512*$frames);$f=[float[]]::new($frames*2);$e=[float[]]::new($frames*2)
 [array]::Copy($Score.F,2*$Start,$f,0,$f.Length)
 [array]::Copy($Score.N,2*$Start,$e,0,$e.Length)
 $pos=0
 for($i=0;$i -lt $Score.D.Length;$i++){
  $next=$pos+$Score.D[$i]
  if($next -gt $Start -and $pos -lt $Stop){
   $a=[math]::Max($Start,$pos);$b=[math]::Min($Stop,$next)
   for($c=0;$c -lt 512;$c++){[Array]::Fill[float]($x,$Score.X[$c*$Score.D.Length+$i],$c*$frames+$a-$Start,$b-$a)}
  }
  $pos=$next
  if($pos -ge $Stop){break}
 }
 $v=Invoke-OfflineDecoder $x $f $e $Style -TokenDurations ([int[]]@($frames))
 return ,$v.Features
}
function Invoke-BoundedDecoder($Score,[float[]]$Style,[int]$Core,[int]$Past,[int]$Future,[scriptblock]$Emit){
 $frames=[int]($Score.F.Length/2)
 for($at=0;$at -lt $frames;$at+=$Core){
  $lo=[math]::Max(0,$at-$Past);$end=[math]::Min($frames,$at+$Core)
  $hi=[math]::Min($frames,$end+$Future)
  $v=Invoke-DecoderSpan $Score $Style $lo $hi
  & $Emit $v (2*($hi-$lo)) (2*($at-$lo)) (2*$at) (2*($end-$at))
 }
}
