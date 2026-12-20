#requires -Version 7.7
<#
.SYNOPSIS
Finds rules that mend the disagreements between what a system says and what an independent source observed.
.DESCRIPTION
Knows nothing about English. Each input row is one observation, tab separated with a header:
  key       what was observed                     family    rows that must stay on one side of the division
  observed  what the source gives                 said      what the system gives
  about     space-separated facts about the thing reading   space-separated facts about how the source was read
  otherwise what else the source could be read to give, separated by |. It may be left out.
The families are divided three ways. Rules are proposed on one half, tested on a quarter, and the last quarter is
sealed until -OpenSealed. A rule is a condition (one fact, or two) and the value it gives. Rules apply in the order
they were admitted and a later one wins, so an exception is a rule admitted after the one it corrects.

Round by round: set agreements aside; take the condition that mends the most of what is left; test it; admit or
reject it, and write down why. The cases that contradict an admitted rule propose the next, narrower conditions.
If those cases share a fact about the reading far more often than the rest, the reading is suspect. That does not discredit
the observations: their interpretation is InsufficientEvidence, every candidate is kept, and the rules are found again without
them. At the end those rules judge each withheld observation by itself. One is Resolved when a rule covers it and gives exactly
one of its candidates. The rest stay undecided. A resolved one is never counted as evidence for the rule that resolved it.
Each rule must also still earn its place without the others.

Every verdict is appended to the journal. A stopped run carries on from it. This is acquisition, outside deployment.
.PARAMETER Price
How many more observations a rule must mend than it breaks, in the half it was proposed on.
.PARAMETER Deeper
When single facts have nothing more to propose, the cases left over propose pairs of the facts they share.
.PARAMETER Shuffle
Deals the observed values out at random, as a check that the procedure finds nothing where there is nothing.
#>
param(
    [Parameter(Mandatory)][string] $Observations, [Parameter(Mandatory)][string] $Journal,
    [int] $Price = 8, [double] $Share = 0.9, [int] $Support = 20, [int] $Budget = 250, [switch] $OpenSealed, [switch] $Shuffle, [switch] $Deeper
)
$ErrorActionPreference = 'Stop'

class Relationship {
    [string[]] $When; [string] $Gives
    [int] $Covered; [int] $Right; [int] $Mends; [int] $Breaks
    [int] Net() { return $this.Mends - $this.Breaks }
    [string] Name() { return ($this.When -join ' & ') + ' => ' + $this.Gives }
}

class Inquiry {
    [string[]] $Key; [string[]] $Observed; [string[]] $Said; [string[]] $Now; [int[]] $Part
    [object[]] $About; [object[]] $Reading; [object[]] $Otherwise; [bool[]] $Undecided
    # fact -> the rows it holds for, by part: 0 proposes, 1 tests, 2 is sealed
    [Collections.Generic.Dictionary[string, Collections.Generic.List[int]][]] $Rows

    static [int] PartOf([string] $family) {
        [uint32] $h = 2166136261; foreach ($c in $family.ToCharArray()) { $h = [uint32](([uint64]($h -bxor [int]$c) * 16777619) -band 0xFFFFFFFFL) }
        $h = $h -bxor ($h -shr 15); return @(0, 0, 1, 2)[$h % 4]
    }

