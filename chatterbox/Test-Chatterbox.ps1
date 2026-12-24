#requires -Version 7.7
<#
.SYNOPSIS
Checks the generator in Chatterbox's form against what Chatterbox's own code made from the same weights, mel and draws.
.DESCRIPTION
-Reference is a folder with vocoder.safetensors, and mel, pitch, start, noise, source and sound as .f32 files (channels by
frames, or samples by harmonics for the noise). Reports the match in decibels: how far the difference is below the sound.
The source sums the pitch over the whole passage, so rounding in a pitch read here adds up. That sound is held to 55 dB.
#>
param([Parameter(Mandatory)][string] $Reference, [string] $Assets, [double] $Least = 90)
$ErrorActionPreference = 'Stop'; $Reference = (Resolve-Path -LiteralPath $Reference).Path
. "$PSScriptRoot/Chatterbox.Generator.ps1"
$read = { param($name) $bytes = [IO.File]::ReadAllBytes("$Reference/$name.f32"); $values = [float[]]::new($bytes.Length / 4); [Buffer]::BlockCopy($bytes, 0, $values, 0, $bytes.Length); , $values }
$match = { param([float[]] $a, [float[]] $b) if ($a.Length -ne $b.Length) { throw "$($a.Length) numbers against $($b.Length)." }
    $signal = 0.0; $off = 0.0; for ($i = 0; $i -lt $a.Length; $i++) { $d = [double]$a[$i] - $b[$i]; $off += $d * $d; $signal += [double]$b[$i] * $b[$i] }; [Math]::Round(10 * [Math]::Log10($signal / [Math]::Max($off, 1e-300)), 1) }
$kokoroku = & "$PSScriptRoot/../Kokoroku.ps1" -Mode Api -Assets $Assets; $generator = Open-ChatterboxGenerator $kokoroku "$Reference/vocoder.safetensors"
$mel = & $read mel; $draws = [pscustomobject]@{ Uniform = & $read start; Harmonic = & $read noise; Extra = [float[]]::new($mel.Length / 80 * 480) }
$pitch = & $generator { param($m) , (Read-ChatterboxPitch $m) } $mel
$clock = [Diagnostics.Stopwatch]::StartNew(); $sound = Invoke-ChatterboxGenerator $generator $mel $null $draws; $clock.Stop()
$again = Invoke-ChatterboxGenerator $generator $mel (& $read pitch) $draws
$result = [pscustomobject]@{ Seconds = $sound.Length / 24000.0; Pitch = & $match $pitch (& $read pitch); Sound = & $match $sound (& $read sound); SoundWithGivenPitch = & $match $again (& $read sound); TimesRealTime = [Math]::Round($sound.Length / 24.0 / $clock.Elapsed.TotalMilliseconds, 2) }
$result | Format-List | Out-String | Write-Host; if ($result.Pitch -lt $Least -or $result.SoundWithGivenPitch -lt $Least -or $result.Sound -lt 55) { throw 'FAIL_CHATTERBOX The generator does not match the reference.' }; 'PASS Chatterbox''s form matches Chatterbox''s own code'
