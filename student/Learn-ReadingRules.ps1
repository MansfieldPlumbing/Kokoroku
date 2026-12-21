#requires -Version 7.7
<#
.SYNOPSIS
Learns the reading rules from a word list, in one command, and says how well they read words they never saw.
.DESCRIPTION
Words is a tab-separated list: word, part, the phonemizer's guess, and its readings joined by |. Part 0 proposes rules, part 1
tests them, part 3 is never shown to the learner. Part 2 is sealed: it is counted only with -Open, once, at the end of a line
of work. The parts are divided by family, so that a word and its derivations are never on both sides.
With -Keep, rules a person wrote are weighed first to last after learning, and only those the words bear out go in.
.EXAMPLE
./student/Learn-ReadingRules.ps1 -Kernel StudentLearner.dll -Words words.tsv -Out student/reading-rules.txt
#>
param([Parameter(Mandatory)][string] $Kernel, [Parameter(Mandatory)][string] $Words, [string] $Out, [string[]] $Keep, [int] $Price = 2, [int] $TestPrice = 1, [int] $Threads = 6, [switch] $Open)
$ErrorActionPreference = 'Stop'; [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false); $clock = [Diagnostics.Stopwatch]::StartNew()
$type = [Reflection.Assembly]::LoadFrom((Resolve-Path -LiteralPath $Kernel).Path).GetType('StudentLearner', $true); $learner = $type::new()
$rows = [IO.File]::ReadAllLines((Resolve-Path -LiteralPath $Words).Path); $n = $rows.Count
$word = [string[]]::new($n); $first = [string[]]::new($n); $part = [int[]]::new($n); $guess = [string[]]::new($n); $all = [string[]]::new($n)
for ($i = 0; $i -lt $n; $i++) { $f = $rows[$i].Split("`t"); $word[$i] = $f[0]; $part[$i] = [int]$f[1]; $guess[$i] = $f[2]; $all[$i] = $f[3]; $first[$i] = $f[3].Split('|')[0] }
"lined up $($learner.Align($word, $first, $part, 5)) of $n words with their sounds"
$null = 1..26 | ForEach-Object -ThrottleLimit $Threads -Parallel { ($using:learner).Learn($_, $using:Price, $using:TestPrice) }
foreach ($line in $Keep) { "$line  ->  $($learner.Propose($line))" }
$lines = $learner.Write(); $sure = 0; $count = 0
foreach ($line in $lines) { $f = $line.Split('|'); if ($line[0] -ceq '!' -or $f.Count -lt 2) { continue }; $c = $f[1].Trim().Split(' '); if ($c.Count -ne 4) { continue }; $count++; if ($type::Established([int]$c[0] + [int]$c[2], [int]$c[1] + [int]$c[3])) { $sure++ } }
"$count rules, $sure of them truthy (three sigma), the rest provisional; $([int]$clock.Elapsed.TotalSeconds) s"
# Near leaves out the lighter stress and which weak vowel it is.
$near = { param([string] $s) $s.Replace('ˌ', '').Replace('ᵻ', 'ə').Replace('ɪ', 'ə').Replace('ʌ', 'ə').Replace('ɜ', 'ə').Replace('i', 'ə') }
foreach ($p in $Open ? @(3, 2) : @(3)) {
    $at = [int[]]@(for ($i = 0; $i -lt $n; $i++) { if ($part[$i] -eq $p) { $i } }); if (!$at.Count) { continue }; $read = $learner.ReadAll([string[]]$word[$at]); $right = [int[]]::new(4)
    for ($j = 0; $j -lt $at.Count; $j++) {
        $listed = $all[$at[$j]].Split('|'); $loose = $listed.ForEach({ & $near $_ })
        if ($read[$j] -cin $listed) { $right[0]++ }; if ((& $near $read[$j]) -cin $loose) { $right[1]++ }; if ($guess[$at[$j]] -cin $listed) { $right[2]++ }; if ((& $near $guess[$at[$j]]) -cin $loose) { $right[3]++ }
    }
    '{0} {1} words: exact {2:p1}, near {3:p1}; the guess it replaces: exact {4:p1}, near {5:p1}' -f ($p -eq 2 ? 'sealed' : 'unseen'), $at.Count, ($right[0] / $at.Count), ($right[1] / $at.Count), ($right[2] / $at.Count), ($right[3] / $at.Count)
}
if ($Out) {
    $head = '# Reading rules, written by student/Learn-ReadingRules.ps1. Read student/Learning.md before changing one by hand.', "# price $Price, test price $TestPrice, $count rules, $sure truthy"
    [IO.File]::WriteAllText($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out), ((@($head) + $lines) -join "`n") + "`n", [Text.UTF8Encoding]::new($false))
}