    Inquiry([string[]] $lines, [bool] $shuffle) {
        $n = $lines.Count - 1
        $this.Key = [string[]]::new($n); $this.Observed = [string[]]::new($n); $this.Said = [string[]]::new($n); $this.Part = [int[]]::new($n)
        $this.About = [object[]]::new($n); $this.Reading = [object[]]::new($n); $this.Otherwise = [object[]]::new($n); $this.Undecided = [bool[]]::new($n)
        $this.Rows = @(1..3 | ForEach-Object { [Collections.Generic.Dictionary[string, Collections.Generic.List[int]]]::new([StringComparer]::Ordinal) })
        for ($i = 0; $i -lt $n; $i++) {
            $f = $lines[$i + 1].Split("`t"); $this.Key[$i] = $f[0]; $this.Observed[$i] = $f[2]; $this.Said[$i] = $f[3]; $this.Part[$i] = [Inquiry]::PartOf($f[1])
            $this.About[$i] = $f[4].Split(' ', [StringSplitOptions]::RemoveEmptyEntries); $this.Reading[$i] = $f[5].Split(' ', [StringSplitOptions]::RemoveEmptyEntries)
            $this.Otherwise[$i] = $f.Count -gt 6 ? $f[6].Split('|', [StringSplitOptions]::RemoveEmptyEntries) : [string[]]@()
            $index = $this.Rows[$this.Part[$i]]
            foreach ($fact in $this.About[$i]) { $list = $null; if (!$index.TryGetValue($fact, [ref]$list)) { $list = [Collections.Generic.List[int]]::new(); $index[$fact] = $list }; $list.Add($i) }
        }
        if ($shuffle) { [Random]::new(1).Shuffle($this.Observed) }
        $this.Now = $this.Said.Clone()
    }

    [int[]] Where([string[]] $when, [int] $part) {
        $list = $null; if (!$this.Rows[$part].TryGetValue($when[0], [ref]$list)) { return @() }
        $out = [Collections.Generic.List[int]]::new()
        foreach ($i in $list) { if (!$this.Undecided[$i] -and ($when.Count -eq 1 -or $this.About[$i] -ccontains $when[1])) { $out.Add($i) } }
        return $out.ToArray()
    }

    # What the condition's rows are mostly observed to be, or nothing when they do not agree enough.
    [string] Usual([int[]] $where, [double] $share) {
        $count = @{}; $top = ''; foreach ($i in $where) { $v = $this.Observed[$i]; $count[$v]++; if (!$top -or $count[$v] -gt $count[$top]) { $top = $v } }
        if ($top -and $count[$top] -ge $share * $where.Count) { return $top } else { return '' }
    }

    [Relationship] Measure([string[]] $when, [string] $gives, [int] $part) {
        $r = [Relationship]::new(); $r.When = $when; $r.Gives = $gives
        foreach ($i in $this.Where($when, $part)) {
            $r.Covered++; $hit = $this.Observed[$i] -ceq $gives; $was = $this.Now[$i] -ceq $this.Observed[$i]
            if ($hit) { $r.Right++; if (!$was) { $r.Mends++ } } elseif ($was) { $r.Breaks++ }
        }
        return $r
    }

    [void] Apply([string[]] $when, [string] $gives) { foreach ($p in 0, 1, 2) { foreach ($i in $this.Where($when, $p)) { $this.Now[$i] = $gives } } }
    # The same, and keeps the standing of every single-fact condition exact by visiting only the rows that changed.
    [void] Apply([string[]] $when, [string] $gives, [Collections.Generic.Dictionary[string, Relationship]] $single) {
        foreach ($i in $this.Where($when, 0)) {
            $was = $this.Now[$i] -ceq $this.Observed[$i]; $is = $gives -ceq $this.Observed[$i]; if ($was -eq $is) { continue }
            $r = $null; foreach ($fact in $this.About[$i]) { if ($single.TryGetValue($fact, [ref]$r)) { if ($this.Observed[$i] -ceq $r.Gives) { $r.Mends += $is ? -1 : 1 } else { $r.Breaks += $is ? 1 : -1 } } }
        }
        $this.Apply($when, $gives)
    }
    [void] Replay([Relationship[]] $rules) { $this.Now = $this.Said.Clone(); foreach ($r in $rules) { $this.Apply($r.When, $r.Gives) } }
    [int[]] Score([int] $part) { $n = 0; $a = 0; $b = 0; for ($i = 0; $i -lt $this.Key.Count; $i++) { if ($this.Part[$i] -eq $part -and !$this.Undecided[$i]) { $n++; $a += $this.Said[$i] -ceq $this.Observed[$i]; $b += $this.Now[$i] -ceq $this.Observed[$i] } }; return @($n, $a, $b) }

