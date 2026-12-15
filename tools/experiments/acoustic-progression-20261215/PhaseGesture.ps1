# PowerShell 7.7, experimental signed correction on paired 80 Hz frames.
# Mutates only the specified interval in the caller-owned [512,ticks] array.
function Add-PhaseGesture {
 param([float[]]$Values,[int]$Ticks,[int]$Start,[int]$Count,[byte[]]$Code)
 if($Ticks -le 0 -or $Values.Length -ne 512*$Ticks -or $Code.Length -ne 1028 -or
    $Start -lt 0 -or $Count -le 0 -or $Start+$Count -gt $Ticks -or ($Start%2) -or ($Count%2)){
  throw 'Invalid paired gesture extent'
 }
 $step=[BitConverter]::ToSingle($Code,0)
 if(![float]::IsFinite($step) -or $step -le 0){throw 'Invalid scale'}
 for($c=0;$c -lt 512;$c++){
  $even=$step*([int]$Code[4+2*$c]-128)
  $odd=$step*([int]$Code[5+2*$c]-128)
  $base=$c*$Ticks+$Start
  for($t=0;$t -lt $Count;$t+=2){
   $Values[$base+$t]+=$even
   $Values[$base+$t+1]+=$odd
  }
 }
}
function Add-HeartEnding {
 param([float[]]$Values,[string]$Phones,[int[]]$Durations,[byte[]]$Code)
 if($Phones -cnotmatch 'An [?.]$'){return $false}
 if($Durations.Count -ne $Phones.Length+2){throw 'Token alignment'}
 $ticks=0
 foreach($frames in $Durations){if($frames -lt 1){throw 'Invalid duration'};$ticks+=2*$frames}
 $len=2*$Durations[-4]
 $first=$ticks-$len-2*($Durations[-3]+$Durations[-2]+$Durations[-1])
 Add-PhaseGesture $Values $ticks $first $len $Code
 return $true
}
