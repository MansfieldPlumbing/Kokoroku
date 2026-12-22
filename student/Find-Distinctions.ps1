#requires -Version 7.7
<#
.SYNOPSIS
Lets StudentDiscovery look for distinctions in a table of facts, and writes down what it kept, what it put to sleep, and why.
.DESCRIPTION
Facts is a file with a 4 byte length, that many bytes of JSON (rows, sources, what happened, and each fact's name, how it is asked and
the names of its values, and points when something is already believed), then the part of each source, the source of each row (4 bytes), whether it happened, the facts by row, and those points (4 bytes).
Part 0 proposes, part 1 tests, part 3 is never shown to it. Part 2 is sealed: it is counted only with -Open, once, at the end of a
line of work. It knows nothing about speech, so any table of things that happened or did not will do. See student/ContextTypes.md.
.EXAMPLE
./student/Find-Distinctions.ps1 -Kernel StudentDiscovery.dll -Facts breath.facts -Out found.txt
#>
param([Parameter(Mandatory)][string] $Kernel, [Parameter(Mandatory)][string] $Facts, [string] $Out, [int] $Seconds = 300, [int] $Least = 300, [double] $Price = 12, [double] $Sigma = 3, [int] $Refusals = 40, [switch] $Open)
$ErrorActionPreference = 'Stop'; [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false); $clock = [Diagnostics.Stopwatch]::StartNew()
$type = [Reflection.Assembly]::LoadFrom((Resolve-Path -LiteralPath $Kernel).Path).GetType('StudentDiscovery', $true)
$file = [IO.File]::OpenRead((Resolve-Path -LiteralPath $Facts).Path); $take = { param([int] $n) $b = [byte[]]::new($n); $file.ReadExactly($b, 0, $n); , $b }
try {
    $about = [Text.Encoding]::UTF8.GetString((& $take ([BitConverter]::ToInt32((& $take 4), 0)))) | ConvertFrom-Json; $k = $about.facts.Count
    $part = & $take $about.sources; $raw = & $take (4 * $about.rows); $source = [int[]]::new($about.rows); [Buffer]::BlockCopy($raw, 0, $source, 0, $raw.Length); $happened = & $take $about.rows; $fact = & $take ($k * $about.rows)
    $points = if ($about.points) { $raw = & $take (4 * $about.rows); $f = [float[]]::new($about.rows); [Buffer]::BlockCopy($raw, 0, $f, 0, $raw.Length); , $f }
} finally { $file.Dispose() }
$learner = $type::new($k, $fact, $happened, $source, $part, [bool[]]@($about.facts.ForEach({ $_.ask -ceq 'most' })))
if ($points) { $learner.Begin($points) }; $begin = @{}; foreach ($p in 1, 2, 3) { $begin[$p] = $learner.Judge($p)[0] }
$say = { param([int] $d) $tests = @(for ($e = $d; $e -ge 0; $e = $learner.First[$e]) { $f = $about.facts[$learner.Which[$e]]; $v = $learner.Value[$e]; $f.ask -ceq 'most' ? "$($f.name) at most $v" : "$($f.name) is $($f.values[$v])" }); [Array]::Reverse($tests); $tests -join '; ' }
$asleep = [Collections.Generic.List[string]]::new(); $row = 0
while ($clock.Elapsed.TotalSeconds -lt $Seconds -and $row -lt $Refusals) {
    $did = $learner.Step($Least, $Price, $Sigma); if ($did -lt 0) { break }
    if ($did) { $row = 0; if ($learner.Kept % 10 -eq 0) { $learner.Settle(1) }; if ($learner.Kept -ge 1000) { break } }
    else { $row++; $d = $learner.Kept; $asleep.Add(('{0:n1} | {1:n1} | {2}' -f $learner.Sigma[$d], $learner.Gain[$d], (& $say $d))) }
}
$learner.Settle(3)
$lines = @(for ($d = 0; $d -lt $learner.Kept; $d++) { '{0} | {1:+0.00;-0.00} | {2:n1} | {3:n2} | {4} | {5}' -f $d, $learner.Adds[$d], $learner.Sigma[$d], $learner.Gain[$d], $learner.Seen[$d], (& $say $d) })
$heard = foreach ($p in $Open ? @(1, 3, 2) : @(1, 3)) { $j = $learner.Judge($p); '{0}: log loss {1:n4}, {2:n4} before, {3:n4} knowing only how often; {4:n0} rows' -f ('', 'tested', 'sealed', 'unseen')[$p], $j[0], $begin[$p], $j[1], $j[2] }
$head = "# What makes it more or less likely that $($about.what). Found by student/Find-Distinctions.ps1, in the order it found them.", ('# {0} kept, {1} put to sleep, {2} s. Start {3:n2} points.' -f $learner.Kept, $asleep.Count, [int]$clock.Elapsed.TotalSeconds, $learner.Start), ($heard.ForEach({ "# $_" }) -join "`n"), '# number | points | sigma among those who tested it | bits saved over 1,000 rows | how many tested it | when'
$head; $lines
if ($Out) { [IO.File]::WriteAllText($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out), ((@($head) + $lines + '# asleep: sigma | bits | when' + @(foreach ($a in $asleep) { "# $a" })) -join "`n") + "`n", [Text.UTF8Encoding]::new($false)) }
