$ErrorActionPreference='Stop'
$here=$PSScriptRoot
$train=@(Get-ChildItem "$here/captures/A*-Stock.json" | Sort-Object Name | ForEach-Object { $_.Name -replace '-Stock.json$','' })
$eval=@(Get-ChildItem "$here/captures/E*-Stock.json" | Sort-Object Name | ForEach-Object { $_.Name -replace '-Stock.json$','' })
$fit=& "$here/source/Operations.Manifest.ps1" -DataDir "$here/captures" -TrainIds $train -Bank "$here/StockPilot.bin" -FitDepth 10 -Fit
$fit|ConvertTo-Json -Depth 6|Set-Content "$here/fit.json"
$fit|Format-List
foreach($depth in 1,6,10){$r=& "$here/source/Operations.Manifest.ps1" -DataDir "$here/captures" -EvalIds $eval -Bank "$here/StockPilot.bin" -EvalDepth $depth -Evaluate;$r|ConvertTo-Json -Depth 5|Set-Content "$here/eval-$depth.json";$r|Format-List}
