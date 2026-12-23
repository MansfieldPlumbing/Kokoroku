#requires -Version 7.7
# Every calibrated voice in Kokoroku.psd1: its file belongs to its pack, its levels and height reach the generator, and Heart's
# are untouched. -Tables is the generator's tables.bin. It says nothing about how a voice sounds.
param([Parameter(Mandatory)][string] $Tables, [string] $Assets)
$ErrorActionPreference = 'Stop'; $script:failed = 0
function Assert-Case([string] $Name, [bool] $Pass) { if (!$Pass) { $script:failed++ }; "$($Pass ? 'PASS' : 'FAIL') $Name" }
$source = (Resolve-Path "$PSScriptRoot/../Kokoroku.ps1").Path; . $source; $system = Open-Kokoroku $source $Assets 'Preferred'
$style = Open-KokorokuGeneratorStyle $system ([IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $Tables).Path)); $calibrated = $system.Manifest.VoicePacks.Calibrated
$digest = { param($values) $b = [byte[]]::new(4 * $values.Length); [Buffer]::BlockCopy($values, 0, $b, 0, $b.Length); , [Security.Cryptography.SHA256]::HashData($b) }
$same = { param([byte[]] $a, [byte[]] $b) [Linq.Enumerable]::SequenceEqual($a, $b) }
$text = 'Nobody had touched it since morning, so she stood by the window.'; $heart = Invoke-KokorokuStages $system $text
$ours = [byte[]](Get-KokorokuGeneratorCoefficients $style $heart.Style $heart.F0); $plain = [byte[]]$style.Kernel::Levels($style.Voices[[Convert]::ToHexString((& $digest $heart.Style))], $style.Sites, $style.Steps, $style.Levels, $heart.F0)
Assert-Case 'Heart speaks with the levels as they were learned' (& $same $ours $plain)
$rows = Open-KokorokuVoice $system 'Heart'; $row = [float[]]::new(128); $hit = 0
for ($i = 0; $i -lt 510; $i++) { [Array]::Copy($rows, 128 * $i, $row, 0, 128); if ($style.Calibrated.ContainsKey([BitConverter]::ToInt64((& $digest $row), 0))) { $hit++ } }; Assert-Case 'no row of Heart is another voice''s' ($hit -eq 0)
foreach ($name in $calibrated.Keys | Sort-Object) {
    $rows = Open-KokorokuVoice $system $name; $hit = 0; $sets = [Collections.Generic.HashSet[object]]::new([Collections.Generic.ReferenceEqualityComparer]::Instance)
    for ($i = 0; $i -lt 510; $i++) { [Array]::Copy($rows, 128 * $i, $row, 0, 128); $own = $null; if ($style.Calibrated.TryGetValue([BitConverter]::ToInt64((& $digest $row), 0), [ref]$own)) { $hit++; $null = $sets.Add($own) } }
    Assert-Case "$name is known by all 510 rows, with one set of levels" ($hit -eq 510 -and $sets.Count -eq 1)
    $made = Invoke-KokorokuStages (Select-Kokoroku $system @{ Voice = $name }) $text; $k = [byte[]](Get-KokorokuGeneratorCoefficients $style $made.Style $made.F0)
    $without = [byte[]]$style.Kernel::Levels($style.Voices[[Convert]::ToHexString((& $digest $made.Style))], $style.Sites, $style.Steps, $style.Levels, $made.F0)
    Assert-Case "$name speaks with its own levels" (!(& $same $k $without))
    $height = $calibrated[$name].Height; $off = 0.0; for ($t = 0; $t -lt $made.F0.Length; $t++) { if ($heart.F0[$t] -ge 40) { $off = [Math]::Max($off, [Math]::Abs($made.F0[$t] / $heart.F0[$t] - $height)) } }
    Assert-Case "$name speaks at $height of Heart's height" ($made.F0.Length -eq $heart.F0.Length -and $off -lt 0.0001)
    Assert-Case "$name is offered exactly when it was accepted by ear" (($name -cin $system.Choices().Name) -eq [bool]$calibrated[$name].Heard)
}
Assert-Case 'Heart is offered first' (@($system.Choices())[0].Name -ceq 'Heart')
"$script:failed failed"; exit ($script:failed ? 1 : 0)
