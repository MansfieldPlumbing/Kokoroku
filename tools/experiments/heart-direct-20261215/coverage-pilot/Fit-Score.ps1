$ErrorActionPreference='Stop'
. "$PSScriptRoot/source/HeartScore.ps1"
$prior=Open-HeartScore '/mnt/data/phonics-direct/HeartScore.bin'
$train=@(Get-ChildItem "$PSScriptRoot/captures/A*-Stock.json"|Sort-Object Name|ForEach-Object{$s=Get-Content $_.FullName -Raw|ConvertFrom-Json;[ScoreRow]::new(('^'+$s.Phones+'$'),[int[]]$s.Durations,[float[]]$s.F0,[float[]]$s.N)})
$eval=@(Get-ChildItem "$PSScriptRoot/captures/E*-Stock.json"|Sort-Object Name|ForEach-Object{$s=Get-Content $_.FullName -Raw|ConvertFrom-Json;[ScoreRow]::new(('^'+$s.Phones+'$'),[int[]]$s.Durations,[float[]]$s.F0,[float[]]$s.N)})
$model=Fit-Views $train
function Write-Table($wr,$table){$wr.Write([int]$table.Count);foreach($key in $table.Keys){$wr.Write([string]$key);foreach($v in $table[$key]){$wr.Write([double]$v)}}}
$wr=[IO.BinaryWriter]::new([IO.File]::Open("$PSScriptRoot/StockScorePilot.bin",'Create'));try{$wr.Write('HeartScore/1');foreach($c in $prior.Choice){$wr.Write([int]$c.View);$wr.Write([double]$c.Shrink)};Write-Table $wr $model.Base;Write-Table $wr $model.Residual}finally{$wr.Dispose()}
$results=foreach($name in 'Prior','Pilot'){$m=if($name -eq 'Prior'){$prior.Model}else{$model};$r=Measure-Views $m $eval $prior.Choice;[pscustomobject]@{Model=$name;DurationRMSE=$r[0].D;F0RMSE=$r[1].F;NRMSE=$r[2].N;Tokens=$r[0].Tokens;Unknown=$r[0].Unknown}}
$results|Export-Csv "$PSScriptRoot/score-evaluation.csv";$results|Format-Table
