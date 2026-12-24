# Builds the generator that starts and stops on command: fixed buffers, its end set by the producer while it runs, noise and
# levels per 4.8 s span, a minute's wait for input. Nothing in it grows with length. It is merged from three builds a span apart,
# made side by side (about 1 GB each) and kept in -Work, so that a failed merge can be tried again without them.
# Writes the library, folded-tables.json and live-layout.json, which has what the producer needs.
param([Parameter(Mandatory)][string]$OutputDirectory,[Parameter(Mandatory)][string]$Work,[ValidateSet(2,4,8,16)][int]$Slots=4,[ValidateRange(-1,2)][int]$Part=-1,[switch]$MergeOnly,
    # Generator options that the sound does not change with, not yet in the default build.
    [switch]$ContinuousCombine,[switch]$ContinuousFront,[switch]$FillSetupOnce,[switch]$JoinedTail,[switch]$MatrixLockApi,[switch]$LiveState)
$ErrorActionPreference='Stop'; $root=Split-Path $PSScriptRoot; $clock=[Diagnostics.Stopwatch]::StartNew()
[Diagnostics.Process]::GetCurrentProcess().PriorityClass='BelowNormal'
. (Join-Path $root 'Invoke-HexagonDevelopment.ps1')
. (Join-Path $root 'src/jobs/Kokoro.Generator60x16Run.ps1')
$options=@{Frames=169561;BatchTiles=4;HvxThreads=4;AdaInMode='Constants';Tail=$true;Front=$true;Whole=$true;Source=$true;Schedule='Backward';SpanTiles=120
    SeededNoise=$true;WeightPlanes=1;ResidentSourceChannels=@(128,256);AsyncWeights=$true;HostCoefficients=$true;VectorPackets=$true;PowerVotes=@('HvxPower','CoreMax','HmxPower')
    SpanSource=$true;WorkspaceWindows=$true;SpinLimitMs=1000;InputRing=$Slots;InputRingMailbox=$true;PcmRing=$true;InputRingOnly=$true;LevelBanks=$true;StreamSeeds=$true;InputRingWaitMs=60000;SpanClock=$true}
$extra=@('ContinuousCombine','ContinuousFront','FillSetupOnce','JoinedTail','MatrixLockApi','LiveState' | Where-Object { $PSBoundParameters[$_] }); foreach($name in $extra){ $options[$name]=$true }
$plain=[Text.Json.JsonSerializerOptions]::new()
if($Part -ge 0){
    $o=$options.Clone(); $o.Frames+=23040*$Part; $o.SpanEndFromProducer=$true; $o.KeepRingTags=$true
    $job=New-KokoroGenerator60x16RunSteps @o; "Steps after $([int]$clock.Elapsed.TotalSeconds) s"
    if($LiveState){ . (Join-Path $root 'src/jobs/Kokoro.LiveStateCheck.ps1')   # a state that misses something stops the build here
        # Each of the three builds checks some of the sections: the merge accepts them only if their code is the same.
        $mine=@(@('_c128'),@('_c256','_n256'),@('_n128'))[$Part]
        Test-KokoroLiveState -Steps $job.Steps -Map $job.Layout.LiveState -Sections $mine; "Live state checked after $([int]$clock.Elapsed.TotalSeconds) s"
        $kept=[Collections.Generic.List[hashtable]]::new(); foreach($step in $job.Steps){ if(-not ($step.Op -ceq 'label' -and $step.Name.StartsWith('live_'))){ $kept.Add($step) } }; $job.Steps=$kept }
    $file=[IO.StreamWriter]::new("$Work/steps$Part.jsonl")
    try{ foreach($step in $job.Steps){ $d=[Collections.Generic.Dictionary[string,object]]::new(); foreach($k in $step.Keys){ $v=$step[$k]; if($v -is [hashtable]){ $n=[Collections.Generic.Dictionary[string,object]]::new(); foreach($q in $v.Keys){ $n[$q]=$v[$q] }; $v=$n } elseif($v -is [switch]){ $v=[bool]$v }; $d[$k]=$v }; $file.WriteLine([Text.Json.JsonSerializer]::Serialize($d,$d.GetType(),$plain)) } } finally { $file.Dispose() }
    [pscustomobject]$job.Layout | Export-Clixml -Depth 8 "$Work/layout$Part.xml"; "Written after $([int]$clock.Elapsed.TotalSeconds) s"; return
}
if(-not $MergeOnly){
    if(Test-Path -LiteralPath $Work){ throw 'Choose a new work directory, or -MergeOnly.' }; $null=New-Item -ItemType Directory -Path $Work
    $made=@(foreach($p in 0,1,2){ Start-Process -FilePath (Get-Process -Id $PID).Path -ArgumentList (@('-NoProfile','-File',"`"$PSCommandPath`"",'-OutputDirectory',"`"$OutputDirectory`"",'-Work',"`"$Work`"",'-Slots',$Slots,'-Part',$p)+@($extra | ForEach-Object { "-$_" })) -PassThru -NoNewWindow -RedirectStandardOutput "$Work/part$p.log" -RedirectStandardError "$Work/part$p.err" })
    foreach($one in $made){ $null=$one.Handle; $one.WaitForExit() }; if(@($made | Where-Object ExitCode).Count){ throw "A build failed: $((Get-Content "$Work/part*.err" | Select-Object -Last 6) -join ' ')" }
    "Three builds after $([int]$clock.Elapsed.TotalSeconds) s" }
