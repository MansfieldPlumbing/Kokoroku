#requires -Version 7.7
<#
.SYNOPSIS
    Investigates N as a trajectory through Operations-q8.bin quantized bins
    across WordMedial, WordFinal, ClauseFinal, and UtteranceFinal nasal contexts.
#>
param(
    [Parameter(Mandatory)][string] $IndexedRoot,
    [Parameter(Mandatory)][string] $CompiledAssembly,
    [Parameter(Mandatory)][string] $InputRepository,
    [string] $OutputCsv = (Join-Path $PSScriptRoot 'n-trajectory-receipt.csv'),
    [string] $WorkDir = (Join-Path $PSScriptRoot '../../build/n-trajectory')
)
$ErrorActionPreference = 'Stop'
[void][IO.Directory]::CreateDirectory($WorkDir)

. (Join-Path $PSScriptRoot '../../tools/Invoke-KokoroPrecomputedDecoder.ps1') `
    -Mode Library `
    -InputRepository $InputRepository `
    -OutputDirectory (Join-Path $WorkDir '_lib') `
    -CompiledAssembly $CompiledAssembly `
    -Seed 17
. (Join-Path $IndexedRoot 'faculty/Open-FastHeartFrontend.ps1') -heartRoot $IndexedRoot

function Get-NQuantizedBin([float]$val) {
    $r = [Math]::Round([double]$val / 2.0)
    if ($r -eq 0.0 -and [BitConverter]::DoubleToInt64Bits($r) -lt 0) { return '-0' }
    return [string]([int]$r)
}

function Get-NasalBoundaryContext([char[]]$chars, [int]$idx) {
    $n = $chars.Length
    if ($idx + 1 -ge $n) { return 'UtteranceFinal' }
    $c1 = $chars[$idx + 1]
    $c2 = if ($idx + 2 -lt $n) { $chars[$idx + 2] } else { [char]'$' }
    if ($c1 -cin '.','!','?','$') { return 'UtteranceFinal' }
    if ($c1 -cin ',',';',':','—') { return 'ClauseFinal' }
    if ($c1 -eq ' ') {
        if ($c2 -cin '.','!','?','$') { return 'UtteranceFinal' }
        if ($c2 -cin ',',';',':','—') { return 'ClauseFinal' }
        return 'WordFinal'
    }
    return 'WordMedial'
}

$corpus = @(
    'Come home, then rest.',
    'One man, two women.',
    'In time, we learn.',
    'On the green, we sat.',
    'Some calm song.',
    'Bring him in.',
    'The warm pan fell.',
    'Ten men ran home.',
    'We can spin yarn.',
    'A fine moon shone.'
)

$rows = [Collections.Generic.List[object]]::new()
foreach ($text in $corpus) {
    $res = $heartPronounce.Invoke($text)
    if (-not $res.Complete -or -not $res.KokoroPhones) { throw "OOV: $text" }
    $phones = [string]$res.KokoroPhones
    $sp = Invoke-OfflineSpeech -Phonemes $phones -Voice 'af_heart' -Speed 1.0
    $proc = Invoke-FastHeartScore $heartScoreBank $phones
    $chars = ('^' + $phones + '$').ToCharArray()

    $tTick = 0; $pTick = 0
    for ($i = 0; $i -lt $chars.Length; $i++) {
        $td = $sp.Durations[$i]; $pd = $proc.D[$i]
        if ($chars[$i] -cin 'm','n','ŋ') {
            $ctx = Get-NasalBoundaryContext $chars $i
            $tEnd = $tTick + 2 * $td - 1
            $pEnd = $pTick + 2 * $pd - 1
            $tBins = @($tTick..$tEnd | ForEach-Object { Get-NQuantizedBin $sp.N[$_] })
            $pBins = @($pTick..$pEnd | ForEach-Object { Get-NQuantizedBin $proc.N[$_] })
            $rows.Add([pscustomobject]@{
                Text = $text
                Token = [string]$chars[$i]
                Context = $ctx
                TeachDur = $td
                ProcDur = $pd
                TeachNStart = [Math]::Round($sp.N[$tTick], 2)
                TeachNEnd = [Math]::Round($sp.N[$tEnd], 2)
                ProcNStart = [Math]::Round($proc.N[$pTick], 2)
                ProcNEnd = [Math]::Round($proc.N[$pEnd], 2)
                TeachBins = ($tBins -join '>')
                ProcBins = ($pBins -join '>')
                TeachDroppedNeg = ($sp.N[$tEnd] -lt 0.0)
                ProcDroppedNeg = ($proc.N[$pEnd] -lt 0.0)
            })
        }
        $tTick += 2 * $td
        $pTick += 2 * $pd
    }
}

$rows | Export-Csv -LiteralPath $OutputCsv

$summary = $rows | Group-Object Context | ForEach-Object {
    $g = $_.Group
    [pscustomobject]@{
        Context = $_.Name
        Count = $g.Count
        MeanTeachDur = [Math]::Round(($g | Measure-Object TeachDur -Average).Average, 2)
        MeanProcDur = [Math]::Round(($g | Measure-Object ProcDur -Average).Average, 2)
        MeanTeachNStart = [Math]::Round(($g | Measure-Object TeachNStart -Average).Average, 2)
        MeanTeachNEnd = [Math]::Round(($g | Measure-Object TeachNEnd -Average).Average, 2)
        MeanProcNStart = [Math]::Round(($g | Measure-Object ProcNStart -Average).Average, 2)
        MeanProcNEnd = [Math]::Round(($g | Measure-Object ProcNEnd -Average).Average, 2)
        TeachNegFrac = [Math]::Round((@($g | Where-Object TeachDroppedNeg).Count / $g.Count), 2)
        ProcNegFrac = [Math]::Round((@($g | Where-Object ProcDroppedNeg).Count / $g.Count), 2)
    }
}
$summary | Format-Table -AutoSize
