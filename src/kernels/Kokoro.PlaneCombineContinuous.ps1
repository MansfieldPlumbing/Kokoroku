#requires -Version 7.4
# The plane combines of Kokoro.PlaneCombine.ps1 with one accumulator group (-Groups 1, same arithmetic, layout and
# arguments) as one pipeline over a tile's row pairs, scheduled by PSC's PacketIssue. Every channel block's constants stay
# in registers, so the pipeline does not restart when the channel block changes. Residual is the separate-residual form.
#   r0 planes (high, then low at +PlaneStride), r1 output, r2 record: ratios int32[C], at +1024 the second group's constant
#   per channel, r3 tiles, r5 the residual's tile (Residual only). r16..r27 are untouched.
# -Groups 3 is the form of the fronts and the noise (-Groups 3 -Group3Shifts there): two high and low plane pairs and the low
# plane at 5 * PlaneStride, shifted by the halfwords at r2 + 1024. Mode Residual then has no residual input (-ZeroResidual).
$script:ContinuousCombinePrograms=@{}
function Get-KokoroContinuousCombineProgram {
    param([ValidateSet('Conv','Residual')][string]$Mode,[ValidateSet(128,256)][int]$Channels,[ValidateSet(1,3)][int]$Groups=1)
    $key="$Mode $Channels $Groups"; if($script:ContinuousCombinePrograms.ContainsKey($key)){ return $script:ContinuousCombinePrograms[$key] }
    # G and T stand for the row pair's block: New-KokoroPlaneCombineContinuousSteps gives each block its own register.
    $kernel=@('hi|load|h||0','lo|load|l||1','vshuffo-b|alu|a|h l|','vxor|alu|b|a bias|','vadd-h-sat|alu|c|b G|')
    if($Groups -eq 3){
        $kernel=@('hi|load|h||0','lo|load|l||1','hi2|load|h2||3','lo2|load|l2||4','low|load|l3||5','vshuffo-b|alu|a|h l|','vshuffo-b|alu|a2|h2 l2|','vxor|alu|b|a bias|','vxor|alu|b2|a2 bias|',
            'vasr-hv|shift|e|l3 G|','vadd-h-sat|alu|c|b b2|','vadd-h-sat|alu|w|c e|')
        if($Mode -ceq 'Residual'){ $kernel+='vmpy-h-rnd-sat|multiplyOne|o|w T|','vxor|alu|y|o bias|' } else { $kernel+='vxor|alu|y|w bias|' }
    }
    elseif($Mode -ceq 'Residual'){ $kernel+='vmpy-h-rnd-sat|multiplyOne|o|c T|','residual|load|r||2','vxor|alu|x|r bias|','vadd-h-sat|alu|s|x o|','vxor|alu|y|s bias|' }
    else { $kernel+='vxor|alu|y|c bias|' }
    $kernel+='out|store||y|9'
    # Registers 16 to 31 hold the constants of up to eight blocks, so the schedule has v0 to v15, or more where they need fewer.
    $registers=if($Groups -eq 3 -and $Mode -ceq 'Conv'){ 24 } else { 16 }
    $result=Get-KokoroIssueProgram -Kernel $kernel -Constants @('bias','G','T') -Iterations ($Channels/2) -Registers $registers -Name 'combine'
    $script:ContinuousCombinePrograms[$key]=$result; $result
}
function New-KokoroPlaneCombineContinuousSteps {
    param([ValidateSet('Conv','Residual')][string]$Mode='Conv',[ValidateSet(128,256)][int]$Channels=128,
        [Parameter(Mandatory)][ValidateRange(2048,1073741824)][long]$PlaneStride,[string]$LabelPrefix='planecombinecontinuous',[ValidateSet(1,3)][int]$Groups=1)
    if($PlaneStride % 2048 -ne 0){ throw 'Plane stride must keep 2 KB tile alignment' }
    $program=Get-KokoroContinuousCombineProgram -Mode $Mode -Channels $Channels -Groups $Groups; $blocks=$Channels/32
    $s=[Collections.Generic.List[hashtable]]::new()
    $s.Add(@{Op='lo';x=13;i=0x8000}); $s.Add(@{Op='hi';x=13;i=0x8000}); $s.Add(@{Op='vsplat';d=0;s=13})
    $u=[long]([uint32]$PlaneStride); $s.Add(@{Op='lo';x=10;i=($u -band 65535)}); $s.Add(@{Op='hi';x=10;i=($u -shr 16)}); $s.Add(@{Op='add';d=11;s=0;t=10})
    if($Groups -eq 3){ $s.Add(@{Op='add';d=7;s=11;t=10}); $s.Add(@{Op='add';d=8;s=7;t=10}); $s.Add(@{Op='add';d=9;s=8;t=10}); $s.Add(@{Op='add';d=9;s=9;t=10}) }
    $s.Add(@{Op='addi';d=6;s=2;i=1024})
    for($b=0;$b -lt $blocks;$b++){
        $s.Add(@{Op='vload';d=(24+$b);s=6;Offset=(128*$b)})
        if($Mode -ceq 'Residual'){ $s.Add(@{Op='vload';d=(16+$b);s=2;Offset=(128*$b)}) }
    }
    # The ratio's low halfword in both halfwords of its word.
    if($Mode -ceq 'Residual'){ for($b=0;$b -lt $blocks;$b++){ $s.Add(@{Op='vshuffe-h';d=(16+$b);s=(16+$b);t=(16+$b)}) } }
    $head=Group-HexagonPackets $s.ToArray(); $s=[Collections.Generic.List[hashtable]]::new(); foreach($step in $head){ $s.Add($step) }
    $s.Add(@{Op='label';Name="${LabelPrefix}_tile"})
    foreach($packet in $program.Packets){
        $members=@($packet.Members); if(-not $members.Count){ $s.Add(@{Op='addi';d=13;s=13;i=0}); continue }
        for($m=0;$m -lt $members.Count;$m++){
            $x=$members[$m]; $op=$program.Info[$x.Operation][0]; $block=[int][math]::Floor(($x.Iteration+$packet.Shift)/16)
            $reads=@(foreach($r in $x.Reads){ if($r -eq 1){ 24+$block } elseif($r -eq 2){ 16+$block } else { $r } })
            $step=switch -CaseSensitive ($op){
                'hi' { @{Op=$(if($x.Joined){'vload-tmp-post'}else{'vload-post'});d=$x.Writes[0];s=0;i=1}; break }
                'lo' { @{Op=$(if($x.Joined){'vload-tmp-post'}else{'vload-post'});d=$x.Writes[0];s=11;i=1}; break }
                'hi2' { @{Op=$(if($x.Joined){'vload-tmp-post'}else{'vload-post'});d=$x.Writes[0];s=7;i=1}; break }
                'lo2' { @{Op=$(if($x.Joined){'vload-tmp-post'}else{'vload-post'});d=$x.Writes[0];s=8;i=1}; break }
                'low' { @{Op=$(if($x.Joined){'vload-tmp-post'}else{'vload-post'});d=$x.Writes[0];s=9;i=1}; break }
                'residual' { @{Op=$(if($x.Joined){'vload-tmp-post'}else{'vload-post'});d=$x.Writes[0];s=5;i=1}; break }
                'out' { @{Op='vstore-post';s=1;t=$reads[0];i=1}; break }
                default { @{Op=$op;d=$x.Writes[0];s=$reads[0];t=$reads[1]} }
            }
            $step.Pack=[int]($m -lt $members.Count-1); $s.Add($step)
        }
    }
    $s.Add(@{Op='addi';d=3;s=3;i=-1}); $s.Add(@{Op='imm';d=14;i=0}); $s.Add(@{Op='gtu';d=0;s=3;t=14}); $s.Add(@{Op='jump-p';u=0;Label="${LabelPrefix}_tile"})
    $s.Add(@{Op='return'})
    $s.ToArray()
}
