# The generator's emitted steps as text for the thread simulators, with every section's storage map.
param($Checkout,$Out,[switch]$Live,[switch]$Join,[int]$Frames=169561) $ErrorActionPreference='Stop'
[Diagnostics.Process]::GetCurrentProcess().PriorityClass='BelowNormal'; $env:KOKOROKU_ASSETS='C:/Dev/Kokoroku-Heart-release-assets'
. "$Checkout/Invoke-HexagonDevelopment.ps1"; . "$Checkout/src/jobs/Kokoro.Generator60x16Run.ps1"
$o=@{Frames=$Frames;BatchTiles=4;HvxThreads=4;AdaInMode='Constants';Tail=$true;Front=$true;Whole=$true;Source=$true;Schedule='Backward';SpanTiles=120;SeededNoise=$true;WeightPlanes=1;ResidentSourceChannels=@(128,256);AsyncWeights=$true;HostCoefficients=$true;VectorPackets=$true;PowerVotes=@('HvxPower','CoreMax','HmxPower')
  SpanSource=$true;WorkspaceWindows=$true;SpinLimitMs=1000;InputRing=4;InputRingMailbox=$true;PcmRing=$true;InputRingOnly=$true;LevelBanks=$true;StreamSeeds=$true;InputRingWaitMs=60000;SpanClock=$true}
if($Join){ $o.JoinedTail=$true; $o.ContinuousCombine=$true; $o.FillSetupOnce=$true }; if($Live){ $o.LiveState=$true }
$global:simInfo=[ordered]@{}; $job=New-KokoroGenerator60x16RunSteps @o; $isa=Get-InstructionSet; $pc=0L; $w=[IO.StreamWriter]::new($Out); $global:simInfo | ConvertTo-Json -Depth 4 | Set-Content "$Out.info.json"
foreach($x in $job.Steps){ $w.Write($pc); $w.Write("`t"); $w.Write($x.Op); $w.Write("`t"); foreach($k in $x.Keys){ if($k -cne 'Op' -and $null -ne $x[$k] -and $x[$k] -isnot [array]){ $w.Write($k); $w.Write('='); $w.Write($x[$k]); $w.Write(' ') } }; $w.Write("`n"); $pc+=& $isa.Length $x }
$w.Dispose(); $job.Layout.DmaLedger | Export-Csv "$Out.ledger.csv" -NoTypeInformation
$job.Layout.SpanLoop | ConvertTo-Json -Depth 4 | Set-Content "$Out.loop.json"; "$Out steps $($job.Steps.Count) code $pc"
