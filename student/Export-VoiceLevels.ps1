#requires -Version 7.7
<#
.SYNOPSIS
One voice's calibration file for Kokoroku.psd1's VoicePacks.Calibrated, from what Measure-VoiceLevels.ps1 measured.
.DESCRIPTION
Heart's levels model never sees the voice. This keeps the model and moves only its constant: for every channel, the average miss
of the voice's measured levels, in units that make Heart's own measurement agree with her model. The file is 'KVL1', the constants
(log variance, then mean in deviations) as float32, then a key for each of the pack's 510 rows, the first 8 bytes of the row's
SHA-256, by which the generator's coefficients know whose levels to use.
-Constants takes them from a whole levels file (12 rows, as student/heart-levels.f32) in place of measuring, for one already approved.
.EXAMPLE
./student/Export-VoiceLevels.ps1 -Voice af_nova -Measured <assets>/voices-eq
#>
param([Parameter(Mandatory)][string] $Voice, [string] $Measured, [string] $Constants, [string] $OutputPath, [string] $Assets)
$ErrorActionPreference = 'Stop'; if (!$Measured -eq !$Constants) { throw 'Give -Measured or -Constants.' }
$system = & "$PSScriptRoot/../Kokoroku.ps1" -Mode Api -Assets $Assets
if (!$system.Manifest.VoicePacks.SHA256.ContainsKey($Voice)) { throw "Kokoroku.psd1 names no voice pack $Voice." }
if ($system.Check("Pack:$Voice") -cne 'Here') { throw "The pack of $Voice is $($system.Check("Pack:$Voice"))." }
function Read-Floats([string] $Path) { $raw = [IO.File]::ReadAllBytes($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)); $values = [float[]]::new($raw.Length / 4); [Buffer]::BlockCopy($raw, 0, $values, 0, $raw.Length); , $values }
class VoiceLevelsFit {
    # Rows of a measurement: six passage numbers, then every channel's mean, then every variance.
    static [float[]] Fit([float[]] $w, [float[]] $heart, [float[]] $voice) {
        [int] $c = [int]($w.Length / 12); [int] $row = 6 + 2 * $c; [float[]] $out = [float[]]::new(2 * $c)
        if ($heart.Length % $row -or $voice.Length % $row -or !$heart.Length -or !$voice.Length) { throw 'The measurements are for another generator.' }
        [int] $nh = [int]($heart.Length / $row); [int] $nv = [int]($voice.Length / $row)
        for ([int] $ch = 0; $ch -lt $c; $ch++) {
            [double] $k = 0
            for ([int] $i = 0; $i -lt $nh; $i++) { [double] $a = 0; for ([int] $j = 0; $j -lt 6; $j++) { $a += [double]$heart[$i * $row + $j] * $w[2 * $j * $c + $ch] }; $k += $a - [Math]::Log([double]$heart[$i * $row + 6 + $c + $ch]) }
            $k /= $nh; [double] $dv = 0; [double] $ds = 0
            for ([int] $i = 0; $i -lt $nv; $i++) {
                [double] $a = 0; [double] $s = 0; for ([int] $j = 0; $j -lt 6; $j++) { [double] $t = $voice[$i * $row + $j]; $a += $t * $w[2 * $j * $c + $ch]; $s += $t * $w[(2 * $j + 1) * $c + $ch] }
                [double] $v = $voice[$i * $row + 6 + $c + $ch]; $dv += [Math]::Log($v) + $k - $a; $ds += $voice[$i * $row + 6 + $ch] / [Math]::Sqrt($v) - $s
            }
            $out[$ch] = [float]($w[$ch] + $dv / $nv); $out[$c + $ch] = [float]($w[$c + $ch] + $ds / $nv)
        }
        return $out
    }
}
$heart = Read-Floats $system.Where('HeartLevels'); $channels = $heart.Length / 12
$made = if ($Constants) { $all = Read-Floats $Constants; if ($all.Length -ne $heart.Length) { throw 'The levels are for another generator.' }
    for ($i = 2 * $channels; $i -lt $all.Length; $i++) { if ($all[$i] -ne $heart[$i]) { throw 'Those levels change more than the constant.' } }; , [float[]]$all[0..(2 * $channels - 1)] }
    else { , [VoiceLevelsFit]::Fit($heart, (Read-Floats "$Measured/Heart-levels.f32"), (Read-Floats "$Measured/$Voice-levels.f32")) }
foreach ($x in $made) { if (![float]::IsFinite($x)) { throw 'A level is not a number.' } }
$rows = & { . "$PSScriptRoot/../Kokoroku.ps1"; , (Open-KokorokuVoice $system $Voice) }
$bytes = [byte[]]::new(4 + 4 * $made.Length + 510 * 8); [Text.Encoding]::ASCII.GetBytes('KVL1').CopyTo($bytes, 0); [Buffer]::BlockCopy($made, 0, $bytes, 4, 4 * $made.Length)
$row = [byte[]]::new(512); for ($i = 0; $i -lt 510; $i++) { [Buffer]::BlockCopy($rows, 512 * $i, $row, 0, 512); [Array]::Copy([Security.Cryptography.SHA256]::HashData($row), 0, $bytes, 4 + 4 * $made.Length + 8 * $i, 8) }
if (!$OutputPath) { $OutputPath = "$PSScriptRoot/voices/$Voice.f32" }; $to = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputPath)
[IO.File]::WriteAllBytes($to, $bytes); [pscustomobject]@{ Voice = $Voice; File = $to; Bytes = $bytes.Length; SHA256 = (Get-FileHash -LiteralPath $to).Hash }
