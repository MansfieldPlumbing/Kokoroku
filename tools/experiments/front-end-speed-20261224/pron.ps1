# Time spent in each layer of the pronunciation chain, by pass, in a fresh process with one worker, with the JIT's own share.
param([string] $Package, [int] $Passes = 4, [int] $Take = 0)
$ErrorActionPreference = 'Stop'; . "$Package/Kokoroku.ps1"
$lines = [string[]][IO.File]::ReadAllLines('C:/Dev/Kokoroku-Heart-release-assets/hexagon-sound/study/ch1-fast/heart.txt').Where({ $_.Trim() }); if ($Take) { $lines = $lines[0..($Take - 1)] }
$global:T = @{}; $global:Inner = [Collections.Generic.Stack[double]]::new()
function Wrap-Timed($Front, [string] $Name) {
    $was = $Front.Pronounce; $clock = $global:T; $stack = $global:Inner
    $timed = { param([string] $s) $w = [Diagnostics.Stopwatch]::StartNew(); $stack.Push(0.0); $r = $was.Invoke($s); $e = $w.Elapsed.TotalMilliseconds; $kids = $stack.Pop(); $clock[$Name] += $e - $kids; if ($stack.Count) { $up = $stack.Pop(); $stack.Push($up + $e) }; $r }.GetNewClosure()
    $Front.Pronounce = [Func[string, object]]$timed; $Front
}
foreach ($n in 'Readings', 'Names', 'Occurrences', 'WordParts', 'Numbers', 'SoundLaws', 'Phrases', 'Marks', 'Passage') {
    $def = (Get-Item "function:Open-Student$n").ScriptBlock; Set-Item "function:script:Real$n" $def
    if ($n -ceq 'Passage') { continue }
    Set-Item "function:script:Open-Student$n" ([scriptblock]::Create("Wrap-Timed (Real$n @args) '$n'"))
}
$system = Open-Kokoroku "$Package/Kokoroku.ps1" '' 'Preferred'; $w = [Diagnostics.Stopwatch]::StartNew(); $front = Open-KokorokuPronunciation $system $system.Composition.Pronunciation; "open $([int]$w.ElapsedMilliseconds)"
# The base phonemizer alone, on its own copy of the calls, is timed by the innermost layer; measure it apart afterwards.
for ($p = 0; $p -lt $Passes; $p++) { $T.Clear(); $j = [Runtime.JitInfo]::GetCompilationTime().TotalMilliseconds; $m = [Runtime.JitInfo]::GetCompiledMethodCount(); $a = [GC]::GetTotalAllocatedBytes(); $w.Restart(); foreach ($l in $lines) { $null = $front.Pronounce.Invoke($l) }; $ms = $w.Elapsed.TotalMilliseconds
    "pass $p ms $([int]$ms) jit $([int]([Runtime.JitInfo]::GetCompilationTime().TotalMilliseconds - $j)) methods $([Runtime.JitInfo]::GetCompiledMethodCount() - $m) MB $([int](([GC]::GetTotalAllocatedBytes() - $a)/1MB)) " + (($T.Keys | sort | % { "$_=$([int]$T[$_])" }) -join ' ') }
$base = Open-StudentPronunciation (Open-KokorokuPackage $system); foreach ($p in 0..2) { $w.Restart(); $a = [GC]::GetTotalAllocatedBytes(); foreach ($l in $lines) { $null = $base.Pronounce.Invoke($l) }; "base alone ms $([int]$w.Elapsed.TotalMilliseconds) MB $([int](([GC]::GetTotalAllocatedBytes() - $a)/1MB))" }
