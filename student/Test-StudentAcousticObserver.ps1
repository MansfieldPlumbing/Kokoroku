using module ./StudentAcousticObserver.psm1
#requires -Version 7.7
param(
    [string] $PilotBaselineWav = '',
    [string] $PilotEspeakWav = '',
    [string] $ContrastDir = ''
)
$ErrorActionPreference = 'Stop'

function Assert-True([bool]$Condition, [string]$Message) {
    if (-not $Condition) { throw "Assertion failed: $Message" }
}

# ==============================================================================
# PART A: Acoustic Measurement Tests (pure signal/spectral/clock invariants)
# No synthetic sine wave is treated as positive phonetic evidence.
# ==============================================================================

# A1. Sample-rate guard (< 16 kHz rejected)
$rejected8k = $false
try {
    $null = Measure-StudentAcousticWave -Samples ([float[]]::new(2000)) -SampleRate 8000
} catch {
    $rejected8k = $true
}
Assert-True $rejected8k 'Expected sample rate < 16000 Hz to be rejected.'

# A2. Absolute silence / -75 dBFS noise must NOT be normalized into active energy
$sr = 24000
$rng = [Random]::new(17)
$quiet = [float[]]::new($sr)
for ($i = 0; $i -lt $sr; $i++) {
    $quiet[$i] = [float](1.8e-4 * (2.0 * $rng.NextDouble() - 1.0))
}
$obsQuiet = Measure-StudentAcousticWave -Samples $quiet -SampleRate $sr
Assert-True ($obsQuiet.SpeechPeakDbfs -lt -65.0) "Expected SpeechPeakDbfs < -65 dBFS on quiet noise, got $($obsQuiet.SpeechPeakDbfs)."
Assert-True ($obsQuiet.Events.Count -eq 0) "Expected 0 active events on -75 dBFS noise, got $($obsQuiet.Events.Count)."

# A3. Pure 440 Hz tone -> validates low-band energy, periodicity, and centroid accuracy
$s440 = [float[]]::new($sr)
for ($i = 0; $i -lt $sr; $i++) { $s440[$i] = [float](0.2 * [Math]::Sin(2.0 * [Math]::PI * 440.0 * $i / $sr)) }
$obs440 = Measure-StudentAcousticWave -Samples $s440 -SampleRate $sr
$f440 = $obs440.Frames[10]
Assert-True ([Math]::Abs($f440.SpectralCentroidHz - 440.0) -lt 2.0) "Expected 440 Hz centroid, got $($f440.SpectralCentroidHz)."
Assert-True ($f440.BandLowRatio -gt 0.99) "Expected BandLowRatio > 0.99, got $($f440.BandLowRatio)."
Assert-True ($f440.Periodicity -gt 0.99) "Expected Periodicity > 0.99, got $($f440.Periodicity)."

# A4. Pure 7000 Hz tone -> validates high/sibilant-band spectral measurement ONLY (not phonetic /s/)
$s7000 = [float[]]::new($sr)
for ($i = 0; $i -lt $sr; $i++) { $s7000[$i] = [float](0.2 * [Math]::Sin(2.0 * [Math]::PI * 7000.0 * $i / $sr)) }
$obs7000 = Measure-StudentAcousticWave -Samples $s7000 -SampleRate $sr
$f7000 = $obs7000.Frames[10]
Assert-True ([Math]::Abs($f7000.SpectralCentroidHz - 7000.0) -lt 2.0) "Expected 7000 Hz centroid, got $($f7000.SpectralCentroidHz)."
Assert-True ($f7000.BandSibilantRatio -gt 0.99) "Expected BandSibilantRatio > 0.99, got $($f7000.BandSibilantRatio)."
Assert-True ($f7000.BandLowRatio -lt 1e-6) "Expected BandLowRatio < 1e-6, got $($f7000.BandLowRatio)."

# A5. Step onset from silence -> validates positive LogEnergyFluxDb and HighBandFluxDb
$burst = [float[]]::new($sr)
for ($i = [int](0.3 * $sr); $i -lt [int](0.45 * $sr); $i++) {
    $burst[$i] = [float](0.08 * (2.0 * $rng.NextDouble() - 1.0))
}
$obsBurst = Measure-StudentAcousticWave -Samples $burst -SampleRate $sr
$maxFlux = ($obsBurst.Frames | Measure-Object LogEnergyFluxDb -Maximum).Maximum
Assert-True ($maxFlux -gt 20.0) "Expected LogEnergyFluxDb > 20 dB at burst onset, got $maxFlux."

# A6. 48 kHz multi-rate support (auto-scales FFT to 2048 >= 1200)
$s48k = [float[]]::new(48000)
for ($i = 0; $i -lt 48000; $i++) { $s48k[$i] = [float](0.2 * [Math]::Sin(2.0 * [Math]::PI * 440.0 * $i / 48000.0)) }
$obs48k = Measure-StudentAcousticWave -Samples $s48k -SampleRate 48000
Assert-True ([Math]::Abs($obs48k.Frames[10].SpectralCentroidHz - 440.0) -lt 2.0) 'Expected 440 Hz centroid at 48 kHz.'

