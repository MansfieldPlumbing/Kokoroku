# The front end alone on this PC: time, allocation and collections by stage, and one hash over everything it hands the generator.
param([string] $Package, [string] $TextPath, [int] $Workers = 1, [int] $Passes = 3, [string] $Composition = 'Preferred', [int] $Take = 0)
$ErrorActionPreference = 'Stop'; $lines = [string[]][IO.File]::ReadAllLines($TextPath).Where({ $_.Trim() }); if ($Take) { $lines = $lines[0..($Take - 1)] }; if ($Take) { $lines = $lines[0..($Take - 1)] }
$next = [Collections.Concurrent.ConcurrentQueue[int]]::new(); $gate = [Threading.Barrier]::new($Workers + 1); $out = [object[]]::new($lines.Length); $state = [initialsessionstate]::CreateDefault2()
$crew = foreach ($w in 1..$Workers) { $s = [powershell]::Create($state); $null = $s.AddScript({ param($Script, $Composition, $Lines, $Next, $Gate, $Out, $Passes) $ErrorActionPreference = 'Stop'
    . $Script; $system = Open-Kokoroku $Script '' $Composition; if (Get-Command Start-KokorokuStages -ErrorAction Ignore) { Start-KokorokuStages $system } else { $null = Invoke-KokorokuStages $system 'Yes.' }
    for ($p = 0; $p -lt $Passes; $p++) { $null = $Gate.SignalAndWait()
        $i = 0; while ($Next.TryDequeue([ref]$i)) { $clock = @{}; $m = Invoke-KokorokuStages $system $Lines[$i] $clock; $Out[$i] = @{ Clock = $clock; Made = $m } }
        $null = $Gate.SignalAndWait() } }).AddArgument("$Package/Kokoroku.ps1").AddArgument($Composition).AddArgument($lines).AddArgument($next).AddArgument($gate).AddArgument($out).AddArgument($Passes); [pscustomobject]@{ S = $s; A = $s.BeginInvoke() } }
for ($p = 0; $p -lt $Passes; $p++) { foreach ($i in 0..($lines.Length - 1)) { $next.Enqueue($i) }; while (!$gate.SignalAndWait(500)) { foreach ($c in $crew) { if ($c.A.IsCompleted) { $c.S.EndInvoke($c.A); $c.S.Streams.Error; throw 'worker stopped' } } }
    $g = 0..2 | % { [GC]::CollectionCount($_) }; $gp = [GC]::GetTotalPauseDuration().TotalMilliseconds; $t = [Diagnostics.Stopwatch]::StartNew(); $null = $gate.SignalAndWait(); $ms = $t.Elapsed.TotalMilliseconds
    $sum = @{}; $ticks = 0; $h = [Security.Cryptography.IncrementalHash]::CreateHash('SHA256')
    foreach ($o in $out) { foreach ($k in $o.Clock.Keys) { $sum[$k] += $o.Clock[$k] }; $ticks += $o.Made.F0.Length; foreach ($v in $o.Made.F0, $o.Made.Field, $o.Made.Style) { $b = [byte[]]::new(4 * $v.Length); [Buffer]::BlockCopy([float[]]$v, 0, $b, 0, $b.Length); $h.AppendData($b) } }
    "pass $p ms $([int]$ms) speech $($ticks/80) x $([int]($ticks/80*1000/$ms)) " + (($sum.Keys | sort | % { "$_=$([int]$sum[$_])" }) -join ' ') + " gc $((0..2 | % { [GC]::CollectionCount($_) - $g[$_] }) -join '/') pause $([int]([GC]::GetTotalPauseDuration().TotalMilliseconds - $gp)) hash $([Convert]::ToHexString($h.GetHashAndReset()).Substring(0,16))" }
foreach ($c in $crew) { $c.S.EndInvoke($c.A) }
