using module ./StudentAcousticObserver.psm1
#requires -Version 7.7
param(
    [string] $PilotBaselineWav = ''
)
$ErrorActionPreference = 'Stop'

function Assert-True([bool]$Condition, [string]$Message) {
    if (-not $Condition) { throw "Assertion failed: $Message" }
}

# 1. Sample-rate guard (< 16 kHz rejected)
$rejected8k = $false
try {
    $null = Measure-StudentAcousticWave -Samples ([float[]]::new(2000)) -SampleRate 8000
} catch {
    $rejected8k = $true
}
Assert-True $rejected8k 'Expected sample rate < 16000 Hz to be rejected.'

# 2. Absolute silence / -75 dBFS noise must NOT be normalized into frication
$sr = 24000
$rng = [Random]::new(17)
$quiet = [float[]]::new($sr)
for ($i = 0; $i -lt $sr; $i++) {
    $quiet[$i] = [float](1.8e-4 * (2.0 * $rng.NextDouble() - 1.0))
}
$obsQuiet = Measure-StudentAcousticWave -Samples $quiet -SampleRate $sr
Assert-True ($obsQuiet.Events.Count -eq 0) "Expected 0 non-silence events on -75 dBFS noise, got $($obsQuiet.Events.Count)."
foreach ($fr in $obsQuiet.Frames) {
    Assert-True ($fr.PredictedClass -eq [StudentAcousticClass]::Silence) "Expected Silence on -75 dBFS noise, got $($fr.PredictedClass)."
}

# 3. Pure 440 Hz tone -> VowelNasal, centroid ~ 440 Hz
$s440 = [float[]]::new($sr)
for ($i = 0; $i -lt $sr; $i++) { $s440[$i] = [float](0.2 * [Math]::Sin(2.0 * [Math]::PI * 440.0 * $i / $sr)) }
$obs440 = Measure-StudentAcousticWave -Samples $s440 -SampleRate $sr
$f440 = $obs440.Frames[10]
Assert-True ([Math]::Abs($f440.SpectralCentroidHz - 440.0) -lt 2.0) "Expected 440 Hz centroid, got $($f440.SpectralCentroidHz)."
Assert-True ($f440.BandLowRatio -gt 0.99) "Expected BandLowRatio > 0.99, got $($f440.BandLowRatio)."
Assert-True ($f440.PredictedClass -eq [StudentAcousticClass]::VowelNasal) "Expected VowelNasal for 440 Hz, got $($f440.PredictedClass)."

# 4. Pure 7000 Hz tone -> FricativeSibilant, centroid ~ 7000 Hz
$s7000 = [float[]]::new($sr)
for ($i = 0; $i -lt $sr; $i++) { $s7000[$i] = [float](0.2 * [Math]::Sin(2.0 * [Math]::PI * 7000.0 * $i / $sr)) }
$obs7000 = Measure-StudentAcousticWave -Samples $s7000 -SampleRate $sr
$f7000 = $obs7000.Frames[10]
Assert-True ([Math]::Abs($f7000.SpectralCentroidHz - 7000.0) -lt 2.0) "Expected 7000 Hz centroid, got $($f7000.SpectralCentroidHz)."
Assert-True ($f7000.BandSibilantRatio -gt 0.99) "Expected BandSibilantRatio > 0.99, got $($f7000.BandSibilantRatio)."
Assert-True ($f7000.PredictedClass -eq [StudentAcousticClass]::FricativeSibilant) "Expected FricativeSibilant for 7000 Hz, got $($f7000.PredictedClass)."

# 5. Stop/burst onset from silence -> StopRelease followed by aperiodic frication
$burst = [float[]]::new($sr)
for ($i = [int](0.3 * $sr); $i -lt [int](0.45 * $sr); $i++) {
    $burst[$i] = [float](0.08 * (2.0 * $rng.NextDouble() - 1.0))
}
$obsBurst = Measure-StudentAcousticWave -Samples $burst -SampleRate $sr
$hasStop = @($obsBurst.Events | Where-Object Kind -eq ([StudentAcousticClass]::StopRelease)).Count -ge 1
Assert-True $hasStop 'Expected StopRelease event at noise burst onset.'

# 6. 48 kHz multi-rate support (auto-scales FFT to 2048 >= 1200)
$s48k = [float[]]::new(48000)
for ($i = 0; $i -lt 48000; $i++) { $s48k[$i] = [float](0.2 * [Math]::Sin(2.0 * [Math]::PI * 440.0 * $i / 48000.0)) }
$obs48k = Measure-StudentAcousticWave -Samples $s48k -SampleRate 48000
Assert-True ([Math]::Abs($obs48k.Frames[10].SpectralCentroidHz - 440.0) -lt 2.0) 'Expected 440 Hz centroid at 48 kHz.'

# 7. Determinism
$obs440b = Measure-StudentAcousticWave -Samples $s440 -SampleRate $sr
Assert-True ($obs440.Frames[10].SpectralCentroidHz -eq $obs440b.Frames[10].SpectralCentroidHz) 'Expected deterministic centroid.'
Assert-True ($obs440.Frames[10].Periodicity -eq $obs440b.Frames[10].Periodicity) 'Expected deterministic periodicity.'

# 8. Optional procedural baseline WAV check
if ($PilotBaselineWav -and (Test-Path -LiteralPath $PilotBaselineWav)) {
    $obsBase = Open-StudentAcousticWaveObservation -Path $PilotBaselineWav
    $tailSib = @($obsBase.Events | Where-Object { $_.Kind -eq [StudentAcousticClass]::FricativeSibilant -and $_.StartSeconds -ge 1.40 -and $_.EndSeconds -le 1.55 })
    Assert-True ($tailSib.Count -eq 1) "Expected 1 spurious tail sibilant in procedural baseline, got $($tailSib.Count)."
    Assert-True ($tailSib[0].MeanCentroidHz -gt 6000.0) "Expected tail sibilant centroid > 6000 Hz, got $($tailSib[0].MeanCentroidHz)."
}

"PASS: StudentAcousticObserver regression suite (7 core gates$(if($PilotBaselineWav){' + baseline defect gate'})) passed."
