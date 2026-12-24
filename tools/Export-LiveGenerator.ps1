# Builds the generator that starts and stops on command: fixed buffers, its end set by the producer while it runs, noise and
# levels per 4.8 s span, a minute's wait for input. Nothing in it grows with length. It is merged from three builds a span apart,
# made side by side (about 1 GB each; the whole takes about a minute) and kept in -Work, so that a failed merge can be tried again without them.
# Writes the library, folded-tables.clixml, live-layout.clixml, which has what the producer needs, and library-source.clixml: the commit it
# was made from, clean only if nothing was changed from the start of the three builds to the end of the merge.
# Between spans only the parts of each section's state that are read again are kept. Each build runs its spans with everything else marked
# unknown, and stops if an unknown byte gets anywhere (src/jobs/Kokoro.LiveStateCheck.ps1).
param([Parameter(Mandatory)][string]$OutputDirectory,[Parameter(Mandatory)][string]$Work,[ValidateSet(2,4,8,16)][int]$Slots=4,[ValidateRange(-1,2)][int]$Part=-1,[switch]$MergeOnly,
    # After a change to files in src/kernels only: takes the job from the last whole build in -Work and puts the new kernels in. For
    # trying things: the same library as a whole build makes, in a fraction of its time, but never marked clean.
    [switch]$KernelsOnly,
    # A generator option that the sound does not change with, not in the default build.
    [switch]$MatrixLockApi,
    # For trials: the build without that check. Its library is never marked clean.
    [switch]$SkipStateCheck,
    # The same generator with clock readings between its parts, for a phone run without -CapturePcm. For measuring only.
    [switch]$ProfileTiming,
    # Leaves out 4 of the 24 residual pairs and puts their averages (tools/New-PairAverages.ps1) in the tables. It changes the sound.
    [string]$PairAverages)
$ErrorActionPreference='Stop'; $root=Split-Path $PSScriptRoot; $clock=[Diagnostics.Stopwatch]::StartNew()
[Diagnostics.Process]::GetCurrentProcess().PriorityClass='BelowNormal'
. (Join-Path $root 'Invoke-HexagonDevelopment.ps1')
. (Join-Path $root 'src/jobs/Kokoro.Generator60x16Run.ps1')
. (Join-Path $root 'src/jobs/Kokoro.SourceState.ps1')
$options=@{Frames=169561;BatchTiles=4;HvxThreads=4;AdaInMode='Constants';Tail=$true;Front=$true;Whole=$true;Source=$true;Schedule='Backward';SpanTiles=120
    SeededNoise=$true;WeightPlanes=1;ResidentSourceChannels=@(128,256);AsyncWeights=$true;HostCoefficients=$true;VectorPackets=$true;PowerVotes=@('HvxPower','CoreMax','HmxPower')
    SpanSource=$true;WorkspaceWindows=$true;SpinLimitMs=1000;InputRing=$Slots;InputRingMailbox=$true;PcmRing=$true;InputRingOnly=$true;LevelBanks=$true;StreamSeeds=$true;InputRingWaitMs=60000;SpanClock=$true
    ContinuousCombine=$true;ContinuousFront=$true;FillSetupOnce=$true;JoinedTail=$true;LiveState=$true}
