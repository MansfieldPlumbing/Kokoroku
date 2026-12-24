# Study only: resource floor of the fill, and a longer search below today's interval. $Case fill|conv|resid, $Interval the most packets allowed.
param([string]$Case="fill",[int]$Interval=11,[int]$Seconds=50,[int]$Registers=32)
$ErrorActionPreference='Stop'; [Diagnostics.Process]::GetCurrentProcess().PriorityClass='BelowNormal'
$src=Get-Content "$PSScriptRoot/fit.ps1" -Raw; $cut=$src.IndexOf('$t=[Diagnostics.Stopwatch]'); $body=$src.Substring($src.IndexOf('$path='),$cut-$src.IndexOf('$path='))
. ([scriptblock]::Create($body))
if($Case -eq 'onepassfill'){ throw 'use fill' }
"$Case ops=$($ops.Count) floor=$($I::Floor($ops,4)) units"
$reserved=[bool[]]::new(32); foreach($f in $fixed){ if($f -ge 0){ $reserved[$f]=$true } }
$clock=[Diagnostics.Stopwatch]::StartNew(); $tries=0; $found=$null
$t0=$Interval; while($clock.Elapsed.TotalSeconds -lt $Seconds){ $state=[int[]]@((Get-Random -Maximum 2000000000)+1); $sc=$I::Attempt($ops,$ids.Count,4,$Registers,$reserved,$t0,$state,$true); $tries++; if($sc){ $found=$sc; break } }
if($found){ "$Case interval $t0 regs ${Registers}: times found after $tries tries (registers not yet assigned)" }
