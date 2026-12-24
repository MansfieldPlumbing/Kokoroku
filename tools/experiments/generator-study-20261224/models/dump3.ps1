param([string]$Root,[string]$Out) $ErrorActionPreference='Stop'; [Diagnostics.Process]::GetCurrentProcess().PriorityClass='BelowNormal'; $env:KOKOROKU_ASSETS='C:/Dev/Kokoroku-Heart-release-assets'
. "$Root/Invoke-HexagonDevelopment.ps1"; foreach($k in 'PlaneCombine','AdaInSnakeContinuous','PlaneCombineContinuous'){ . "$Root/src/kernels/Kokoro.$k.ps1" }; $RoundedKernels=$true
$all=[ordered]@{}
foreach($c in 128,256){ $S=if($c -eq 128){65536}else{131072}; foreach($m in 'Conv','Residual'){
  $zero=if($m -ceq 'Residual'){@{ZeroResidual=$true}}else{@{}}
  $all["old-$m-$c"]=Group-HexagonPackets @(New-KokoroPlaneCombineSteps -Mode $m -Channels $c -Groups 3 -Group3Shifts @zero -PlaneStride $S -LabelPrefix a)
  try{ $t=[Diagnostics.Stopwatch]::StartNew(); $all["new-$m-$c"]=New-KokoroPlaneCombineContinuousSteps -Mode $m -Channels $c -Groups 3 -PlaneStride $S -LabelPrefix b; $q=Get-KokoroContinuousCombineProgram -Mode $m -Channels $c -Groups 3; "$m $c interval $($q.Interval) packets $($q.Count) $([int]$t.Elapsed.TotalSeconds) s" } catch { "$m $c $_" } } }
$flat=[ordered]@{}; foreach($k in $all.Keys){ $flat[$k]=@(foreach($q in $all[$k]){ foreach($z in $q){ $z } }) }; $flat | ConvertTo-Json -Depth 6 -Compress | Set-Content $Out