if($MatrixLockApi){ $options.MatrixLockApi=$true }; if($ProfileTiming){ $options.PmuEvents=@(0)*8 }; $extra=@('MatrixLockApi','SkipStateCheck','ProfileTiming' | Where-Object { $PSBoundParameters[$_] })
if($PairAverages){ $options.SkipPairs=$true; $PairAverages=(Resolve-Path -LiteralPath $PairAverages).Path; $extra+="PairAverages `"$PairAverages`"" }
# A kernel's steps for each name, all in one file, and how many each has in a second one.
function Write-Kernels([object[]]$Pairs){ $all=[Collections.Generic.List[HexagonStep]]::new(); $counts=[ordered]@{}
    foreach($pair in $Pairs){ $typed=[HexagonStep]::FromTables($script:Hexagon,@($pair[1])); $all.AddRange($typed); $counts[$pair[0]]=$typed.Length }
    [HexagonStep]::Write($script:Hexagon,"$Work/kernels.bin",$all.ToArray()); $counts | Export-Clixml -LiteralPath "$Work/kernels.clixml" }
function Read-Kernels{ $all=[Collections.Generic.List[HexagonStep]]::new([HexagonStep]::Read($script:Hexagon,"$Work/kernels.bin")); $counts=Import-Clixml -LiteralPath "$Work/kernels.clixml"; $made=[ordered]@{}; $at=0
    foreach($name in $counts.Keys){ $made[$name]=$all.GetRange($at,$counts[$name]).ToArray(); $at+=$counts[$name] }; $made }
function Get-Labels([HexagonStep[]]$Program){ [int]$mark=$script:Hexagon.LabelMark; $marks=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    for([int]$n=0;$n -lt $Program.Length;$n++){ if($Program[$n].Op -eq $mark){ $marks[$Program[$n].Name]=$n } }; $marks }
# Call distances are left out: the merge works them out again.
function Test-SameKernel([HexagonStep[]]$KernelA,[HexagonStep[]]$KernelB){ if($KernelA.Length -ne $KernelB.Length){ return $false }
    for($n=0;$n -lt $KernelA.Length;$n++){ $x=$KernelA[$n]; $y=$KernelB[$n]; if($x.CallPart -and $x.CallPart -eq $y.CallPart -and $x.Op -eq $y.Op -and $x.x -eq $y.x){ continue }; if(-not (Test-HexagonSameStep $x $y) -or $x.Name -cne $y.Name -or $x.Label -cne $y.Label){ return $false } }; $true }
function Get-SourceHashes{ $table=[ordered]@{PSC=$script:Psc.SHA256;Options="Slots $Slots $($extra -join ' ')".Trim()}
    foreach($file in @(Get-Item (Join-Path $root 'Invoke-HexagonDevelopment.ps1'))+@(Get-ChildItem (Join-Path $root 'src') -Recurse -File -Filter *.ps1 | Sort-Object FullName)){ $table[[IO.Path]::GetRelativePath($root,$file.FullName).Replace('\','/')]=(Get-FileHash -LiteralPath $file.FullName).Hash }; $table }
if($Part -ge 0){
    $o=$options.Clone(); $o.Frames+=23040*$Part; $o.SpanEndFromProducer=$true; $o.KeepRingTags=$true
    $job=New-KokoroGenerator60x16RunSteps @o; "Steps after $([int]$clock.Elapsed.TotalSeconds) s"
    $steps=[HexagonStep]::FromTables($script:Hexagon,$job.Steps)
    if(-not $SkipStateCheck){ . (Join-Path $root 'src/jobs/Kokoro.LiveStateCheck.ps1')   # a state that misses something stops the build here
        # Each of the three builds checks some of the sections: the merge accepts them only if their code is the same.
        $mine=@(@('_c128'),@($(if($PairAverages){,'_c256'}else{'_c256','_n256'})),@('_n128'))[$Part]
        Test-KokoroLiveState -Steps $steps -Map $job.Layout.LiveState -Catalog $script:Hexagon -Sections $mine; "Live state checked after $([int]$clock.Elapsed.TotalSeconds) s" }
    $kept=[Collections.Generic.List[HexagonStep]]::new($steps.Length); foreach($step in $steps){ if(-not ($step.Name -and $step.Name.StartsWith('live_'))){ $kept.Add($step) } }
    [HexagonStep]::Write($script:Hexagon,"$Work/steps$Part.bin",$kept.ToArray())
    if($Part -eq 0){ Write-Kernels $job.Kernels }
    [pscustomobject]$job.Layout | Export-Clixml -Depth 8 "$Work/layout$Part.xml"; "Written after $([int]$clock.Elapsed.TotalSeconds) s"; return
}
if($KernelsOnly){
    $was=Import-Clixml -LiteralPath "$Work/files.clixml"; $is=Get-SourceHashes
    $changed=@(foreach($name in @($was.Keys)+@($is.Keys) | Select-Object -Unique){ if($was[$name] -cne $is[$name]){ $name } })
    if($other=@($changed | Where-Object { $_ -cnotlike 'src/kernels/*' })){ throw "More than kernels changed since the build in $Work ($($other -join ', ')). Make a whole build." }
    $old=Read-Kernels; $o=$options.Clone(); $o.SpanEndFromProducer=$true; $o.KeepRingTags=$true; $swap=[ordered]@{}
    $new=New-KokoroGenerator60x16RunSteps @o -KernelsOnly
    if(($new.ForEach{ $_[0] } -join ' ') -cne ($old.Keys -join ' ')){ throw 'The kernels have other names now. Make a whole build.' }
    foreach($pair in $new){ $typed=[HexagonStep]::FromTables($script:Hexagon,@($pair[1])); if(-not (Test-SameKernel $old[$pair[0]] $typed)){ $swap[$pair[0]]=$typed } }
    "Kernels after $([math]::Round($clock.Elapsed.TotalSeconds,1)) s; changed: $($changed -join ', '), in $($swap.Count) of $($old.Count) kernels"
} elseif(-not $MergeOnly){
    if(Test-Path -LiteralPath $Work){ throw 'Choose a new work directory, or -MergeOnly.' }; $null=New-Item -ItemType Directory -Path $Work
    $source=Get-KokoroSourceState $root; if($SkipStateCheck){ $source.Clean=$false }; $source | Export-Clixml -LiteralPath "$Work/source.clixml"; Get-SourceHashes | Export-Clixml -LiteralPath "$Work/files.clixml"
    $made=@(foreach($p in 0,1,2){ Start-Process -FilePath (Get-Process -Id $PID).Path -ArgumentList (@('-NoProfile','-File',"`"$PSCommandPath`"",'-OutputDirectory',"`"$OutputDirectory`"",'-Work',"`"$Work`"",'-Slots',$Slots,'-Part',$p)+@($extra | ForEach-Object { "-$_" })) -PassThru -NoNewWindow -RedirectStandardOutput "$Work/part$p.log" -RedirectStandardError "$Work/part$p.err" })
    foreach($one in $made){ $null=$one.Handle; $one.WaitForExit() }; if(@($made | Where-Object ExitCode).Count){ throw "A build failed: $((Get-Content "$Work/part*.err" | Select-Object -Last 6) -join ' ')" }
    "Three builds after $([int]$clock.Elapsed.TotalSeconds) s" }
if(Test-Path -LiteralPath $OutputDirectory){ throw 'Choose a new output directory.' }
$built=foreach($p in 0,1,2){
    $steps=[HexagonStep]::Read($script:Hexagon,"$Work/steps$p.bin")
    if($KernelsOnly -and $swap.Count){
        $list=[Collections.Generic.List[HexagonStep]]::new($steps); $marks=Get-Labels $steps
        # From the back, so that the places found stay right.
        foreach($name in @($swap.Keys | Sort-Object { $marks[$_] } -Descending)){
            $at=$marks[$name]; $n=$old[$name].Length
            if($null -eq $at -or $at+$n -ge $list.Count -or -not (Test-SameKernel $old[$name] $list.GetRange($at+1,$n).ToArray())){ throw "The last whole build has another $name. Make a whole build." }
            $list.RemoveRange($at+1,$n); $list.InsertRange($at+1,$swap[$name])
        }
        $steps=$list.ToArray()
    }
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
    Export-Clixml -Depth 8 -LiteralPath (Join-Path $out 'live-layout.clixml')
if($ProfileTiming){ $built[0].Layout.PmuProfile | Export-Clixml -Depth 5 -LiteralPath (Join-Path $out 'profile-layout.clixml') }
if($job.Layout.FoldedTables){ $job.Layout.FoldedTables | Export-Clixml -LiteralPath (Join-Path $out 'folded-tables.clixml') }
if($PairAverages){ $values=Import-Clixml -LiteralPath $PairAverages; [pscustomobject]@{TablesSHA256=$values.TablesSHA256;Values=$values.Values;Places=$job.Layout.PairAverages} | Export-Clixml -Depth 5 -LiteralPath (Join-Path $out 'pair-averages.clixml') }
$hash=Get-FileHash -LiteralPath (Join-Path $out 'libkokoro_generator_tail_skel.so'); $hash
$now=Get-KokoroSourceState $root; if($KernelsOnly){ $now.Clean=$false }; $then=(Test-Path -LiteralPath "$Work/source.clixml") ? (Import-Clixml -LiteralPath "$Work/source.clixml") : $null
[ordered]@{Commit=($then ? $then.Commit : $now.Commit);PSC=$script:Psc.Commit;PSCSHA256=$script:Psc.SHA256;Clean=[bool]($then -and $then.Clean -and $now.Clean -and $then.Commit -ceq $now.Commit);SHA256=$hash.Hash} | Export-Clixml -LiteralPath (Join-Path $out 'library-source.clixml')
"Done after $([int]$clock.Elapsed.TotalSeconds) s"
