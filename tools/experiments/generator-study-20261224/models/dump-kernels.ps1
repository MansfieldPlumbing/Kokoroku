param([string]$Root,[string]$Out)
$ErrorActionPreference='Stop'; $t=[Diagnostics.Stopwatch]::StartNew()
. "$Root/Invoke-HexagonDevelopment.ps1"
foreach($k in 'PlaneCombine','AdaInSnakeContinuous','PlaneCombineContinuous'){ if(Test-Path "$Root/src/kernels/Kokoro.$k.ps1"){ . "$Root/src/kernels/Kokoro.$k.ps1" } }
$RoundedKernels=$true
$all=[ordered]@{}
foreach($c in 128,256){ $S=if($c -eq 128){65536}else{131072}
  $all["old-conv-$c"]=Group-HexagonPackets @(New-KokoroPlaneCombineSteps -Mode Conv -Channels $c -Groups 1 -PlaneStride $S -LabelPrefix a)
  $all["old-resid-$c"]=Group-HexagonPackets @(New-KokoroPlaneCombineSteps -Mode Residual -Channels $c -Groups 1 -PlaneStride $S -LabelPrefix a -SeparateResidual)
  if(Get-Command New-KokoroPlaneCombineContinuousSteps -ErrorAction Ignore){
    $all["new-conv-$c"]=New-KokoroPlaneCombineContinuousSteps -Mode Conv -Channels $c -PlaneStride $S -LabelPrefix b
    $all["new-resid-$c"]=New-KokoroPlaneCombineContinuousSteps -Mode Residual -Channels $c -PlaneStride $S -LabelPrefix b }
  $all["fill-$c"]=New-KokoroAdaInSnakeContinuousSteps -Channels $c -LabelPrefix c
  $all["fillmirror-$c"]=New-KokoroAdaInSnakeContinuousSteps -Channels $c -LabelPrefix c -MirrorDelta (-65536)
  if((Get-Command New-KokoroAdaInSnakeContinuousSteps).Parameters.ContainsKey('NextLabel')){
   $all["fillnext-$c"]=New-KokoroAdaInSnakeContinuousSteps -Channels $c -LabelPrefix c -NextLabel nx
   $all["fillmirrornext-$c"]=New-KokoroAdaInSnakeContinuousSteps -Channels $c -LabelPrefix c -NextLabel nx -MirrorDelta (-65536) } }
$flat=[ordered]@{}; foreach($k in $all.Keys){ $flat[$k]=@(foreach($q in $all[$k]){ foreach($z in $q){ $z } }) }
$flat | ConvertTo-Json -Depth 6 -Compress | Set-Content $Out
"$([int]$t.Elapsed.TotalSeconds) s"; foreach($k in $flat.Keys){ "$k $($flat[$k].Count) steps" }
