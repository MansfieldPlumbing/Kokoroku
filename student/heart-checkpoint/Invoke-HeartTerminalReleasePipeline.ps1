using module ./HeartTerminalRelease.psm1
using module ../StudentAcousticObserver.psm1
#requires -Version 7.7
<#
.SYNOPSIS
    Strict 3-way split (Acquisition -> Policy Selection -> Fresh Evaluation) for
    coupled utterance-final nasal release and duration shrinkage.
#>
param(
    [Parameter(Mandatory)][string] $IndexedRoot,
    [string] $BridgeRoot = '',
    [Parameter(Mandatory)][string] $CompiledAssembly,
    [Parameter(Mandatory)][string] $InputRepository,
    [string] $ReceiptDir = $PSScriptRoot,
    [string] $WorkDir = (Join-Path $PSScriptRoot '../../build/terminal-release-pipeline')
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
. (Join-Path $IndexedRoot 'faculty/Open-FastHeartPacked.ps1')
. (Join-Path $IndexedRoot 'faculty/Prosody.ps1')

# Ensure Convert-HeartScoreToField is available
function Convert-ScoreToFieldLocal([string]$Phones, [int[]]$Durations, [float[]]$F0, [float[]]$N) {
    $missing = [Collections.Generic.List[string]]::new()
    $field = $heartFieldKernel.Invoke(('^' + $Phones + '$').ToCharArray(), $Durations, $F0, $N, $heartIndexedPrimary, $heartIndexedCoverage, $missing)
    return ,$field
}

function Resample-PerTokenLocal([float[]]$src, [int[]]$srcDur, [int[]]$dstDur) {
    $tokens = $srcDur.Length
    $sStart = [int[]]::new($tokens + 1); $dStart = [int[]]::new($tokens + 1)
    for ($i = 0; $i -lt $tokens; $i++) {
        $sStart[$i+1] = $sStart[$i] + 2 * $srcDur[$i]
        $dStart[$i+1] = $dStart[$i] + 2 * $dstDur[$i]
    }
    $dst = [float[]]::new($dStart[$tokens])
    for ($i = 0; $i -lt $tokens; $i++) {
        $old = 2 * $srcDur[$i]; $len = 2 * $dstDur[$i]
        for ($j = 0; $j -lt $len; $j++) {
            if ($len -eq $old) { $dst[$dStart[$i] + $j] = $src[$sStart[$i] + $j] }
            else {
                $x = ($j + 0.5) * $old / $len - 0.5
                $x = [Math]::Max(0.0, [Math]::Min($old - 1.0, $x))
                $k0 = [int][Math]::Floor($x); $k1 = [Math]::Min($old - 1, $k0 + 1); $w = $x - $k0
                $dst[$dStart[$i] + $j] = [float]((1.0 - $w) * $src[$s0 + $k0] + $w * $src[$s0 + $k1])
            }
        }
    }
    return ,$dst
}

# Fix s0 scope in Resample-PerTokenLocal:
function Resample-PerTokenClean([float[]]$src, [int[]]$srcDur, [int[]]$dstDur) {
    $tokens = $srcDur.Length
    $sStart = [int[]]::new($tokens + 1); $dStart = [int[]]::new($tokens + 1)
    for ($i = 0; $i -lt $tokens; $i++) {
        $sStart[$i+1] = $sStart[$i] + 2 * $srcDur[$i]
        $dStart[$i+1] = $dStart[$i] + 2 * $dstDur[$i]
    }
    $dst = [float[]]::new($dStart[$tokens])
    for ($i = 0; $i -lt $tokens; $i++) {
        $old = 2 * $srcDur[$i]; $len = 2 * $dstDur[$i]
        $s0 = $sStart[$i]; $d0 = $dStart[$i]
        for ($j = 0; $j -lt $len; $j++) {
            if ($len -eq $old) { $dst[$d0 + $j] = $src[$s0 + $j] }
            else {
                $x = ($j + 0.5) * $old / $len - 0.5
                $x = [Math]::Max(0.0, [Math]::Min($old - 1.0, $x))
                $k0 = [int][Math]::Floor($x); $k1 = [Math]::Min($old - 1, $k0 + 1); $w = $x - $k0
                $dst[$d0 + $j] = [float]((1.0 - $w) * $src[$s0 + $k0] + $w * $src[$s0 + $k1])
            }
        }
    }
    return ,$dst
}

function Sample-8Knots([float[]]$arr, [int]$startTick, [int]$durUnits) {
    $m = 2 * $durUnits
    $out = [double[]]::new(8)
    for ($k = 0; $k -lt 8; $k++) {
        $pos = [Math]::Max(0.0, [Math]::Min($m - 1.0, ($k + 0.5) * $m / 8.0 - 0.5))
        $i0 = [int][Math]::Floor($pos); $i1 = [Math]::Min($m - 1, $i0 + 1); $w = $pos - $i0
        $out[$k] = (1.0 - $w) * $arr[$startTick + $i0] + $w * $arr[$startTick + $i1]
    }
    return ,$out
}

# ==============================================================================
# SPLIT A: Acquisition Corpus (8 utterances, disjoint from Split B & Split C)
# ==============================================================================
$splitATexts = @(
    'Some calm song.',
    'Bring him in.',
    'Ten men ran home.',
    'We can spin yarn.',
    'A fine moon shone.',
    'In time, we learn.',
    'She sells sea shells.',
    'Cap tap pat.'
)

$acqRecords = [Collections.Generic.List[object]]::new()
$sumDur = 0.0; $sumHoldFrac = 0.0; $sumKnots = [double[]]::new(8); $nCount = 0
foreach ($text in $splitATexts) {
    $res = $heartPronounce.Invoke($text)
    if (-not $res.Complete -or -not $res.KokoroPhones) { continue }
    $phones = [string]$res.KokoroPhones
    $sp = Invoke-OfflineSpeech -Phonemes $phones -Voice 'af_heart' -Speed 1.0
    $targets = Find-HeartUtteranceFinalNasals -Phones $phones
    $tick = 0
    for ($i = 0; $i -lt $sp.Durations.Length; $i++) {
        $td = $sp.Durations[$i]
        if ($i -in $targets) {
            $knots = Sample-8Knots $sp.N $tick $td
            $f0Slice = $sp.F0[$tick..($tick + 2 * $td - 1)]
            $voicedTicks = @($f0Slice | Where-Object { $_ -gt 10.0 }).Count
            $holdFrac = $voicedTicks / [double](2 * $td)
            $sumDur += $td; $sumHoldFrac += $holdFrac; $nCount++
            for ($k = 0; $k -lt 8; $k++) { $sumKnots[$k] += $knots[$k] }
            $acqRecords.Add([pscustomobject]@{
                Split = 'SplitA_Acquisition'
                Text = $text
                Phones = $phones
                TokenIndex = $i
                TeacherDurUnits = $td
                VoicedHoldFrac = [Math]::Round($holdFrac, 3)
                Knots = (($knots | ForEach-Object { [Math]::Round($_, 3) }) -join ',')
            })
        }
        $tick += 2 * $td
    }
}

$meanDur = [int][Math]::Round($sumDur / $nCount)
$meanHoldFrac = [Math]::Round($sumHoldFrac / $nCount, 4)
$meanKnots = [double[]]::new(8)
for ($k = 0; $k -lt 8; $k++) { $meanKnots[$k] = [Math]::Round($sumKnots[$k] / $nCount, 4) }
$supportedBins = Test-HeartNBinSupport -NKnots $meanKnots -FieldBank $heartFieldBank

$acquiredPolicy = [HeartTerminalReleasePolicy]@{
    Name = 'AcquiredTerminalNasalRelease/SplitA'
    TargetDurationUnits = $meanDur
    VoicedHoldFraction = $meanHoldFrac
    NKnots = $meanKnots
    UnvoicedF0Value = -1.0
    SupportedNBins = $supportedBins
}

$acqRecords | Export-Csv (Join-Path $ReceiptDir 'split-a-acquisition-receipt.csv')
Write-Host "Split A Acquired Policy: TargetDur=$meanDur units, HoldFrac=$meanHoldFrac, SupportedNBins=[$($supportedBins -join ',')]"
Write-Host "Split A Acquired NKnots: $($meanKnots -join ', ')"

# ==============================================================================
# SPLIT B: Policy Selection Corpus (6 disjoint utterances)
# ==============================================================================
$splitBTexts = @(
    'Come home.',
    'One man ran.',
    'She has five cats.',
    'The warm pan fell.',
    'Stop that cab.',
    'Four more doors.'
)
$durCandidates = @(
    @{ Name='Baseline_LR2_T5n3'; LrDen=2.0; TDen=5.0;  TMinN=3 }
    @{ Name='Stronger_LR8_T15n8'; LrDen=8.0; TDen=15.0; TMinN=8 }
    @{ Name='NoTrigram_LR8'; LrDen=8.0; TDen=1.0; TMinN=999 }
)
$splitBCaptures = foreach ($text in $splitBTexts) {
    $res = $heartPronounce.Invoke($text)
    $phones = [string]$res.KokoroPhones
    $sp = Invoke-OfflineSpeech -Phonemes $phones -Voice 'af_heart' -Speed 1.0
    [pscustomobject]@{ Text=$text; Phones=$phones; TeachDurations=[int[]]$sp.Durations }
}
$splitBResults = foreach ($cand in $durCandidates) {
    $sse = 0.0; $cnt = 0
    foreach ($cap in $splitBCaptures) {
        $predD = Get-HeartDurationShrinkage -Model $heartScoreBank.Model -Phones $cap.Phones -LrDen $cand.LrDen -TDen $cand.TDen -TMinN $cand.TMinN
        for ($i = 1; $i -lt $predD.Length - 1; $i++) {
            $err = $predD[$i] - $cap.TeachDurations[$i]
            $sse += $err * $err; $cnt++
        }
    }
    [pscustomobject]@{ Split='SplitB_PolicySelection'; Policy=$cand.Name; Tokens=$cnt; DurationRmse=[Math]::Round([Math]::Sqrt($sse/$cnt), 4) }
}
$splitBResults | Export-Csv (Join-Path $ReceiptDir 'split-b-policy-receipt.csv')
$bestDurPolicy = $splitBResults | Sort-Object DurationRmse | Select-Object -First 1
Write-Host "Split B Selected Duration Policy: $($bestDurPolicy.Policy) (RMSE=$($bestDurPolicy.DurationRmse))"
$frozenLrDen = if ($bestDurPolicy.Policy -eq 'Baseline_LR2_T5n3') { 2.0 } else { 8.0 }
$frozenTDen  = if ($bestDurPolicy.Policy -eq 'Stronger_LR8_T15n8') { 15.0 } else { 1.0 }
$frozenTMinN = if ($bestDurPolicy.Policy -eq 'Stronger_LR8_T15n8') { 8 } elseif ($bestDurPolicy.Policy -eq 'NoTrigram_LR8') { 999 } else { 3 }

# ==============================================================================
# SPLIT C: Fresh Held-Out Evaluation Corpus + Separate "We need more time."
# ==============================================================================
$splitCCases = @(
    @{ Group='TargetCase';       Text='We need more time.';         ExpectTailSib=$false }
    @{ Group='UtteranceNasal';   Text='I can see the moon.';        ExpectTailSib=$false }
    @{ Group='UtteranceNasal';   Text='Bring the warm pan.';        ExpectTailSib=$false }
    @{ Group='UtteranceNasal';   Text='She came home.';             ExpectTailSib=$false }
    @{ Group='UtteranceNasal';   Text='They will win.';             ExpectTailSib=$false }
    @{ Group='ClauseContrast';   Text='In the green room, wait.';   ExpectTailSib=$false }
    @{ Group='PunctContrast';    Text='Did he come home?';          ExpectTailSib=$false }
    @{ Group='PunctContrast';    Text='Run home!';                  ExpectTailSib=$false }
    @{ Group='LegitSibilant';    Text='Please pass the keys.';      ExpectTailSib=$true  }
    @{ Group='LegitSibilant';    Text='The bus stops soon.';        ExpectTailSib=$false }
    @{ Group='LegitSibilant';    Text='Four dark cars.';            ExpectTailSib=$true  }
)

$evalRows = [Collections.Generic.List[object]]::new()
$durTokenRows = [Collections.Generic.List[object]]::new()

foreach ($case in $splitCCases) {
    $proc = Get-FastHeartGeneratorInput $case.Text
    $sp = Invoke-OfflineSpeech -Phonemes $proc.Phones -Voice 'af_heart' -Speed 1.0
    $dBase = [int[]]$proc.Durations
    $dLearn = Get-HeartDurationShrinkage -Model $heartScoreBank.Model -Phones $proc.Phones -LrDen $frozenLrDen -TDen $frozenTDen -TMinN $frozenTMinN
    $dTeach = [int[]]$sp.Durations

    # Record per-token durations
    $chars = ('^' + $proc.Phones + '$').ToCharArray()
    for ($i = 1; $i -lt $chars.Length - 1; $i++) {
        $durTokenRows.Add([pscustomobject]@{
            Group = $case.Group; Text = $case.Text; TokenIdx = $i; Phone = [string]$chars[$i]
            BaselineDur = $dBase[$i]; LearnedDur = $dLearn[$i]; TeacherDur = $dTeach[$i]
        })
    }

    $f0Learn = Resample-PerTokenClean $proc.F0 $dBase $dLearn
    $nLearn  = Resample-PerTokenClean $proc.N  $dBase $dLearn

    $relOnly  = Invoke-HeartTerminalReleaseProjection -Phones $proc.Phones -BaseDurations $dBase  -BaseF0 $proc.F0  -BaseN $proc.N  -Policy $acquiredPolicy -ExtendDuration
    $combined = Invoke-HeartTerminalReleaseProjection -Phones $proc.Phones -BaseDurations $dLearn -BaseF0 $f0Learn  -BaseN $nLearn  -Policy $acquiredPolicy -ExtendDuration

    $conds = @(
        @{ Cond='1_Baseline';          D=$dBase;             F0=$proc.F0;     N=$proc.N;     Field=$proc.Field; Pcm=$null }
        @{ Cond='2_LearnedDurOnly';    D=$dLearn;            F0=$f0Learn;     N=$nLearn;     Field=$null;       Pcm=$null }
        @{ Cond='3_LearnedReleaseOnly';D=$relOnly.Durations; F0=$relOnly.F0;  N=$relOnly.N;  Field=$null;       Pcm=$null }
        @{ Cond='4_CombinedLearned';   D=$combined.Durations;F0=$combined.F0; N=$combined.N; Field=$null;       Pcm=$null }
        @{ Cond='5_TeacherOracle';     D=$dTeach;            F0=$sp.F0;       N=$sp.N;       Field=$sp.Features;Pcm=$sp.Pcm }
    )

    foreach ($c in $conds) {
        $pcm = $c.Pcm
        if ($null -eq $pcm) {
            $field = $c.Field
            if ($null -eq $field) {
                $field = Convert-ScoreToFieldLocal -Phones $proc.Phones -Durations $c.D -F0 $c.F0 -N $c.N
            }
            $draw = New-OfflineDraws ($c.F0.Length * 300)
            $pcm = Invoke-OfflineGenerator $field $proc.Style $c.F0 $draw.Uniform $draw.Harmonic $draw.Extra
        }
        $obs = Measure-StudentAcousticWave -Samples $pcm -SampleRate 24000
        $tailStart = $obs.DurationSeconds - 0.35
        $tailFrames = @($obs.Frames | Where-Object { $_.CenterSeconds -ge $tailStart -and $_.CenterSeconds -le ($obs.DurationSeconds - 0.05) })
        $tailPeakDb = if ($tailFrames.Count) { ($tailFrames | Measure-Object Dbfs -Maximum).Maximum } else { -120.0 }
        $tailMeanDb = if ($tailFrames.Count) { ($tailFrames | Measure-Object Dbfs -Average).Average } else { -120.0 }
        $activeTail = @($tailFrames | Where-Object { $_.Dbfs -gt -56.0 })
        $tailMaxCent = if ($activeTail.Count) { ($activeTail | Measure-Object SpectralCentroidHz -Maximum).Maximum } else { 0.0 }
        $tailMaxSibRatio = if ($activeTail.Count) { ($activeTail | Measure-Object BandSibilantRatio -Maximum).Maximum } else { 0.0 }
        $tailSibs = @($obs.Events | Where-Object { $_.Kind -eq 'FricativeSibilant' -and $_.EndSeconds -ge $tailStart })
        $allSibs = @($obs.Events | Where-Object { $_.Kind -eq 'FricativeSibilant' })
        $maxSibDb = if ($allSibs.Count) { ($allSibs | Measure-Object PeakDbfs -Maximum).Maximum } else { -120.0 }
        $maxSibCent = if ($allSibs.Count) { ($allSibs | Measure-Object MeanCentroidHz -Maximum).Maximum } else { 0.0 }

        # Duration RMSE vs Teacher (excluding pad tokens)
        $sse = 0.0; $cnt = 0
        for ($i = 1; $i -lt $dTeach.Length - 1; $i++) { $e = $c.D[$i] - $dTeach[$i]; $sse += $e * $e; $cnt++ }
        $durRmse = [Math]::Sqrt($sse / $cnt)

        $evalRows.Add([pscustomobject]@{
            Group = $case.Group
            Text = $case.Text
            Condition = $c.Cond
            ExpectTailSib = $case.ExpectTailSib
            Seconds = [Math]::Round($obs.DurationSeconds, 3)
            DurRmseUnits = [Math]::Round($durRmse, 3)
            SpeechPeakDbfs = [Math]::Round($obs.SpeechPeakDbfs, 2)
            TailPeakDbfs = [Math]::Round($tailPeakDb, 2)
            TailMeanDbfs = [Math]::Round($tailMeanDb, 2)
            TailMaxCentHz = [Math]::Round($tailMaxCent, 0)
            TailMaxSibRatio = [Math]::Round($tailMaxSibRatio, 3)
            TailSibCount = $tailSibs.Count
            AllSibCount = $allSibs.Count
            MaxActiveSibDbfs = [Math]::Round($maxSibDb, 2)
            MaxActiveSibCentHz = [Math]::Round($maxSibCent, 0)
        })
    }
}

$evalRows | Export-Csv (Join-Path $ReceiptDir 'split-c-fresh-evaluation-receipt.csv')
$durTokenRows | Export-Csv (Join-Path $ReceiptDir 'split-c-duration-tokens-receipt.csv')
$evalRows | Format-Table Group, Text, Condition, DurRmseUnits, TailPeakDbfs, TailMaxSibRatio, TailSibCount, AllSibCount -AutoSize