    # Facts about the reading that are far commoner among contradictions than elsewhere, in the half that proposes.
    [string[]] Suspects([Relationship[]] $rules) {
        $bad = @{}; $good = @{}; $nb = 0; $ng = 0; $seen = [Collections.Generic.HashSet[int]]::new()
        foreach ($r in $rules) { foreach ($i in $this.Where($r.When, 0)) {
            if (!$seen.Add($i)) { continue }
            if ($this.Now[$i] -ceq $this.Observed[$i]) { $ng++; foreach ($x in $this.Reading[$i]) { $good[$x]++ } } else { $nb++; foreach ($x in $this.Reading[$i]) { $bad[$x]++ } }
        } }
        return @(foreach ($x in $bad.Keys) { if ($bad[$x] -ge 8 -and $bad[$x] / $nb -ge 5 * ([int]$good[$x] + 1) / ($ng + 1)) { $x } })
    }

    # What the rules give a row, withheld or not; nothing when no rule covers it.
    [string] Judge([int] $i, [Relationship[]] $rules) { $v = ''; foreach ($r in $rules) { if ($this.About[$i] -ccontains $r.When[0] -and ($r.When.Count -eq 1 -or $this.About[$i] -ccontains $r.When[1])) { $v = $r.Gives } }; return $v }
    [int] Withhold([string] $fact) { $n = 0; for ($i = 0; $i -lt $this.Key.Count; $i++) { if (!$this.Undecided[$i] -and $this.Reading[$i] -ccontains $fact) { $this.Undecided[$i] = $true; $n++ } }; return $n }
}

$watch = [Diagnostics.Stopwatch]::StartNew(); $Journal = [IO.Path]::GetFullPath($Journal)
$q = [Inquiry]::new([IO.File]::ReadAllLines([IO.Path]::GetFullPath($Observations)), $Shuffle)
$rules = [Collections.Generic.List[Relationship]]::new(); $closed = [Collections.Generic.HashSet[string]]::new(); $narrowed = [Collections.Generic.HashSet[string]]::new(); $done = $false
function Write-Verdict([string] $Verdict, [string] $Name, [Relationship] $Proposed, [Relationship] $Tested, [string] $Why) {
    $cell = { param($r) $r ? "$($r.Covered)`t$($r.Right)`t$($r.Mends)`t$($r.Breaks)" : "`t`t`t" }
    [IO.File]::AppendAllText($Journal, "$Verdict`t$Name`t$(& $cell $Proposed)`t$(& $cell $Tested)`t$Why`n")
}
function ConvertFrom-Name([string] $Name) { $at = $Name.LastIndexOf(' => '); $r = [Relationship]::new(); $r.When = $Name.Substring(0, $at).Split(' & '); $r.Gives = $Name.Substring($at + 4); $r }

# The journal is the state. The first line pins the observations and the settings it belongs to.
$pin = "pin`t$((Get-FileHash $Observations).Hash)`t$Price $Share $Support $Shuffle$($Deeper ? ' deeper' : '')"
if ([IO.File]::Exists($Journal)) {
    $past = [IO.File]::ReadAllLines($Journal); if ($past[0] -cne $pin) { throw 'The journal belongs to other observations or settings.' }
    foreach ($line in $past | Select-Object -Skip 1) {
        $f = $line.Split("`t")
        switch ($f[0]) {
            'admit' { $rules.Add((ConvertFrom-Name $f[1])); $null = $closed.Add($f[1]) }
            'reject' { $null = $closed.Add($f[1]) }
            'InsufficientEvidence' { $null = $q.Withhold($f[1]); $rules.Clear(); $closed.Clear(); $narrowed.Clear() }
            'drop' { $null = $rules.RemoveAll([Predicate[Relationship]] { param($r) $r.Name() -ceq $f[1] }) }
            'end' { $done = $true }
        }
    }
    $q.Replay($rules)
} else { [IO.File]::WriteAllText($Journal, "$pin`n") }

