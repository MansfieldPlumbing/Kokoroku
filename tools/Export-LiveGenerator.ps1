# Builds the generator that starts and stops on command: fixed buffers, its end set by the producer while it runs, and
# levels that may change up to three times in each 4.8 s span. It waits up to a minute for input; nothing in it grows with length. Writes the library and live-layout.json, which has all the
# producer needs to feed it. About 20 minutes.
param([Parameter(Mandatory)][string]$OutputDirectory,[ValidateSet(2,4,8,16)][int]$Slots=4,[int]$Frames=169561,[int]$SpinLimitMs=1000,[switch]$FixedLevels)
$ErrorActionPreference='Stop'
if(Test-Path -LiteralPath $OutputDirectory){throw 'Choose a new output directory.'}
$out=(New-Item -ItemType Directory -Path $OutputDirectory).FullName; $root=Split-Path $PSScriptRoot
. (Join-Path $root 'Invoke-HexagonDevelopment.ps1')
. (Join-Path $root 'src/jobs/Kokoro.Generator60x16Run.ps1')
$options=@{Frames=$Frames;BatchTiles=4;HvxThreads=4;AdaInMode='Constants';Tail=$true;Front=$true;Whole=$true;Source=$true;Schedule='Backward';SpanTiles=120
    SeededNoise=$true;WeightPlanes=1;ResidentSourceChannels=@(128,256);AsyncWeights=$true;HostCoefficients=$true;VectorPackets=$true;PowerVotes=@('HvxPower','CoreMax','HmxPower')
    SpanSource=$true;WorkspaceWindows=$true;SpinLimitMs=$SpinLimitMs;InputRing=$Slots;InputRingMailbox=$true;PcmRing=$true;InputRingOnly=$true;StreamSeeds=$true;InputRingWaitMs=60000}
if(-not $FixedLevels){ $options.LevelBanks=$true }
$clock=[Diagnostics.Stopwatch]::StartNew(); $job=New-KokoroGenerator60x16StreamSteps -Options $options
"Steps ready after $([int]$clock.Elapsed.TotalSeconds) s, $($job.Layout.Stream.MovedImmediates) immediates made to follow the end."
$null=Invoke-HexagonEmission -Kernel Definition -Definition @{Steps=$job.Steps;Symbol='kokoro_generator_tail_skel_handle_invoke';Soname='libkokoro_generator_tail_skel.so'} -OutputDirectory $out
$stream=$job.Layout.Stream
[ordered]@{ SpanFrames=$stream.SpanFrames; ClosingSpans=$stream.ClosingSpans
    Builds=@($stream.Layouts | ForEach-Object { $one=$_; [ordered]@{ Frames=$one.Frames;Tiles=$one.Tiles;Samples=$one.Samples;OutputBytes=$one.OutputBytes;PcmOffset=$one.PcmOffset;InputBytes=$one.InputBytes
        LoopFirst=$one.SpanLoop.First;LoopEnd=$one.SpanLoop.End;Ring=$one.InputRing;Spans=@($one.Spans | Select-Object Index,J0,J1,K0,K1,C0,C1,G0,G1,T0,T1) } }) } |
    ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $out 'live-layout.json')
Get-FileHash -LiteralPath (Join-Path $out 'libkokoro_generator_tail_skel.so')
