# Study only: packets in today's front and noise combine loops, against the floor their units set.
$ErrorActionPreference='Stop'; Set-Location C:/Dev/Kokoroku-generator-speed; . ./Invoke-HexagonDevelopment.ps1; . ./src/kernels/Kokoro.PlaneCombine.ps1
$RoundedKernels=$true
$sets=@(@('front128 conv',@{Mode='Conv';Channels=128;Groups=3;Group3Shifts=$true}),@('noise128',@{Mode='Residual';Channels=128;Groups=3;Group3Shifts=$true;ZeroResidual=$true}),@('front256 conv',@{Mode='Conv';Channels=256;Groups=3;Group3Shifts=$true}))
foreach($q in $sets){ $a=$q[1]; $steps=@(New-KokoroPlaneCombineSteps @a -PlaneStride 65536 -LabelPrefix x)
  $labels=@(for($i=0;$i -lt $steps.Count;$i++){ if($steps[$i].Op -eq 'label'){ $i } }); $last=$labels[-1]; $end=$last+1; while($end -lt $steps.Count -and $steps[$end].Op -notmatch 'jump|endloop'){ $end++ }
  $loop=$steps[$last..($end-1)]; $g=@(foreach($z in (Group-HexagonPackets $loop)){ $z }); $n=@($g|?{ !([int]$_["Pack"] -gt 0) -and $_.Op -ne "label" }).Count; "PACKETS $($n/4) a row pair"; "$($q[0]): $($steps.Count) steps, inner loop $($loop.Count)"; ($loop | Group-Object {$_.Op} | Sort-Object Count -Descending | % { "$($_.Name)x$($_.Count)" }) -join ' ' }