# A7. Determinism of measurement arrays
$obs440b = Measure-StudentAcousticWave -Samples $s440 -SampleRate $sr
Assert-True ($obs440.Frames[10].SpectralCentroidHz -eq $obs440b.Frames[10].SpectralCentroidHz) 'Expected deterministic centroid.'
Assert-True ($obs440.Frames[10].Periodicity -eq $obs440b.Frames[10].Periodicity) 'Expected deterministic periodicity.'

# A8. Full-feature compiled-vs-reference parity across sample rates (24k, 48k, optional 22.05k/24k WAVs)
function Assert-FullFeatureParity([float[]]$Samples, [int]$Rate, [string]$Label) {
    $fast = Measure-StudentAcousticWave -Samples $Samples -SampleRate $Rate
    $ref  = Measure-StudentAcousticWaveReference -Samples $Samples -SampleRate $Rate
    Assert-True ($fast.Frames.Length -eq $ref.Frames.Length) "$Label frame count mismatch."
    $props = @('Rms','Dbfs','Peak','CrestFactor','ZcrHz','DiffRatio','EstimatedF0Hz','Periodicity',
               'BandLowRatio','BandMidRatio','BandHighRatio','BandSibilantRatio','BandMidHighRatio',
               'SpectralCentroidHz','SpectralSpreadHz','SpectralFlatness','LogEnergyFluxDb','HighBandFluxDb')
    for ($i = 0; $i -lt $fast.Frames.Length; $i++) {
        $a = $fast.Frames[$i]; $b = $ref.Frames[$i]
        Assert-True ($a.ZeroCrossings -eq $b.ZeroCrossings) "$Label frame $i ZeroCrossings mismatch."
        Assert-True ($a.PredictedClass -eq $b.PredictedClass) "$Label frame $i PredictedClass mismatch ($($a.PredictedClass) vs $($b.PredictedClass))."
        foreach ($p in $props) {
            $tol = [Math]::Max(1e-4, 1e-4 * [Math]::Abs([double]$b.$p))
            $diff = [Math]::Abs([double]$a.$p - [double]$b.$p)
            Assert-True ($diff -le $tol) "$Label frame $i $p diff=$diff > tol=$tol"
        }
    }
}
$mix48 = [float[]]::new(48000)
for ($i = 0; $i -lt 48000; $i++) {
    $mix48[$i] = [float](0.15 * [Math]::Sin(2.0 * [Math]::PI * 220.0 * $i / 48000.0) + 0.03 * (2.0 * $rng.NextDouble() - 1.0))
}
Assert-FullFeatureParity -Samples $mix48 -Rate 48000 -Label 'Synthetic48k'
if ($PilotBaselineWav -and (Test-Path -LiteralPath $PilotBaselineWav)) {
    $wBase = Read-StudentPcmWave -Path $PilotBaselineWav
    Assert-FullFeatureParity -Samples $wBase.Samples -Rate $wBase.SampleRate -Label 'PilotBaseline24k'
}
if ($PilotEspeakWav -and (Test-Path -LiteralPath $PilotEspeakWav)) {
    $wEsp = Read-StudentPcmWave -Path $PilotEspeakWav
    Assert-FullFeatureParity -Samples $wEsp.Samples -Rate $wEsp.SampleRate -Label 'PilotEspeak22k'
}

# ==============================================================================
# PART B: Phonetic Classification Tests (real speech / synthesis waveforms)
# ==============================================================================

$phoneticGates = 0
if ($PilotBaselineWav -and (Test-Path -LiteralPath $PilotBaselineWav)) {
    $obsBase = Open-StudentAcousticWaveObservation -Path $PilotBaselineWav
    $tailSib = @($obsBase.Events | Where-Object { $_.Kind -eq [StudentAcousticClass]::FricativeSibilant -and $_.StartSeconds -ge 1.40 -and $_.EndSeconds -le 1.55 })
    Assert-True ($tailSib.Count -eq 1) "Expected 1 spurious tail sibilant in procedural baseline, got $($tailSib.Count)."
    Assert-True ($tailSib[0].MeanCentroidHz -gt 6000.0) "Expected tail sibilant centroid > 6000 Hz, got $($tailSib[0].MeanCentroidHz)."
    $phoneticGates++
}

if ($ContrastDir -and (Test-Path -LiteralPath $ContrastDir)) {
    $obsNeed = Open-StudentAcousticWaveObservation -Path (Join-Path $ContrastDir 'hold_need\speech.wav')
    $obsNeeds = Open-StudentAcousticWaveObservation -Path (Join-Path $ContrastDir 'hold_needs\speech.wav')
    $needSib = @($obsNeed.Events | Where-Object Kind -eq ([StudentAcousticClass]::FricativeSibilant))
    $needsSib = @($obsNeeds.Events | Where-Object Kind -eq ([StudentAcousticClass]::FricativeSibilant))
    Assert-True ($needSib.Count -eq 0) "Expected 0 sibilants in Need., got $($needSib.Count)."
    Assert-True ($needsSib.Count -ge 1) "Expected >= 1 sibilant in Needs., got $($needsSib.Count)."
    $phoneticGates++
}

"PASS: Acoustic measurement suite (7/7 gates) + Phonetic classification suite ($phoneticGates gates) passed."
