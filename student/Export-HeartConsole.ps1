#requires -Version 7.7
param(
    [Parameter(Mandatory)][string] $Directory,
    # Adds the -Timing and -Silence choices. The package must hold the timing candidate.
    [switch] $TimingCandidate,
    # Adds the -Pronunciation choice. The package must hold the pronunciation candidate.
    [switch] $PronunciationCandidate,
    # Adds -Voice Baseline: readings, phrase timing, steady pitch and the split field together. Needs both candidates.
    [switch] $BaselineCandidate
)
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
# The help, the entry parameters and everything after the library belong to the whole script, not to the launcher.
$first = $frontend.IndexOf('function New-HeartGeneratorInput', [StringComparison]::Ordinal)
$declarations.Add($frontend.Substring($first, $kernelStart - $first))
$hash = (Get-FileHash "$Directory/Kokoroku.dll").Hash
$console = Get-Content "$PSScriptRoot/HeartConsole.ps1" -Raw
$console = $console.Replace('# PREVIEW_DECLARATIONS', ($declarations -join [Environment]::NewLine))
$console = $console.Replace('# PREVIEW_BINDINGS', ($assignments -join [Environment]::NewLine))
$preview = $ast.EndBlock.Statements | Where-Object Name -CEQ Invoke-HeartPreview
if (!$preview) { throw 'Heart preview operation is missing.' }
$console = $console.Replace('# PREVIEW_OPERATION', $preview.Extent.Text)
$console = $console.Replace('PREVIEW_SHA256', $hash)
$edits = @()
if ($TimingCandidate) {
    $from = $frontend.IndexOf('# BEGIN TIMING CANDIDATE', [StringComparison]::Ordinal)
    $to = $frontend.IndexOf('# Timing kernel.', [StringComparison]::Ordinal)
    if ($from -lt 0 -or $to -lt $from) { throw 'Timing candidate boundary is missing.' }
    $edits += @(
        @('    [switch] $PreviewProcess', "    # Shipping is the released clock. Context, Composition and Compact are timing candidates.`n    [ValidateSet('Shipping', 'Context', 'Composition', 'Compact')][string] `$Timing = 'Shipping',`n    # Also write the candidate's stated silence into N.`n    [switch] `$Silence,`n    [switch] `$PreviewProcess"),
        @('    if ($Text) { $arguments', "    `$arguments += @('-Timing', `$Timing)`n    if (`$Silence) { `$arguments += '-Silence' }`n    if (`$Text) { `$arguments"),
        @('$packagePath = Join-Path', ($frontend.Substring($from, $to - $from).ReplaceLineEndings("`n") + '$packagePath = Join-Path')),
        @('$assembly = [Reflection.Assembly]::Load((Read-HeartResource $package ''Kokoro.OfflineRender.dll''))', "if (`$Silence -and `$Timing -ceq 'Shipping') { throw 'Silence needs the timing candidate.' }`nif (`$Timing -cne 'Shipping') {`n    `$timingKernel = [Reflection.Assembly]::Load((Read-HeartResource `$package 'StudentTiming.dll')).GetType('StudentTiming', `$true)`n    `$timingTable = Read-StudentTimingTable (Read-HeartResource `$package `"Timing`$Timing`")`n}`n`$assembly = [Reflection.Assembly]::Load((Read-HeartResource `$package 'Kokoro.OfflineRender.dll'))"),
        @('    $prediction = ConvertTo-StudentHeartInput $previewKernel $previewModel $previewFrontend $Sentence -VoiceStyle $VoiceStyle', "    if (`$Timing -ceq 'Shipping') { `$prediction = ConvertTo-StudentHeartInput `$previewKernel `$previewModel `$previewFrontend `$Sentence -VoiceStyle `$VoiceStyle }`n    else { `$prediction = Invoke-StudentTimingCandidate `$previewKernel `$timingKernel `$previewModel `$timingTable `$previewFrontend `$Sentence -VoiceStyle `$VoiceStyle -Silence:`$Silence }")
    )
}
if ($PronunciationCandidate) {
    $from = $frontend.IndexOf('# BEGIN PRONUNCIATION CANDIDATE', [StringComparison]::Ordinal)
    $to = $frontend.IndexOf('# END PRONUNCIATION CANDIDATE', [StringComparison]::Ordinal)
    if ($from -lt 0 -or $to -lt $from) { throw 'Pronunciation candidate boundary is missing.' }
    $edits += @(
        @('    [switch] $PreviewProcess', "    # Shipping is the released phonemizer. Readings lets retained readings replace its choice.`n    [ValidateSet('Shipping', 'Readings')][string] `$Pronunciation = 'Shipping',`n    [switch] `$PreviewProcess"),
        @('    if ($Text) { $arguments', "    `$arguments += @('-Pronunciation', `$Pronunciation)`n    if (`$Text) { `$arguments"),
        @('$packagePath = Join-Path', ($frontend.Substring($from, $to - $from).ReplaceLineEndings("`n") + '$packagePath = Join-Path')),
        @('$previewFrontend = Open-StudentPronunciation $package', "`$previewFrontend = Open-StudentPronunciation `$package`nif (`$Pronunciation -ceq 'Readings') { `$previewFrontend = Open-StudentReadings `$previewFrontend (Read-StudentReadings ([Text.Encoding]::UTF8.GetString((Read-HeartResource `$package 'HeartReadings.tsv')))) }")
    )
}
if ($BaselineCandidate) {
    if (!$TimingCandidate -or !$PronunciationCandidate) { throw 'The baseline voice needs the timing and pronunciation candidates.' }
    $edits += @(
        @('    [switch] $PreviewProcess', "    # Shipping is the released voice. Baseline joins the pronunciation, timing, pitch and field made since.`n    [ValidateSet('Shipping', 'Baseline')][string] `$Voice = 'Shipping',`n    [switch] `$PreviewProcess"),
        @('    if ($Text) { $arguments', "    `$arguments += @('-Voice', `$Voice)`n    if (`$Text) { `$arguments"),
        @('$packagePath = Join-Path', "if (`$Voice -ceq 'Baseline') { `$Pronunciation = 'Readings'; `$Timing = 'Context' }`n`$packagePath = Join-Path"),
        @('if ($Silence -and $Timing', "if (`$Voice -ceq 'Baseline') { `$fieldSplit = Open-StudentFieldSplit ([Reflection.Assembly]::Load((Read-HeartResource `$package 'StudentFieldSplit.dll')).GetType('StudentFieldSplit', `$true)) `$previewModel }`nif (`$Silence -and `$Timing"),
        @('$previewFrontend $Sentence -VoiceStyle $VoiceStyle -Silence:$Silence', '$previewFrontend $Sentence -VoiceStyle $VoiceStyle -Silence:$Silence -Split $fieldSplit')
    )
}
foreach ($edit in $edits) {
    $at = $console.IndexOf($edit[0], [StringComparison]::Ordinal)
    if ($at -lt 0 -or $console.IndexOf($edit[0], $at + 1, [StringComparison]::Ordinal) -ge 0) { throw "Launcher anchor changed: $($edit[0])" }
    $console = $console.Remove($at, $edit[0].Length).Insert($at, $edit[1])
}
$null = [Management.Automation.Language.Parser]::ParseInput($console, [ref]$tokens, [ref]$errors)
if ($errors.Count) { throw $errors[0] }
Set-Content -LiteralPath "$Directory/Kokoroku.ps1" -Value $console -Encoding utf8NoBOM
