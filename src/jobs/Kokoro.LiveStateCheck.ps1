# Checks that a section's saved state (-LiveState) misses nothing the sound depends on.
#
# The generator writes a list of what each section keeps between spans. This does not read that list. PSC's HexagonReplay runs the
# emitted scalar code of every span from the start of its restore to the end of its save, on the calling thread, the HVX workers and the
# matrix thread, with all of VTCM marked unknown before the restore. Transfers and kernels carry the marks from what they read
# to what they write. An unknown tile in main memory at the end is state that the save or the restore left out.
#
# The only part kept by hand is what a kernel reads and writes, relative to its arguments (Get-KokoroKernelEffects). A kernel with no
# such declaration stops the check. The threads take turns in a fixed order, which is enough here: whether they wait correctly for
# each other is not what this checks.

# The reads and writes of the kernel with this name in a section, or nothing if it is no kernel of the generator.
function Get-KokoroKernelEffects([string]$Name,[Collections.IDictionary]$Section) {
    [long]$tile=$Section.Tile; [long]$quarter=$Section.Planes -shr 2; [long]$planes=$Section.JoinPlanes; $effects=[Collections.Generic.List[HexagonEffect]]::new()
    # Nothing may rely on what a call leaves in the registers it may change.
    [int[]]$changes=@(0..15)+28; $turns=4
    if($Name -cmatch '^body_turns(_mirror)?_[cn]\d+(_next)?$'){
        $effects.Add([HexagonEffect]::Read(0,0,$tile,$tile)); $effects.Add([HexagonEffect]::Read(3,0,0,$Section.Kms)); $effects.Add([HexagonEffect]::Write(1,0,$tile,$tile))
        if($Name.Contains('_mirror')){ $effects.Add([HexagonEffect]::Write(1,-$Section.Ring,$tile,$tile)) } }   # its second copy lies one ring below, a constant in the kernel
    elseif($Name -cmatch '^body_convB_(b\d_s\d)_[cn]\d+$'){
        # The tiles its taps reach, by branch and stage: the first and the last, from the tile it writes.
        if(-not $Section.Reach.Contains($Matches[1])){ return }
        [long[]]$reach=$Section.Reach[$Matches[1]]
        foreach($r in 0,1){ $effects.Add([HexagonEffect]::Read($r,$reach[0]*$tile,$tile,($reach[1]-$reach[0]+1)*$tile)) }; foreach($r in 2,3){ $effects.Add([HexagonEffect]::Read($r,0,0,64)) }
        foreach($q in 0..3){ $effects.Add([HexagonEffect]::Write(5,$q*$quarter,$tile,$tile)) } }
    elseif($Name -cmatch '^body_combine_(conv|residual|residual_separate)_[cn]\d+$'){
        if($Name.StartsWith('body_combine_residual') -and -not $Name.StartsWith('body_combine_residual_separate_')){ return }
        $turns=3; $effects.Add([HexagonEffect]::Read(2,0,0,64)); foreach($q in 0..3){ $effects.Add([HexagonEffect]::Read(0,$q*$quarter,$tile,$tile)) }
        if($Name.Contains('residual')){ $effects.Add([HexagonEffect]::Read(5,0,$tile,$tile)) }; $effects.Add([HexagonEffect]::Write(1,0,$tile,$tile)) }
    elseif($Name -cmatch '^body_mean_[cn]\d+$'){ foreach($q in 0..2){ $effects.Add([HexagonEffect]::Read($q,0,$tile,$tile)) }; $effects.Add([HexagonEffect]::Write(3,0,$tile,$tile)) }
    elseif($Name -ceq 'history_copy_croutons'){ $turns=9; $changes=7,8,9,10,11,15; $effects.Add([HexagonEffect]::Read(7,-1024,2048,2048)); $effects.Add([HexagonEffect]::Write(8,-1024,2048,2048)) }
    elseif($Name -ceq 'body_leaky'){ $turns=3; $effects.Add([HexagonEffect]::Read(0,0,128,128)); $effects.Add([HexagonEffect]::Write(1,0,128,128)); $effects.Add([HexagonEffect]::Write(2,0,128,128)) }
    elseif($Name -ceq 'body_conv_post_j' -or $Name -ceq 'body_conv_istft_j'){   # seven taps: a tile each side. Plane 4 is not written; the second keeps half a tile
        $post=$Name -ceq 'body_conv_post_j'; $size=$post ? 8192L : 4096L; $effects.Add([HexagonEffect]::Read(2,0,0,64)); $effects.Add([HexagonEffect]::Read(3,0,0,1024))
        foreach($r in 0,1){ $effects.Add([HexagonEffect]::Read($r,-$size,$size,3*$size)) }; foreach($q in 0,1,2,3,5){ $effects.Add([HexagonEffect]::Write(5,$q*$planes,4096,($post ? 4096L : 2048L))) } }
    elseif($Name -ceq 'body_planes_spectrum_j'){
        $effects.Add([HexagonEffect]::Read(3,0,0,64)); foreach($q in 0,1,2,3,5){ $effects.Add([HexagonEffect]::Read(0,$q*$planes,4096,4096)) }
        $effects.Add([HexagonEffect]::Write(1,0,4096,4096)); $effects.Add([HexagonEffect]::Write(2,0,4096,4096)); $effects.Add([HexagonEffect]::Write(2,$Section.JoinLow,4096,4096)) }
    elseif($Name -ceq 'body_pcm_combine_pack_j'){
        $turns=3; foreach($q in 0,1,2,3,5){ $effects.Add([HexagonEffect]::Read(0,$q*$planes,4096,2048)) }; $effects.Add([HexagonEffect]::Write(1,0,4096,2048)); $effects.Add([HexagonEffect]::Write(2,0,320,320)) }
    else { return }
    [HexagonKernelEffects]::Create($Name,$turns,$effects.ToArray(),$changes)
}
function Test-KokoroLiveState {
    # -Steps: the emitted steps with the live_* labels. -Map: the layout's LiveState. One line per span; throws if a span fails.
    param([Parameter(Mandatory)][HexagonStep[]]$Steps,[Parameter(Mandatory)][object]$Map,[Parameter(Mandatory)][HexagonCatalog]$Catalog,
        # Only these sections, such as _c128; all when not given.
        [string[]]$Sections)
    # Main memory from 64 MB before the workspace, and the threads as the generator starts them.
    $memory=0x40000000L; $top=(@($Map.Sections.Values | ForEach-Object { $_.Slot+$_.StateBytes }) | Measure-Object -Maximum).Maximum
    $m=[HexagonReplay]::Create($Catalog,$Steps,8388608,$memory-67108864,[math]::Max($top,402653184L)+67108864); $base=$m.TcmAt
    $caller=[HexagonReplay]::Start($m,0,'',0x60000000L); $bases=@{18=$base;25=$memory;24=$m.SinkAt;20=0xa0000000L;21=0xb0000000L;22=0xb8000000L;23=0xc0000000L}
    $threads=[Collections.Generic.List[HexagonReplayThread]]::new(); $threads.Add($caller); $pool=$memory+$Map.Pool
    for($k=1;$k -lt $Map.Threads;$k++){ $one=[HexagonReplay]::Start($m,$k,'hvx_worker',0x60000000L+0x1000000L*$k); $one.Registers[0]=$pool+64*$k; $m.Words[$pool+64*$k+32]=$pool; $threads.Add($one) }
    if($m.Labels.ContainsKey('hmx_worker')){ $one=[HexagonReplay]::Start($m,4,'hmx_worker',0x64000000L); $one.Registers[0]=$memory+$Map.List; $threads.Add($one) }

    $failed=[Collections.Generic.List[string]]::new()
    if($Sections){ foreach($suffix in $Sections){ if(-not $Map.Sections.Contains($suffix)){ throw "There is no section $suffix." } } } else { $Sections=@($Map.Sections.Keys) }
    [long[]]$places=@(foreach($one in $Map.Sections.Values){ $memory+$one.Slot; $one.StateBytes })
    $kernels=@($m.Labels.Keys | Where-Object { $_.StartsWith('body_',[StringComparison]::Ordinal) -or $_ -ceq 'history_copy_croutons' })
    foreach($suffix in $Sections){
        $section=$Map.Sections[$suffix]; $m.StateFrom=$base+$section.StateFrom; $m.StateEnd=$m.StateFrom+$section.StateBytes; $m.StateShift=$memory+$section.Slot-$m.StateFrom
        foreach($name in $kernels){ $effects=Get-KokoroKernelEffects $name $section; if($effects){ [HexagonReplay]::SetKernel($m,$effects) } }
        $spans=@($m.Labels.Keys | Where-Object { $_.StartsWith("live_in$($suffix)_") } | ForEach-Object { [int]$_.Substring("live_in$($suffix)_".Length) } | Sort-Object)
        if(-not $spans.Count){ throw "Section $suffix has no span that starts from saved state." }
        # The span in the loop runs more than once: what it saves must also do for itself.
        $order=@(foreach($span in $spans){ $span; if($span -eq $Map.LoopSpan){ $span } }); [Array]::Clear($m.Memory)
        $ran=-1
        foreach($span in $order){
            # After a span that is not run here (the one that began the section, or the loop's later turns) the slot holds the
            # progress words of the steps before this one.
            if($section.Progress -and $ran -ne $span -and $ran -ne $span-1){ for($k=0;$k -lt $section.Progress.Count;$k++){ $m.Words[$memory+$section.Slot+$section.Progress.At-$section.StateFrom+4*$k]=$section.Progress.Spans[$span] } }
            $ran=$span; [HexagonReplay]::Begin($m)
            foreach($k in $bases.Keys){ $caller.Registers[$k]=$bases[$k] }; $caller.Registers[16]=$span; $caller.Registers[29]=0x60000000L; $caller.At=$m.Labels["live_in$($suffix)_$span"]
            $clock=[Diagnostics.Stopwatch]::StartNew(); [HexagonReplay]::RunTo($m,$threads,"live_out$($suffix)_$span")
            [HexagonReplay]::MarkUnsaved($m); $outside=[HexagonReplay]::UnknownOutside($m,$places); $unknown=$m.Lost+$outside[0]; $where=$outside[1] -lt 0 ? -1 : $outside[1]-$memory
            "Live state$suffix span $($span): $($m.Written) bytes written to main memory, $unknown unknown, $($m.KernelsRun) kernels, $($m.StepsRun) steps, $([math]::Round($clock.Elapsed.TotalSeconds,2)) s"
            if($unknown -or $m.Written -le $section.Tile){ $failed.Add("section $suffix, span $($span): $unknown unknown bytes from workspace offset $where, $($m.Written) written; first $($m.First -join ', ')") }
        }
    }
    if($failed.Count){ throw "The saved state is not complete. $($failed -join '; ')" }
}