function Get-Conditions {
    # Single facts that hold often enough and agree enough. Fixed until an observation is withheld.
    foreach ($fact in $q.Rows[0].Keys) { if ($q.Rows[0][$fact].Count -lt $Support) { continue }; $where = $q.Where(@($fact), 0); if ($where.Count -lt $Support) { continue }; $v = $q.Usual($where, $Share); if ($v) { $r = [Relationship]::new(); $r.When = @($fact); $r.Gives = $v; $r } }
}
function Get-Narrower([Relationship] $Rule) {
    # The cases that contradict a rule propose what else must hold.
    $count = @{}; foreach ($i in $q.Where($Rule.When, 0)) { if ($q.Now[$i] -cne $q.Observed[$i]) { foreach ($x in $q.About[$i]) { $count[$x]++ } } }
    foreach ($x in $count.Keys) {
        if ($count[$x] -lt $Price -or $Rule.When -ccontains $x) { continue }
        $when = @($Rule.When[0], $x); $where = $q.Where($when, 0); $v = $q.Usual($where, $Share); if ($v -and $v -cne $Rule.Gives) { $r = [Relationship]::new(); $r.When = $when; $r.Gives = $v; $r }
    }
}

function Get-Deeper {
    $count = [Collections.Generic.Dictionary[string, int]]::new([StringComparer]::Ordinal)
    foreach ($fact in $q.Rows[0].Keys) { foreach ($i in $q.Rows[0][$fact]) {
        if ($q.Undecided[$i] -or $q.Now[$i] -ceq $q.Observed[$i]) { continue }
        foreach ($x in $q.About[$i]) { if ([string]::CompareOrdinal($fact, $x) -lt 0) { $n = 0; $null = $count.TryGetValue("$fact & $x", [ref]$n); $count["$fact & $x"] = $n + 1 } }
    } }
    foreach ($pair in $count.Keys) { if ($count[$pair] -lt $Price) { continue }; $when = $pair.Split(' & '); $where = $q.Where($when, 0); $v = $q.Usual($where, $Share); if ($v) { $r = [Relationship]::new(); $r.When = $when; $r.Gives = $v; $r } }
}

$pool = [Collections.Generic.Dictionary[string, Relationship]]::new([StringComparer]::Ordinal); $single = [Collections.Generic.Dictionary[string, Relationship]]::new([StringComparer]::Ordinal)
function Open-Pool { $pool.Clear(); $single.Clear(); foreach ($r in Get-Conditions) { $m = $q.Measure($r.When, $r.Gives, 0); $pool[$m.Name()] = $m; $single[$r.When[0]] = $m }; $narrowed.Clear() }
if (!$done) { Open-Pool }
$deepened = $false; $fresh = $false # a run always adds a verdict before it stops, however small its budget
while (!$done) {
    if ($fresh -and $watch.Elapsed.TotalSeconds -gt $Budget) { "Stopped at the budget with $($rules.Count) rules. Run it again to carry on."; return }
    foreach ($r in $rules) { if ($narrowed.Add($r.Name())) { foreach ($x in Get-Narrower $r) { $pool[$x.Name()] = $x } } }
    $best = $null
    foreach ($r in $pool.Values) {
        if ($closed.Contains($r.Name())) { continue }
        $m = $r.When.Count -eq 1 ? $r : $q.Measure($r.When, $r.Gives, 0)
        # Between conditions that mend as much, the one that covers more says more.
        if ($m.Net() -ge $Price -and (!$best -or $m.Net() -gt $best.Net() -or ($m.Net() -eq $best.Net() -and ($m.Covered -gt $best.Covered -or ($m.Covered -eq $best.Covered -and [string]::CompareOrdinal($m.Name(), $best.Name()) -lt 0))))) { $best = $m }
    }
    $fresh = $true
    if ($best) {
        $name = $best.Name(); $null = $closed.Add($name); $t = $q.Measure($best.When, $best.Gives, 1)
        $why = if ($t.Right -lt ($Share - 0.05) * $t.Covered) { 'holds less often where it was not proposed' } elseif ($t.Net() -lt $Price / 4) { 'mends too little where it was not proposed' } else { '' }
        if ($why) { Write-Verdict reject $name $best $t $why } else { Write-Verdict admit $name $best $t ''; $rules.Add($best); $q.Apply($best.When, $best.Gives, $single) }
        continue
    }
    # Nothing left to propose. First question the reading, then each rule.
    $suspect = @($q.Suspects($rules) | Sort-Object)
    if ($suspect) {
        foreach ($x in $suspect) { $n = $q.Withhold($x); Write-Verdict InsufficientEvidence $x $null $null "$n observations read this way contradict the rules far more than the rest" }
        $rules.Clear(); $closed.Clear(); $q.Replay($rules); Open-Pool; $deepened = $false; continue
    }
    if ($Deeper -and !$deepened) { $deepened = $true; $before = $pool.Count; foreach ($x in Get-Deeper) { $pool[$x.Name()] = $x }; if ($pool.Count -gt $before) { continue } }
    $dropped = $false
    foreach ($r in @($rules)) {
        $with = $q.Score(0)[2] + $q.Score(1)[2]; $q.Replay(@($rules | Where-Object { $_ -ne $r })); $without = $q.Score(0)[2] + $q.Score(1)[2]
        if ($with - $without -lt $Price) { $null = $rules.Remove($r); $dropped = $true; Write-Verdict drop $r.Name() $null $null "the other rules do all but $($with - $without) of its work" } else { $q.Replay($rules) }
    }
    $q.Replay($rules); Write-Verdict end '' $null $null ''; $done = $true
}

