# Study only: the VTCM regions of each section, to split the saved state into live, constant and dead bytes. Emits nothing.
$ErrorActionPreference='Stop'; [Diagnostics.Process]::GetCurrentProcess().PriorityClass='BelowNormal'; Set-Location C:/Dev/Kokoroku-generator-speed
$env:KOKOROKU_ASSETS='C:/Dev/Kokoroku-Heart-release-assets'
$path='C:/Dev/Kokoroku-generator-speed/src/jobs/Kokoro.Generator60x16Run.ps1'; $src=Get-Content $path -Raw
# After each section is laid out, print its regions; stop before any code is emitted.
$needle='        $stateSlot=[long]([math]::Ceiling($outputBytes/4096)*4096); $outputBytes=192+$stateSlot+$stateBytes'
if(($src.Split($needle).Count) -ne 2){ throw 'anchor' }
$dump='        Write-Host ("SECTION $sfx from $stateFrom bytes $stateBytes ring $ringTiles fill $fillBytes tile $tileBytes branches $branches noLow $noLowRings"); foreach($q in $tileRegions.Keys){ Write-Host "  $q $($tileRegions[$q])" }; foreach($q in ($fillAt.Keys|sort)){ Write-Host "  fill.$q $($fillAt[$q])" }; if($tileWeightAt -and $sectionSchedule -eq "Backward"){ Write-Host "  weights $($tileWeightAt[0]) to $($tileWeightAt[-1]+$tileStages[-1].WeightBytes)" }'
$src=$src.Replace($needle,$needle+"`n"+$dump)
$tmp='C:/Dev/Kokoroku-generator-speed/src/jobs/Kokoro.Generator60x16Run.statestudy.ps1'; Set-Content $tmp $src
try{
 . ./Invoke-HexagonDevelopment.ps1; . $tmp
 $o=@{Frames=169561;BatchTiles=4;HvxThreads=4;AdaInMode='Constants';Tail=$true;Front=$true;Whole=$true;Source=$true;Schedule='Backward';SpanTiles=120;SeededNoise=$true;WeightPlanes=1;ResidentSourceChannels=@(128,256);AsyncWeights=$true;HostCoefficients=$true;VectorPackets=$true;PowerVotes=@('HvxPower','CoreMax','HmxPower');SpanSource=$true;WorkspaceWindows=$true;SpinLimitMs=1000;InputRing=2;InputRingMailbox=$true;PcmRing=$true;InputRingOnly=$true}
 $job=Start-ThreadJob { } ; New-KokoroGenerator60x16RunSteps @o -StopAfterSpanStage Start | Out-Null
} finally { Remove-Item $tmp }