if(Test-Path -LiteralPath $OutputDirectory){ throw 'Choose a new output directory.' }
$built=foreach($p in 0,1,2){
    $steps=[Collections.Generic.List[hashtable]]::new(); foreach($line in [IO.File]::ReadLines("$Work/steps$p.jsonl")){ $h=@{}; $doc=[Text.Json.JsonDocument]::Parse($line)
        foreach($e in $doc.RootElement.EnumerateObject()){ $h[$e.Name]=& { param($v) switch($v.ValueKind){ 'Number' { $n=0; if($v.TryGetInt32([ref]$n)){ $n } else { $v.GetInt64() } } 'String' { $v.GetString() } 'True' { $true } 'False' { $false } 'Array' { ,@(foreach($q in $v.EnumerateArray()){ if($q.ValueKind -eq 'Number'){ $q.GetInt64() } else { $q.GetString() } }) } 'Object' { $n=@{}; foreach($q in $v.EnumerateObject()){ $n[$q.Name]=$q.Value.GetInt64() }; $n } } } $e.Value }
        $doc.Dispose(); $steps.Add($h) }
    [pscustomobject]@{Steps=$steps;Layout=(Import-Clixml "$Work/layout$p.xml")} }
"Read after $([int]$clock.Elapsed.TotalSeconds) s"
$job=New-KokoroGenerator60x16StreamSteps -Options $options -Built $built
"Merged after $([int]$clock.Elapsed.TotalSeconds) s, $($job.Layout.Stream.MovedImmediates) immediates made to follow the end, $($job.Layout.Stream.GatheredPairs) of them brought together first."
$out=(New-Item -ItemType Directory -Path $OutputDirectory).FullName
$null=Invoke-HexagonEmission -Kernel Definition -Definition @{Steps=$job.Steps;Symbol='kokoro_generator_tail_skel_handle_invoke';Soname='libkokoro_generator_tail_skel.so'} -OutputDirectory $out
$stream=$job.Layout.Stream
[ordered]@{ SpanFrames=$stream.SpanFrames; ClosingSpans=$stream.ClosingSpans
    Builds=@($stream.Layouts | ForEach-Object { $one=$_; [ordered]@{ Frames=$one.Frames;Tiles=$one.Tiles;Samples=$one.Samples;OutputBytes=$one.OutputBytes;PcmOffset=$one.PcmOffset;InputBytes=$one.InputBytes
        LoopFirst=$one.SpanLoop.First;LoopEnd=$one.SpanLoop.End;Ring=$one.InputRing;Spans=@($one.Spans | Select-Object Index,J0,J1,K0,K1,C0,C1,G0,G1,T0,T1) } }) } |
    ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $out 'live-layout.json')
if($job.Layout.FoldedTables){ $job.Layout.FoldedTables | ConvertTo-Json | Set-Content (Join-Path $out 'folded-tables.json') }
Get-FileHash -LiteralPath (Join-Path $out 'libkokoro_generator_tail_skel.so')
"Done after $([int]$clock.Elapsed.TotalSeconds) s"
