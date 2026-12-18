#requires -Version 7.7
param([Parameter(Mandatory)][string] $Directory)
$ErrorActionPreference = 'Stop'
$path = (Resolve-Path "$PSScriptRoot/../Kokoroku.ps1").Path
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
    }
    if ($statement -is [Management.Automation.Language.FunctionDefinitionAst] -and
        $statement.Name -cin 'Initialize-HeartConvolutionBindings','Initialize-HeartRenderBindings') {
        foreach ($binding in $statement.Body.EndBlock.Statements) {
            if ($binding -isnot [Management.Automation.Language.AssignmentStatementAst] -or
                $binding.Left -isnot [Management.Automation.Language.VariableExpressionAst] -or
                $binding.Left.VariablePath.UserPath -cnotin $bindings) {
                throw "Unexpected renderer binding in $($statement.Name)."
            }
            $assignments.Add($binding.Extent.Text)
        }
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
$preview = $ast.EndBlock.Statements | Where-Object Name -CEQ Invoke-HeartPreview
if (!$preview) { throw 'Heart preview operation is missing.' }
$console = $console.Replace('# PREVIEW_OPERATION', $preview.Extent.Text)
$console = $console.Replace('PREVIEW_SHA256', $hash)
$null = [Management.Automation.Language.Parser]::ParseInput($console, [ref]$tokens, [ref]$errors)
if ($errors.Count) { throw $errors[0] }
Set-Content -LiteralPath "$Directory/Kokoroku.ps1" -Value $console -Encoding utf8NoBOM
