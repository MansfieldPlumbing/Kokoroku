#requires -Version 7.7
param([Parameter(Mandatory)][string] $Directory)
$ErrorActionPreference = 'Stop'
$path = (Resolve-Path "$PSScriptRoot/../tools/Invoke-KokoroPrecomputedDecoder.ps1").Path
$tokens = $null
$errors = $null
$ast = [Management.Automation.Language.Parser]::ParseFile($path, [ref]$tokens, [ref]$errors)
if ($errors.Count) { throw $errors[0] }

# Include only the CPU generator's library operations and their typed bindings.
$names = @(
    'OfflineLevelRecord','OfflineLevelContext','Test-OfflineNode','Get-OfflineConvolution',
    'Invoke-OfflineConv','Get-OfflineSiteTokenFrames','Invoke-OfflineAdaIn','Invoke-OfflineSnake',
    'Invoke-OfflineGeneratorBlock','Invoke-OfflineGenerator','New-OfflineDraws','Write-OfflineWave'
)
$bindings = @(
    'workerType','mathType','directConvolution','adaInWorkerType','snakeWorkerType',
    'frameIndices','packInputs','activeIndices','foldWeights','adaIn','leaky','residual',
    'snake','average3','reflectLeft','draws','harmonic','stft','inverseStft',
    'compare','sourceExtra','measureLevels','scaleFrames','applyLevels','measureCumulative',
    'applyPointLevels','momentPolicyType'
)
$declarations = [Collections.Generic.List[string]]::new()
$assignments = [Collections.Generic.List[string]]::new()
foreach ($statement in $ast.EndBlock.Statements) {
    if ($statement -is [Management.Automation.Language.TypeDefinitionAst] -or
        $statement -is [Management.Automation.Language.FunctionDefinitionAst]) {
        if ($statement.Name -cin $names) { $declarations.Add($statement.Extent.Text) }
    } elseif ($statement -is [Management.Automation.Language.AssignmentStatementAst] -and
        $statement.Left -is [Management.Automation.Language.VariableExpressionAst] -and
        $statement.Left.VariablePath.UserPath -cin $bindings) {
        $assignments.Add($statement.Extent.Text)
    }
}
if ($declarations.Count -ne $names.Count -or $assignments.Count -ne $bindings.Count) {
    throw "Renderer declarations changed. Review $($declarations.Count) declarations and $($assignments.Count) bindings."
}
$frontend = Get-Content "$PSScriptRoot/../Kokoroku.ps1" -Raw
$kernelStart = $frontend.IndexOf('# FP32 Heart field, FSP1.', [StringComparison]::Ordinal)
if ($kernelStart -lt 0) { throw 'Student kernel boundary is missing.' }
$declarations.Add($frontend.Substring(0, $kernelStart))
$hash = (Get-FileHash "$Directory/Kokoroku.dll").Hash
$console = Get-Content "$PSScriptRoot/HeartConsole.ps1" -Raw
$console = $console.Replace('# PREVIEW_DECLARATIONS', ($declarations -join [Environment]::NewLine))
$console = $console.Replace('# PREVIEW_BINDINGS', ($assignments -join [Environment]::NewLine))
$console = $console.Replace('PREVIEW_SHA256', $hash)
$null = [Management.Automation.Language.Parser]::ParseInput($console, [ref]$tokens, [ref]$errors)
if ($errors.Count) { throw $errors[0] }
Set-Content -LiteralPath "$Directory/Kokoroku.ps1" -Value $console -Encoding utf8NoBOM
