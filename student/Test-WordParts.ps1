#requires -Version 7.7
<#
.SYNOPSIS
Words built from known parts against the phonemizer's spelling guess, with each kind of failure named and each step timed.
.DESCRIPTION
Every dictionary word is built with its own entry withheld. Families are divided by their root, so no family counts on both sides;
only the Kept side scores. A dictionary reading is the reference, and it has mistakes of its own.
#>
param([Parameter(Mandatory)][string] $PackagePath, [Parameter(Mandatory)][string] $KernelPath, [int] $Every = 6, [string] $MissesPath)
$ErrorActionPreference = 'Stop'; [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
. "$PSScriptRoot/../Kokoroku.ps1"
$package = [Reflection.Assembly]::LoadFrom((Resolve-Path $PackagePath).Path); $kernel = [Reflection.Assembly]::LoadFrom((Resolve-Path $KernelPath).Path).GetType('StudentWordParts', $true)
$shipping = Open-StudentPronunciation $package; $driver = $shipping.Pronounce.Method.DeclaringType; $lexicon = $driver.Assembly.GetType('Lexicon', $true)
$readings = Open-StudentReadings $shipping (Read-StudentReadings ([Text.Encoding]::UTF8.GetString((Read-HeartResource $package 'HeartReadings.tsv'))))
$front = Open-StudentWordParts $readings $lexicon $kernel ([IO.File]::ReadAllLines("$PSScriptRoot/word-pieces.csv")); $words = $front.Words
$script:failed = 0; function Assert-Case([string] $Name, [bool] $Pass) { if (!$Pass) { $script:failed++ }; "$($Pass ? 'PASS' : 'FAIL') $Name" }
function Get-Parts($Word) { if (!$Word.Inner) { return $Word.Text }; $inner = Get-Parts $Word.Inner; if (!$Word.Piece) { return "($inner + $(Get-Parts $Word.Second))" }; $Word.Piece.Before ? "($($Word.Piece.Spelling)- $inner)" : "($inner -$($Word.Piece.Spelling))" }
function Measure-Best([scriptblock] $Act) { $best = 1e9; foreach ($i in 1..15) { $w = [Diagnostics.Stopwatch]::StartNew(); $null = & $Act; $best = [Math]::Min($best, $w.Elapsed.TotalMilliseconds) }; $best }

# The witnesses, in a sentence, each through the whole frontend.
foreach ($word in 'kill', 'killed', 'killing', 'killer', 'killable', 'unkillable', 'unkillability', 'unkillably', 'unkillableness', 'blorptastic') {
    $sentence = "They said $word again."; $result = $front.Pronounce.Invoke($sentence); $token = @($result.Tokens | Where-Object Word -EQ $word)[0]; $was = @($shipping.Pronounce.Invoke($sentence).Tokens | Where-Object Word -EQ $word)[0]; $parse = $words.Compose($word, '01234', 0)
    "{0,-15} was {1} ({2}), now {3} ({4}) {5}; build {6:n3} ms, sentence {7:n3} ms" -f $word, $was.Pron, $was.PronunciationSource, $token.Pron, $token.PronunciationSource, $(if ($parse) { Get-Parts $parse }), (Measure-Best { $words.Held.Clear(); $words.Compose($word, '01234', 0) }), (Measure-Best { $words.Held.Clear(); $front.Pronounce.Invoke($sentence) })
}
Assert-Case 'killable is kill and -able' ((Get-Parts $words.Compose('killable', '01234', 0)) -ceq '(kill -able)')
Assert-Case 'unkillability keeps the sound of kill' (@($front.Pronounce.Invoke('They said unkillability again.').Tokens | Where-Object Word -EQ 'unkillability')[0].Pron.Contains('kˌɪl'))
$same = 0; $plain = 'The photographer left the door open.', 'She said, "Put the onions in first and let them cook until they''re soft."', 'The storm knocked out the power last night.'; foreach ($s in $plain) { $same += $front.Pronounce.Invoke($s).KokoroPhones -ceq $readings.Pronounce.Invoke($s).KokoroPhones }
Assert-Case 'sentences of known words are untouched' ($same -eq $plain.Count)

# Every dictionary word, its own entry withheld.
$weak = [regex]'(?<!ˈ)[ɪʌᵻɐɛə]'; function Get-Even([string] $S) { $weak.Replace(($S.Replace('tʃ', 'ʧ').Replace('dʒ', 'ʤ').Replace('iŋ', 'ɪŋ').Replace('ˌ', '') -creplace '([bdfɡhklmnpstvz])\1', '$1'), 'ə') }
function Get-Bones([string] $S) { (Get-Even $S) -creplace '[ˈAIOWYaeiouæɑɐɒɔəɚɛɜɪʊʌᵻ]', '' }
function Get-Match([string] $Mine, [string[]] $Held) { $level = 0; foreach ($h in $Held) { $h = $kernel::Lone($h); if ($h -ceq $Mine) { return 2 }; if ((Get-Even $h) -ceq (Get-Even $Mine)) { $level = 1 } }; $level }
function Get-Root($Word) { while ($Word.Inner) { $Word = $Word.Inner }; $Word.Text }
function Get-Side([string] $Text) { $h = 7; foreach ($c in $Text.ToCharArray()) { $h = ($h * 31 + [int]$c) % 100003 }; $h % 2 }
$total = 0; $split = 0; $k = 0; $sum = [ordered]@{ Pieces = [int[]]::new(5); Joined = [int[]]::new(5) }; $clock = [double[]]::new(2); $watch = [Diagnostics.Stopwatch]::new(); $miss = [Collections.Generic.List[string]]::new(); $why = @{}
for ($id = 0; $id -lt $lexicon::Count(); $id++) {
    $w = $lexicon::Form($id); if ($w -cnotmatch '^[a-z]{3,}$') { continue }; $total++; if ($w.Length -lt 4) { continue }; $b = $words.Compose($w, '01234', 0); if (!$b) { continue }; $split++
    if ((Get-Side (Get-Root $b)) -ne 1 -or ($k++ % $Every)) { continue }
    $held = [string[]]@($(foreach ($r in 0..4) { $lexicon::Phones($id, $r).Split('|') }) | Where-Object { $_ } | Select-Object -Unique); if (!$held.Count) { continue }
    $words.Held.Clear(); $watch.Restart(); $b = $words.Compose($w, '01234', 0); $clock[0] += $watch.Elapsed.TotalMilliseconds; $watch.Restart(); $guess = @($driver::SoundOut($w, $id)); $clock[1] += $watch.Elapsed.TotalMilliseconds
    $m = Get-Match $b.Sound $held; $g = $guess.Count ? (Get-Match ($kernel::Lone($guess[0])) $held) : 0; $z = $sum[$b.Piece ? 'Pieces' : 'Joined']; $z[0]++; $z[1] += $m -eq 2; $z[2] += $m -ge 1; $z[3] += $g -eq 2; $z[4] += $g -ge 1
    if (!$m) { $true1 = $kernel::Lone($held[0]); $kind = (Get-Bones $true1) -cne (Get-Bones $b.Sound) ? 'other consonants, so probably the wrong parts' : ((Get-Even $true1).Replace('ˈ', '') -ceq (Get-Even $b.Sound).Replace('ˈ', '') ? 'stress moves' : 'vowels or stress change'); $why[$kind]++; $miss.Add("$kind`t$w`t$(Get-Parts $b)`t$($b.Sound)`t$($held -join ' ')") }
}
"{0} entries of three letters or more; {1} split into known parts ({2:p0})" -f $total, $split, ($split / $total)
foreach ($n in $sum.Keys) { $z = $sum[$n]; "{0}, families kept apart, {1} words: parts exact {2:p0}, near {3:p0}; spelling guess exact {4:p0}, near {5:p0}" -f $n, $z[0], ($z[1] / $z[0]), ($z[2] / $z[0]), ($z[3] / $z[0]), ($z[4] / $z[0]) }
"misses: $(($why.GetEnumerator() | Sort-Object Value -Descending | ForEach-Object { "$($_.Name) $($_.Value)" }) -join '; ')"
"each word: parts {0:n3} ms from nothing held, spelling guess {1:n3} ms with the word withheld from its learning" -f ($clock[0] / $k * $Every), ($clock[1] / $k * $Every)
Assert-Case 'parts beat the guess on both kinds' (@($sum.Keys | Where-Object { $sum[$_][2] -le $sum[$_][4] }).Count -eq 0)
if ($MissesPath) { [IO.File]::WriteAllLines([IO.Path]::GetFullPath($MissesPath), $miss) }

# Whether the rest of the voice can say what the parts make.
$kernelA = [Reflection.Assembly]::Load((Read-HeartResource $package 'StudentProsody.dll')).GetType('StudentAcousticField', $true); $clockA = [Reflection.Assembly]::Load((Read-HeartResource $package 'StudentTiming.dll')).GetType('StudentTiming', $true); $model = Open-StudentHeart $package; $table = Read-StudentTimingTable (Read-HeartResource $package 'TimingContext')
$said = 0; $tries = 'That rumor is unkillable, and so is its unkillability.', 'The plan was unworkably vague.', 'Is this file downloadable?', 'She is an overthinker.', 'We relabeled the misfiled folders.', 'His rewatchability score was low.', 'It was a jawdroppingly slow download.'
foreach ($s in $tries) { $r = $front.Pronounce.Invoke($s); $built = @($r.WordParts | ForEach-Object { "$($_.Word) was $($_.Was) now $($_.Spoken)" }) -join ', '; try { $null = Invoke-StudentTimingCandidate $kernelA $clockA $model $table $front $s; $said++; "SAID $s [$built]" } catch { "REFUSED $s [$built] $($_.Exception.Message)" } }
"$said of $($tries.Count) sentences reached the generator's inputs"
"$script:failed failed"; if ($script:failed) { exit 1 }