foreach ($r in $rules) { $m = $q.Measure($r.When, $r.Gives, 0); $t = $q.Measure($r.When, $r.Gives, 1); [pscustomobject]@{ Rule = $r.Name(); Proposed = "$($m.Right) of $($m.Covered)"; Tested = "$($t.Right) of $($t.Covered)" } }
foreach ($p in $OpenSealed ? @(0, 1, 2) : @(0, 1)) { $s = $q.Score($p); '{0}: {1} observations, agreed {2:p1}, now {3:p1}, {4} left over' -f ('proposed on', 'tested on', 'sealed')[$p], $s[0], ($s[1] / $s[0]), ($s[2] / $s[0]), ($s[0] - $s[2]) }
$verdicts = [IO.File]::ReadAllLines($Journal) | ForEach-Object { $_.Split("`t")[0] } | Group-Object -AsHashTable
"verdicts: $(('admit', 'reject', 'InsufficientEvidence', 'drop' | ForEach-Object { "$_ $(@($verdicts[$_]).Where({ $_ }).Count)" }) -join ', '); {0:n0} s" -f $watch.Elapsed.TotalSeconds
if ($OpenSealed) { [IO.File]::AppendAllText($Journal, "opened`t$([datetime]::UtcNow.ToString('o'))`n") }
$left = for ($i = 0; $i -lt $q.Key.Count; $i++) { if ($q.Part[$i] -lt 2 -and !$q.Undecided[$i] -and $q.Now[$i] -cne $q.Observed[$i]) { "$($q.Key[$i])`t$($q.Observed[$i])`t$($q.Now[$i])`t$($q.About[$i] -join ' ')" } }
[IO.File]::WriteAllLines("$Journal.left", @($left))
$open = for ($i = 0; $i -lt $q.Key.Count; $i++) { if ($q.Part[$i] -lt 2 -and $q.Undecided[$i]) { $all = @($q.Observed[$i]) + $q.Otherwise[$i]; $v = $q.Judge($i, $rules); $fits = @($all.Where({ $_ -ceq $v })).Count -eq 1; "$($q.Key[$i])`t$($all -join '|')`t$($fits ? 'Resolved' : 'InsufficientEvidence')`t$($fits ? $v : '')`t$($q.Reading[$i] -join ' ')" } }
if ($open) { [IO.File]::WriteAllLines("$Journal.undecided", @($open)); "undecided readings kept with their candidates: $(@($open).Count), of which the rules settle $(@($open -cmatch "`tResolved`t").Count)" }
