# Time and allocation in each function of the stages after pronunciation, by pass, one worker, fresh process.
param([string] $Package, [int] $Passes = 3, [int] $Take = 40)
$ErrorActionPreference = 'Stop'; . "$Package/Kokoroku.ps1"; $lines = [string[]][IO.File]::ReadAllLines('C:/Dev/Kokoroku-Heart-release-assets/hexagon-sound/study/ch1-fast/heart.txt').Where({ $_.Trim() })[0..($Take - 1)]
$global:T = @{}; $global:M = @{}
$body = (Get-Item function:Invoke-KokorokuStages).ScriptBlock.Ast; $names = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
foreach ($c in $body.FindAll({ param($n) $n -is [Management.Automation.Language.CommandAst] }, $true)) { $n = $c.GetCommandName(); if ($n -match '-Student' -and $n -notmatch 'Open-|Read-Heart') { $null = $names.Add($n) } }
foreach ($n in $names) { $was = (Get-Item "function:$n").ScriptBlock; Set-Item "function:script:Real$n" $was
    Set-Item "function:script:$n" ([scriptblock]::Create("`$w = [Diagnostics.Stopwatch]::StartNew(); `$a = [GC]::GetAllocatedBytesForCurrentThread(); Real$n @args; `$global:T['$n'] += `$w.Elapsed.TotalMilliseconds; `$global:M['$n'] += [GC]::GetAllocatedBytesForCurrentThread() - `$a")) }
$system = Open-Kokoroku "$Package/Kokoroku.ps1" '' 'Preferred'; $null = Invoke-KokorokuStages $system 'Yes.'
for ($p = 0; $p -lt $Passes; $p++) { $T.Clear(); $M.Clear(); $clock = @{}; $w = [Diagnostics.Stopwatch]::StartNew(); $j = [Runtime.JitInfo]::GetCompiledMethodCount(); foreach ($l in $lines) { $null = Invoke-KokorokuStages $system $l $clock }
    "pass $p ms $([int]$w.ElapsedMilliseconds) methods $([Runtime.JitInfo]::GetCompiledMethodCount() - $j) " + (($clock.Keys | sort | % { "$_=$([int]$clock[$_])" }) -join ' '); if ($p -in 0, ($Passes - 1)) { '   ' + (($T.Keys | sort { -$T[$_] } | % { "$($_ -replace '-Student','')=$([int]$T[$_])/$([Math]::Round($M[$_]/1MB,1))MB" }) -join ' ') } }
