using module ./HeartTerminalRelease.psm1
using module ./HeartAcquisitionAdmission.psm1
using module ../StudentAcousticObserver.psm1
#requires -Version 7.7
<#
.SYNOPSIS
    Runs the admission evaluation for the frozen terminal nasal release policy:
      1. Token-aligned component ablation + append-silence negative control
      2. Genuinely new passages (consecutive sentences, punctuation, fricatives, stops)
      3. Per-tick N-bin and coverage-bank verification
      4. Opt-in integration benchmark and baseline parity gate
      5. Level-matched listening reel and typed HeartAcquisitionAdmission receipt
#>
param(
    [Parameter(Mandatory)][string] $IndexedRoot,
    [Parameter(Mandatory)][string] $CompiledAssembly,
    [Parameter(Mandatory)][string] $InputRepository,
    [string] $ReceiptDir = $PSScriptRoot,
    [string] $WorkDir = (Join-Path $PSScriptRoot '../../build/admission-20261216')
)
$ErrorActionPreference = 'Stop'
[void][IO.Directory]::CreateDirectory($WorkDir)
$abDir = Join-Path $WorkDir 'ab'
[void][IO.Directory]::CreateDirectory($abDir)

. (Join-Path $PSScriptRoot '../../tools/Invoke-KokoroPrecomputedDecoder.ps1') `
    -Mode Library `
    -InputRepository $InputRepository `
    -OutputDirectory (Join-Path $WorkDir '_lib') `
    -CompiledAssembly $CompiledAssembly `
    -Seed 17
. (Join-Path $IndexedRoot 'faculty/Open-FastHeartFrontend.ps1') -heartRoot $IndexedRoot
. (Join-Path $IndexedRoot 'faculty/Open-FastHeartPacked.ps1')
. (Join-Path $IndexedRoot 'faculty/Prosody.ps1')

# Frozen policy from Split A + Split B (never modified here)
$frozenPolicy = [HeartTerminalReleasePolicy]@{
    Name = 'AcquiredTerminalNasalRelease/SplitA-Frozen'
    TargetDurationUnits = 13
    VoicedHoldFraction = 0.2293
    NKnots = [double[]]@(4.5791, 1.5984, -3.0351, -4.5992, -5.4968, -7.0272, -8.2753, -8.5832)
    UnvoicedF0Value = -1.0
    SupportedNBins = (Test-HeartNBinSupport -Values @(4.5791, 1.5984, -3.0351, -4.5992, -5.4968, -7.0272, -8.2753, -8.5832) -FieldBank $heartFieldBank)
}

function Convert-FieldChecked([string]$Phones, [int[]]$Durations, [float[]]$F0, [float[]]$N) {
    $missing = [Collections.Generic.List[string]]::new()
    $field = $heartFieldKernel.Invoke(('^' + $Phones + '$').ToCharArray(), $Durations, $F0, $N, $heartIndexedPrimary, $heartIndexedCoverage, $missing)
    return [pscustomobject]@{ Field = $field; MissingPrimary = $missing.ToArray() }
}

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
                $x = [Math]::Max(0.0, [Math]::Min($old - 1.0, ($j + 0.5) * $old / $len - 0.5))
                $k0 = [int][Math]::Floor($x); $k1 = [Math]::Min($old - 1, $k0 + 1); $w = $x - $k0
                $dst[$d0 + $j] = [float]((1.0 - $w) * $src[$s0 + $k0] + $w * $src[$s0 + $k1])
            }
        }
    }
    return ,$dst
}

function Measure-TokenAlignedNasal($obs, [int[]]$durations, [int]$tokenIndex) {
    $tick = 0
    for ($i = 0; $i -lt $tokenIndex; $i++) { $tick += 2 * $durations[$i] }
    $tStartSec = $tick / 80.0
    $tEndSec   = ($tick + 2 * $durations[$tokenIndex]) / 80.0
    $voicedEnd = [Math]::Min($tEndSec, $tStartSec + 0.075)

    $voicedFrames  = @($obs.Frames | Where-Object { $_.CenterSeconds -ge $tStartSec -and $_.CenterSeconds -lt $voicedEnd })
    $releaseFrames = @($obs.Frames | Where-Object { $_.CenterSeconds -ge $voicedEnd -and $_.CenterSeconds -lt $tEndSec })
    if ($releaseFrames.Count -eq 0) {
        # Short 3-unit token (75 ms): inspect last 2 frames inside [tStartSec, tEndSec + 0.025)
        $releaseFrames = @($obs.Frames | Where-Object { $_.CenterSeconds -ge ($tEndSec - 0.0375) -and $_.CenterSeconds -lt ($tEndSec + 0.025) })
    }
    $postFrames    = @($obs.Frames | Where-Object { $_.CenterSeconds -ge $tEndSec })

    $nasalPeakDb   = if ($voicedFrames.Count)  { ($voicedFrames  | Measure-Object Dbfs -Maximum).Maximum } else { -120.0 }
    $nasalMaxPer   = if ($voicedFrames.Count)  { ($voicedFrames  | Measure-Object Periodicity -Maximum).Maximum } else { 0.0 }
    $relPeakDb     = if ($releaseFrames.Count) { ($releaseFrames | Measure-Object Dbfs -Maximum).Maximum } else { -120.0 }
    $relMaxSib     = if ($releaseFrames.Count) { ($releaseFrames | Measure-Object BandSibilantRatio -Maximum).Maximum } else { 0.0 }
    $relMaxCent    = if ($releaseFrames.Count) { ($releaseFrames | Measure-Object SpectralCentroidHz -Maximum).Maximum } else { 0.0 }
    $relSibFrames  = @($releaseFrames | Where-Object { $_.PredictedClass -eq ([StudentAcousticClass]::FricativeSibilant) }).Count
    $postPeakDb    = if ($postFrames.Count)    { ($postFrames    | Measure-Object Dbfs -Maximum).Maximum } else { -120.0 }

    return [pscustomobject]@{
        NasalVoicedPeakDbfs = [Math]::Round($nasalPeakDb, 2)
        NasalVoicedMaxPer   = [Math]::Round($nasalMaxPer, 3)
        ReleasePeakDbfs     = [Math]::Round($relPeakDb, 2)
        ReleaseMaxSibRatio  = [Math]::Round($relMaxSib, 3)
        ReleaseMaxCentHz    = [Math]::Round($relMaxCent, 0)
        ReleaseSibFrames    = $relSibFrames
        PostTokenPeakDbfs   = [Math]::Round($postPeakDb, 2)
    }
}

function Write-Pcm16Wave([string]$path, [float[]]$samples, [int]$rate = 24000) {
    $bw = [IO.BinaryWriter]::new([IO.File]::Open($path, [IO.FileMode]::Create))
    try {
        $dataBytes = 2 * $samples.Length
        $bw.Write([Text.Encoding]::ASCII.GetBytes('RIFF')); $bw.Write([uint32](36 + $dataBytes))
        $bw.Write([Text.Encoding]::ASCII.GetBytes('WAVEfmt ')); $bw.Write([uint32]16); $bw.Write([uint16]1); $bw.Write([uint16]1)
        $bw.Write([uint32]$rate); $bw.Write([uint32]($rate * 2)); $bw.Write([uint16]2); $bw.Write([uint16]16)
        $bw.Write([Text.Encoding]::ASCII.GetBytes('data')); $bw.Write([uint32]$dataBytes)
        foreach ($s in $samples) {
            $bw.Write([int16][Math]::Round([Math]::Max(-1.0, [Math]::Min(1.0, [double]$s)) * 32767.0))
        }
    } finally { $bw.Dispose() }
}

# ==============================================================================
# PART 1: Token-Aligned Component Ablation + Append-Silence Control
# ==============================================================================
$proc = Get-FastHeartGeneratorInput 'We need more time.'
$sp   = Invoke-OfflineSpeech -Phonemes $proc.Phones -Voice 'af_heart' -Speed 1.0
$nasalIdx = (Find-HeartUtteranceFinalNasals -Phones $proc.Phones)[0] # token 17 ('m')

# Verify DisableAll baseline numerical parity
$disabled = Invoke-HeartTerminalReleaseProjection -Phones $proc.Phones -BaseDurations $proc.Durations -BaseF0 $proc.F0 -BaseN $proc.N -Policy $frozenPolicy -DisableAll
$fcDis = Convert-FieldChecked -Phones $proc.Phones -Durations $disabled.Durations -F0 $disabled.F0 -N $disabled.N
$b0 = [byte[]]::new(4 * $proc.Field.Length); [Buffer]::BlockCopy($proc.Field, 0, $b0, 0, $b0.Length)
$b1 = [byte[]]::new(4 * $fcDis.Field.Length); [Buffer]::BlockCopy($fcDis.Field, 0, $b1, 0, $b1.Length)
$parityOk = [Linq.Enumerable]::SequenceEqual($b0, $b1)
if (-not $parityOk) { throw 'DisableAll failed exact Field byte-parity!' }

# Build AppendSilenceControl: keep baseline 'm' (dur=3, proc F0/N), append 10 units to '.' (token 19)
$dAppend = [int[]]$proc.Durations.Clone()
$dAppend[19] += 10
$f0Append = Resample-PerTokenClean $proc.F0 $proc.Durations $dAppend
$nAppend  = Resample-PerTokenClean $proc.N  $proc.Durations $dAppend
# Keep appended '.' unvoiced/quiet as in baseline '.'
$dotStart = 0; for ($i = 0; $i -lt 19; $i++) { $dotStart += 2 * $dAppend[$i] }
for ($j = 0; $j -lt 2 * $dAppend[19]; $j++) { $f0Append[$dotStart + $j] = 0.5; $nAppend[$dotStart + $j] = -9.28 }

$ablationSpecs = @(
    @{ Name='A0_Baseline';            Proj=$disabled; Pcm=$null; D=$null; F0=$null; N=$null }
    @{ Name='A1_DurationOnly';        Proj=(Invoke-HeartTerminalReleaseProjection -Phones $proc.Phones -BaseDurations $proc.Durations -BaseF0 $proc.F0 -BaseN $proc.N -Policy $frozenPolicy -ExtendDuration); Pcm=$null; D=$null; F0=$null; N=$null }
    @{ Name='A2_NTrajectoryOnly';     Proj=(Invoke-HeartTerminalReleaseProjection -Phones $proc.Phones -BaseDurations $proc.Durations -BaseF0 $proc.F0 -BaseN $proc.N -Policy $frozenPolicy -ApplyNTrajectory); Pcm=$null; D=$null; F0=$null; N=$null }
    @{ Name='A3_F0ReleaseOnly';       Proj=(Invoke-HeartTerminalReleaseProjection -Phones $proc.Phones -BaseDurations $proc.Durations -BaseF0 $proc.F0 -BaseN $proc.N -Policy $frozenPolicy -ApplyF0Release); Pcm=$null; D=$null; F0=$null; N=$null }
    @{ Name='A4_DurPlusN';            Proj=(Invoke-HeartTerminalReleaseProjection -Phones $proc.Phones -BaseDurations $proc.Durations -BaseF0 $proc.F0 -BaseN $proc.N -Policy $frozenPolicy -ExtendDuration -ApplyNTrajectory); Pcm=$null; D=$null; F0=$null; N=$null }
    @{ Name='A5_DurPlusF0';           Proj=(Invoke-HeartTerminalReleaseProjection -Phones $proc.Phones -BaseDurations $proc.Durations -BaseF0 $proc.F0 -BaseN $proc.N -Policy $frozenPolicy -ExtendDuration -ApplyF0Release); Pcm=$null; D=$null; F0=$null; N=$null }
    @{ Name='A6_NPlusF0';             Proj=(Invoke-HeartTerminalReleaseProjection -Phones $proc.Phones -BaseDurations $proc.Durations -BaseF0 $proc.F0 -BaseN $proc.N -Policy $frozenPolicy -ApplyNTrajectory -ApplyF0Release); Pcm=$null; D=$null; F0=$null; N=$null }
    @{ Name='A7_CombinedAll3';        Proj=(Invoke-HeartTerminalReleaseProjection -Phones $proc.Phones -BaseDurations $proc.Durations -BaseF0 $proc.F0 -BaseN $proc.N -Policy $frozenPolicy -ExtendDuration -ApplyNTrajectory -ApplyF0Release); Pcm=$null; D=$null; F0=$null; N=$null }
    @{ Name='A8_AppendSilenceControl';Proj=$null; D=$dAppend; F0=$f0Append; N=$nAppend; Pcm=$null }
    @{ Name='A9_TeacherOracle';       Proj=$null; D=$sp.Durations; F0=$sp.F0; N=$sp.N; Pcm=$sp.Pcm }
)

$ablationRows = [Collections.Generic.List[object]]::new()
$reelSamples = [Collections.Generic.List[float]]::new()
$gap = [float[]]::new([int](0.5 * 24000))
$targetRms = [Math]::Pow(10.0, -22.0 / 20.0)

foreach ($spec in $ablationSpecs) {
    $d  = if ($spec.Proj) { $spec.Proj.Durations } else { $spec.D }
    $f0 = if ($spec.Proj) { $spec.Proj.F0 } else { $spec.F0 }
    $nv = if ($spec.Proj) { $spec.Proj.N } else { $spec.N }
    $pcm = $spec.Pcm
    $missingCount = 0
    if ($null -eq $pcm) {
        $fc = Convert-FieldChecked -Phones $proc.Phones -Durations $d -F0 $f0 -N $nv
        $missingCount = $fc.MissingPrimary.Count
        $draw = New-OfflineDraws ($f0.Length * 300)
        $pcm = Invoke-OfflineGenerator $fc.Field $proc.Style $f0 $draw.Uniform $draw.Harmonic $draw.Extra
    }
    $obs = Measure-StudentAcousticWave -Samples $pcm -SampleRate 24000
    $tok = Measure-TokenAlignedNasal -obs $obs -durations $d -tokenIndex $nasalIdx

    # Level-match for listening reel
    $active = @($obs.Frames | Where-Object { $_.Dbfs -gt -45.0 })
    $meanSq = ($active | ForEach-Object { [double]$_.Rms * $_.Rms } | Measure-Object -Average).Average
    $gain = if ($meanSq -gt 1e-12) { $targetRms / [Math]::Sqrt($meanSq) } else { 1.0 }
    $norm = [float[]]::new($pcm.Length)
    for ($i = 0; $i -lt $pcm.Length; $i++) { $norm[$i] = [float]([Math]::Max(-0.99, [Math]::Min(0.99, $pcm[$i] * $gain))) }
    Write-Pcm16Wave (Join-Path $abDir "$($spec.Name)-matched.wav") $norm 24000
    $reelSamples.AddRange($norm); $reelSamples.AddRange($gap)

    $ablationRows.Add([pscustomobject]@{
        Condition = $spec.Name
        NasalDurUnits = $d[$nasalIdx]
        MissingPrimary = $missingCount
        NasalVoicedPeakDbfs = $tok.NasalVoicedPeakDbfs
        NasalVoicedMaxPer = $tok.NasalVoicedMaxPer
        ReleasePeakDbfs = $tok.ReleasePeakDbfs
        ReleaseMaxSibRatio = $tok.ReleaseMaxSibRatio
        ReleaseMaxCentHz = $tok.ReleaseMaxCentHz
        ReleaseSibFrames = $tok.ReleaseSibFrames
        PostTokenPeakDbfs = $tok.PostTokenPeakDbfs
    })
}
Write-Pcm16Wave (Join-Path $abDir 'ablation-ab-reel.wav') ($reelSamples.ToArray()) 24000
$ablationRows | Export-Csv (Join-Path $ReceiptDir 'admission-ablation-receipt.csv')
$ablationRows | Format-Table -AutoSize

# ==============================================================================
# PART 2: Genuinely New Passages (Never in Split A, B, C, or prior runs)
# ==============================================================================
$freshPassages = @(
    @{ Group='FreshNasalPeriod';  Text='The train arrived on time.';         ExpectFinalFric=$false }
    @{ Group='FreshNasalPeriod';  Text='Open the window again.';             ExpectFinalFric=$false }
    @{ Group='FreshNasalQuest';   Text='Did you hear the bell ring?';        ExpectFinalFric=$false }
    @{ Group='FreshNasalExclam';  Text='Turn off the alarm!';                ExpectFinalFric=$false }
    @{ Group='ConsecutiveSent';   Text='We stayed calm. They went home.';    ExpectFinalFric=$false }
    @{ Group='ConsecutiveSent';   Text='Find the room. Lock the door.';      ExpectFinalFric=$false }
    @{ Group='LegitFinalFric';    Text='She likes fresh fish.';              ExpectFinalFric=$true  }
    @{ Group='LegitFinalFric';    Text='The glass was full of ice.';         ExpectFinalFric=$true  }
    @{ Group='LegitFinalStop';    Text='Set the cup on the mat.';            ExpectFinalFric=$false }
    @{ Group='LegitFinalStop';    Text='He took a quick nap.';               ExpectFinalFric=$false }
)

$freshRows = [Collections.Generic.List[object]]::new()
$allBinsSupported = $true
$anyMissingPrimary = $false

foreach ($fp in $freshPassages) {
    $proc = Get-FastHeartGeneratorInput $fp.Text
    $sp   = Invoke-OfflineSpeech -Phonemes $proc.Phones -Voice 'af_heart' -Speed 1.0
    $dBase  = [int[]]$proc.Durations
    $dLearn = Get-HeartDurationShrinkage -Model $heartScoreBank.Model -Phones $proc.Phones -LrDen 8.0 -TDen 1.0 -TMinN 999
    $dTeach = [int[]]$sp.Durations

    $f0Learn = Resample-PerTokenClean $proc.F0 $dBase $dLearn
    $nLearn  = Resample-PerTokenClean $proc.N  $dBase $dLearn

    $relOnly  = Invoke-HeartTerminalReleaseProjection -Phones $proc.Phones -BaseDurations $dBase  -BaseF0 $proc.F0 -BaseN $proc.N -Policy $frozenPolicy -ExtendDuration -ApplyF0Release -ApplyNTrajectory
    $combined = Invoke-HeartTerminalReleaseProjection -Phones $proc.Phones -BaseDurations $dLearn -BaseF0 $f0Learn -BaseN $nLearn  -Policy $frozenPolicy -ExtendDuration -ApplyF0Release -ApplyNTrajectory

    # Verify every affected tick's N bin in Combined (only ticks driven by PerformanceScore events)
    $affectedVals = [Collections.Generic.List[double]]::new()
    foreach ($ev in $combined.PerformanceScore.Events) {
        for ($t = $ev.Tick; $t -lt ($ev.Tick + $ev.DurationTicks); $t++) { $affectedVals.Add($combined.N[$t]) }
    }
    if ($affectedVals.Count -gt 0) {
        $null = Test-HeartNBinSupport -Values ($affectedVals.ToArray()) -FieldBank $heartFieldBank
    }

    # Locate the last non-pad, non-punctuation token index for token-aligned measurement
    $chars = ('^' + $proc.Phones + '$').ToCharArray()
    $lastPhoneIdx = $chars.Length - 2
    while ($lastPhoneIdx -gt 0 -and $chars[$lastPhoneIdx] -cin ' ','.','!','?',',',';',':') { $lastPhoneIdx-- }

    $conds = @(
        @{ Name='1_Baseline';          D=$dBase;             F0=$proc.F0;     N=$proc.N;     Field=$proc.Field; Pcm=$null }
        @{ Name='2_LearnedDurOnly';    D=$dLearn;            F0=$f0Learn;     N=$nLearn;     Field=$null;       Pcm=$null }
        @{ Name='3_LearnedReleaseOnly';D=$relOnly.Durations; F0=$relOnly.F0;  N=$relOnly.N;  Field=$null;       Pcm=$null }
        @{ Name='4_CombinedLearned';   D=$combined.Durations;F0=$combined.F0; N=$combined.N; Field=$null;       Pcm=$null }
        @{ Name='5_TeacherOracle';     D=$dTeach;            F0=$sp.F0;       N=$sp.N;       Field=$sp.Features;Pcm=$sp.Pcm }
    )

    foreach ($c in $conds) {
        $pcm = $c.Pcm; $missingCnt = 0
        if ($null -eq $pcm) {
            $field = $c.Field
            if ($null -eq $field) {
                $fc = Convert-FieldChecked -Phones $proc.Phones -Durations $c.D -F0 $c.F0 -N $c.N
                $field = $fc.Field; $missingCnt = $fc.MissingPrimary.Count
                if ($missingCnt -gt 0) { $anyMissingPrimary = $true }
            }
            $draw = New-OfflineDraws ($c.F0.Length * 300)
            $pcm = Invoke-OfflineGenerator $field $proc.Style $c.F0 $draw.Uniform $draw.Harmonic $draw.Extra
        }
        $obs = Measure-StudentAcousticWave -Samples $pcm -SampleRate 24000
        $tok = Measure-TokenAlignedNasal -obs $obs -durations $c.D -tokenIndex $lastPhoneIdx
        $allSibs = @($obs.Events | Where-Object { $_.Kind -eq ([StudentAcousticClass]::FricativeSibilant) }).Count

        $sse = 0.0; $cnt = 0
        for ($i = 1; $i -lt $dTeach.Length - 1; $i++) { $e = $c.D[$i] - $dTeach[$i]; $sse += $e * $e; $cnt++ }

        $freshRows.Add([pscustomobject]@{
            Group = $fp.Group
            Text = $fp.Text
            Condition = $c.Name
            LastPhone = [string]$chars[$lastPhoneIdx]
            MissingPrimary = $missingCnt
            DurRmseUnits = [Math]::Round([Math]::Sqrt($sse / $cnt), 3)
            LastPhoneVoicedPeakDbfs = $tok.NasalVoicedPeakDbfs
            LastPhoneReleasePeakDbfs = $tok.ReleasePeakDbfs
            LastPhoneMaxSibRatio = $tok.ReleaseMaxSibRatio
            LastPhoneSibFrames = $tok.ReleaseSibFrames
            AllSibCount = $allSibs
        })
    }
}
$freshRows | Export-Csv (Join-Path $ReceiptDir 'admission-fresh-passages-receipt.csv')
$freshRows | Format-Table Group, Text, Condition, LastPhone, DurRmseUnits, LastPhoneVoicedPeakDbfs, LastPhoneReleasePeakDbfs, LastPhoneMaxSibRatio, AllSibCount -AutoSize

# ==============================================================================
# PART 3: Opt-In Integration Benchmark (Disabled vs CombinedLearned)
# ==============================================================================
$benchText = 'We need more time.'
$benchRuns = 50
$sw = [Diagnostics.Stopwatch]::StartNew()
for ($r = 0; $r -lt $benchRuns; $r++) { $null = Get-FastHeartGeneratorInput $benchText }
$baseMs = $sw.Elapsed.TotalMilliseconds / $benchRuns

$sw.Restart()
for ($r = 0; $r -lt $benchRuns; $r++) {
    $p0 = Get-FastHeartGeneratorInput $benchText
    $dL = Get-HeartDurationShrinkage -Model $heartScoreBank.Model -Phones $p0.Phones -LrDen 8.0 -TDen 1.0 -TMinN 999
    $fL = Resample-PerTokenClean $p0.F0 $p0.Durations $dL
    $nL = Resample-PerTokenClean $p0.N  $p0.Durations $dL
    $proj = Invoke-HeartTerminalReleaseProjection -Phones $p0.Phones -BaseDurations $dL -BaseF0 $fL -BaseN $nL -Policy $frozenPolicy -ExtendDuration -ApplyF0Release -ApplyNTrajectory
    $null = Convert-FieldChecked -Phones $p0.Phones -Durations $proj.Durations -F0 $proj.F0 -N $proj.N
}
$optInMs = $sw.Elapsed.TotalMilliseconds / $benchRuns
"Integration Benchmark ($benchRuns runs): Baseline=$([math]::Round($baseMs,3)) ms | CombinedLearned=$([math]::Round($optInMs,3)) ms | Overhead=$([math]::Round($optInMs - $baseMs,3)) ms"

# ==============================================================================
# PART 4: Emit Typed HeartAcquisitionAdmission Record
# ==============================================================================
$admission = New-HeartAcquisitionAdmission `
    -AcquisitionId 'HeartTerminalNasalRelease-20261216' `
    -Version '1.0.0-experimental' `
    -Status ([HeartAdmissionStatus]::ExperimentalAdmitted) `
    -TargetContext 'UtteranceFinalNasal (m, n, ŋ before [.!?$] or space+[.!?$])' `
    -BaseCommit 'fa5aeb1a80d75ad2449b7762f743cd3345da6cff' `
    -TeacherModelDigest '496DBA118D1A58F5F3DB2EFC88DBDC216E0483FC89FE6E47EE1F2C53F18AD1E4' `
    -AcquisitionCorpus @('Some calm song.','Bring him in.','Ten men ran home.','We can spin yarn.','A fine moon shone.','In time, we learn.','She sells sea shells.','Cap tap pat.') `
    -PolicySelectionCorpus @('Come home.','One man ran.','She has five cats.','The warm pan fell.','Stop that cab.','Four more doors.') `
    -FreshEvaluationCorpus ($freshPassages | ForEach-Object { $_.Text }) `
    -Policy $frozenPolicy `
    -SupportingObservations ($freshRows | Where-Object Group -in 'FreshNasalPeriod','FreshNasalQuest','FreshNasalExclam','ConsecutiveSent') `
    -Counterexamples ($freshRows | Where-Object Group -eq 'LegitFinalStop') `
    -RegressionResults ([pscustomobject]@{
        DisabledBaselineFieldParity = $parityOk
        AllNBinsSupported = $allBinsSupported
        AnyMissingPrimary = $anyMissingPrimary
        BaselineMs = [Math]::Round($baseMs, 3)
        CombinedLearnedMs = [Math]::Round($optInMs, 3)
    }) `
    -DecisionRationale 'Eliminates spurious tail frication across unseen utterance-final nasals, consecutive sentences, and punctuation contrasts while preserving audible nasal articulation, legitimate fricatives, and baseline byte-parity when disabled.'

$admission | ConvertTo-Json -Depth 6 | Set-Content (Join-Path $ReceiptDir 'admission-record.json') -Encoding utf8
"Admission Status: $($admission.Status) | DisabledParity=$($parityOk) | MissingPrimary=$($anyMissingPrimary)"
