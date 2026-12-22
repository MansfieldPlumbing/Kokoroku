#requires -Version 7.4
# HMX int8 dilated Conv1d (same padding) over a two-plane input, two accumulator groups per output
# tile, each stored as two exact byte planes.
#   A1 = sum (h - 128) * Wh                      high window x high weights
#   A2 = sum l * Wh  [+ sum (h - 128) * Wl]      low window x high weights [+ high window x low weights]
#   A3 = sum l * Wl                              (-WeightPlanes 2 only) low window x low weights
# The conv value is A1 * 256 + A2 [+ A3 / 256]. The low x low product is kept: with absmax scales the
# low planes are only 18-27 dB (inputs) and 35-40 dB (weights) below their signals, and omitting it cost
# 1.1-1.3 dB PCM on the frozen 42 dB plan (2026-10-07 simulation). Each group leaves through a retained saturating store and a
# wrapping store, so with power-of-two table
# scales the four byte planes are exact bytes of a 16-bit window of each group.
#
# Calling convention (plain function, caller-saved registers only):
#   r0 = high window tile 0 (u8, zero point 128), r1 = low window tile 0 (u8, zero point 0), same
#        crouton addressing as Kokoro.HmxConv.ps1; PAD halo tiles precede and follow each.
#   r2 = Wh, consumption order group g, tap k, input block cb, 2 KB each (as Kokoro.HmxConv.ps1).
#   r3 = column tables, 512*groups bytes per output block ob: for each group, high then low (256 B each).
#   r4 = number of 32-row output tiles (>= 1).
#   r5 = plane output base: plane p = 2*group + (0 high, 1 low) of output tile tb, block ob at
#        r5 + p*PlaneStride + (tb*OB + ob)*2048, the byte in the odd position of each halfword.
#   With -WeightPlanes 2, Wl follows Wh directly (r2 + groups*Kernel*CB*2048), same order.
function New-KokoroHmxConvPlanesSteps {
    param(
        [ValidateSet(64, 128, 256, 512)][int] $InputChannels = 128,
        [ValidateSet(64, 128, 256)][int] $OutputChannels = 128,
        [ValidateSet(3, 7, 11)][int] $Kernel = 3,
        [ValidateSet(1, 3, 5)][int] $Dilation = 1,
        [ValidateSet(1, 2)][int] $WeightPlanes = 1,
        [Parameter(Mandatory)][ValidateRange(2048, 1073741824)][long] $PlaneStride,
        [string] $LabelPrefix = 'hmxconvplanes',
        [switch] $NoReturn,
        # Column-table stride in accumulator groups (default: this conv's own). 3 lets a one-plane conv read tables laid
        # out for -WeightPlanes 2, using their first two groups.
        [ValidateRange(0, 3)][int] $TableGroups = 0,
        # Rows every tap reads before the centred position: output row m then reads input rows m - TapDelay - reach to
        # m - TapDelay + reach, so with TapDelay >= reach the convolution reads only rows at or before m (backward).
        # Each product retains its original weight panel; output row m is the centred output at row m - TapDelay.
        [switch] $LowByteOnlyGroup3, [switch] $FirstOutputBlockOnly,
        # One weight plane, one pass: each input halfword holds the high byte (zero point 128) in its odd position and the
        # low byte (zero point 0) in its even one, so one accumulation computes both groups (r1 is not read). Group 0's
        # planes keep their values in odd bytes as before; group 1's are in the even bytes of planes 2 and 3.
        [switch] $OnePass,
        # One weight plane without a low input plane: the second group is one constant per channel, which the
        # combine reads from the record (Kokoro.FoldedTables.ps1), so it is neither accumulated nor stored.
        [switch] $FirstGroupOnly,
        [int[]] $ActivePanels, [ValidateRange(0, 32)][int] $TapDelay = 0
    )
    [int]$cb = $InputChannels / 32; [int]$ob = $OutputChannels / 32; [int]$groups = $OutputChannels / 64
    $accGroups = if ($WeightPlanes -eq 2) { 3 } else { 2 }
    $tableStride = if ($TableGroups) { $TableGroups } else { $accGroups }
    if ($FirstOutputBlockOnly -and $groups -ne 1) { throw 'FirstOutputBlockOnly requires a 64-channel output.' }
    if ($tableStride -lt $accGroups) { throw 'Table stride must cover every accumulator group' }
    if ($OnePass -and $WeightPlanes -ne 1) { throw 'One pass takes one weight plane.' }
    $wlOffset = $groups * $Kernel * $cb * 2048
    [int]$half = ($Kernel - 1) / 2
    if ($Dilation * $half -gt 31) { throw 'Tap shift exceeds one crouton' }
    if ($PlaneStride % 2048 -ne 0) { throw 'Plane stride must keep 2 KB tile alignment' }
    $s = [Collections.Generic.List[hashtable]]::new()
    $imm = { param([int]$r,[long]$v) $u=[long]([uint32]($v -band 0xffffffffL)); $s.Add(@{Op='lo';x=$r;i=($u -band 65535)}); $s.Add(@{Op='hi';x=$r;i=($u -shr 16)}) }
    $dy = $cb * 2048
    & $imm 9 ($dy -bor 0x7ff)                          # :single activation range
    $s.Add(@{Op='imm'; d=10; i=0x7ff})                # weight :deep range
    $s.Add(@{Op='imm'; d=11; i=0})                    # store Rt, loop compare zero
    # One MAC sequence: activation base register, weight base register.
    $macs = { param([int]$act,[int]$wt)
        # Visit neighboring taps in each input crouton. Weight panels retain their original offsets.
        $stream=[Collections.Generic.List[hashtable]]::new()
        for($c=0;$c -lt $cb;$c++){
            for($k=0;$k -lt $Kernel;$k++){
                $shift=$Dilation*($k-$half)-$TapDelay
                $tile=[int][Math]::Floor($shift/32);$row=$shift-32*$tile

                $panel=$k*$cb+$c
                if($ActivePanels -and $panel -notin $ActivePanels){continue}
                $stream.Add(@{Offset=(($tile*$cb+$c)*2048+(($row -shr 1)*128)+2*($row -band 1));Weight=(2048*$panel)})
            }
        }
        $priorAddress=0;$priorRegister=$wt
        for($at=0;$at -lt $stream.Count;$at+=3){
            $count=[Math]::Min(3,$stream.Count-$at)
            for($n=0;$n -lt $count;$n++){
                $ar=@(8,6,14)[$n];$wr=@(12,7,15)[$n]
                $next=$stream[$at+$n]
                $delta=$next.Weight-$priorAddress
                if($delta -lt -32768 -or $delta -gt 32767){& $imm $wr $delta;$s.Add(@{Op='add';d=$wr;s=$priorRegister;t=$wr;Pack=1})}
                else{$s.Add(@{Op='addi';d=$wr;s=$priorRegister;i=$delta;Pack=1})}
                $s.Add(@{Op='addi';d=$ar;s=$act;i=$next.Offset})
                $priorAddress=$next.Weight;$priorRegister=$wr
            }
            for($n=0;$n -lt $count;$n++){
                $s.Add(@{Op='hmx-pair';Act='act-ub-single';Wt='wt-b-deep';s=@(8,6,14)[$n];t=9;u=@(12,7,15)[$n];v=10})
            }
        }
    }
    $compact=($groups -gt 1 -and -not $NoReturn)
    # With one weight plane the low input plane adds nothing outside the 256-channel section ($RoundedKernels).
    $lowPlane=-not $RoundedKernels -or $WeightPlanes -ne 1 -or $LabelPrefix -like '*_c256'
    if($compact -and -not $RoundedKernels){ $s.Add(@{Op='allocframe';Bytes=8}); $s.Add(@{Op='store';s=29;t=28;Offset=0}) }
    $s.Add(@{Op='label'; Name="${LabelPrefix}_tile"})
    if($compact -and -not $RoundedKernels){ $s.Add(@{Op='imm';d=28;i=$groups}); $s.Add(@{Op='label';Name="${LabelPrefix}_group"}) }
    elseif($compact){
        $s.Add(@{Op='imm';d=15;i=$groups})
        $s.Add(@{Op='loop0-r';s=15;Label="${LabelPrefix}_group"})
        $s.Add(@{Op='label';Name="${LabelPrefix}_group"})
    }
    for ($g = 0; $g -lt $groups; $g++) {
        if($compact -and $g -gt 0){break}
        $gw = $g * $Kernel * $cb * 2048
        foreach ($group in 0..($accGroups - 1)) {
            if (($OnePass -or $FirstGroupOnly) -and $group -gt 0) { continue }
            $s.Add(@{Op='mxclracc'})
            if ($group -eq 0) {
                & $imm 15 $gw; $s.Add(@{Op='add'; d=13; s=2; t=15}); & $macs 0 13
            } elseif ($group -eq 1) {
                & $imm 15 $gw; $s.Add(@{Op='add'; d=13; s=2; t=15}); if ($lowPlane) { & $macs 1 13 }
                if ($WeightPlanes -eq 2) { & $imm 15 ($wlOffset + $gw); $s.Add(@{Op='add'; d=13; s=2; t=15}); & $macs 0 13 }
            } else {
                & $imm 15 ($wlOffset + $gw); $s.Add(@{Op='add'; d=13; s=2; t=15}); if ($lowPlane) { & $macs 1 13 }
            }
            foreach ($h in 0, 1) {
                if($FirstOutputBlockOnly -and $h -gt 0){continue}
                $o = 2 * $g + $h
                foreach ($plane in $(if ($OnePass) { 0..3 } else { 0, 1 })) {
                    if($group -eq 2 -and $plane -eq 0 -and $LowByteOnlyGroup3){continue}
                    $p = 2 * $group + $plane
                    $s.Add(@{Op='addi'; d=14; s=3; i=(512 * $tableStride * $o + 256 * $p)})
                    $s.Add(@{Op='bias-mxmem2'; s=14})
                    & $imm 15 ($p * $PlaneStride + 2048 * $o)
                    $s.Add(@{Op='add'; d=14; s=5; t=15})
                    # Only an output half's last store releases the accumulator.
                    $s.Add(@{Op=$(if ($plane % 2 -eq 0) { 'mxmem-after-retain-sat-ub' } elseif ($OnePass -and $plane -eq 1) { 'mxmem-after-retain-ub' } else { 'mxmem-after-ub' }); s=14; t=11})
                }
            }
        }
    }
    if($compact){
        & $imm 15 ($Kernel*$cb*2048); $s.Add(@{Op='add';d=2;s=2;t=15})
        if($RoundedKernels){
            $s.Add(@{Op='addi';d=3;s=3;i=(1024*$tableStride);Pack=2})
            $s.Add(@{Op='addi';d=5;s=5;i=4096;Pack=0})
        } else {
            $s.Add(@{Op='addi';d=3;s=3;i=(1024*$tableStride)})
            $s.Add(@{Op='addi';d=5;s=5;i=4096})
            $s.Add(@{Op='addi';d=28;s=28;i=-1}); $s.Add(@{Op='gtu';d=0;s=28;t=11}); $s.Add(@{Op='jump-p';u=0;Label="${LabelPrefix}_group"})
        }
        & $imm 15 (-$groups*$Kernel*$cb*2048); $s.Add(@{Op='add';d=2;s=2;t=15}); $s.Add(@{Op='addi';d=3;s=3;i=(-1024*$groups*$tableStride)})
    }
    if ($dy -le 32767) { $s.Add(@{Op='addi'; d=0; s=0; i=$dy}); $s.Add(@{Op='addi'; d=1; s=1; i=$dy}) }
    else { & $imm 15 $dy; $s.Add(@{Op='add'; d=0; s=0; t=15}); $s.Add(@{Op='add'; d=1; s=1; t=15}) }   # 512-channel tiles: 32 KB
    if(-not $compact){$s.Add(@{Op='addi'; d=5; s=5; i=($ob * 2048)})}
    $s.Add(@{Op='addi'; d=4; s=4; i=-1})
    $s.Add(@{Op='gtu'; d=0; s=4; t=11})
    $s.Add(@{Op='jump-p'; u=0; Label="${LabelPrefix}_tile"})
    if($compact -and -not $RoundedKernels){ $s.Add(@{Op='load';d=28;s=29;Offset=0}); $s.Add(@{Op='dealloc-return'}) } elseif (-not $NoReturn) { $s.Add(@{Op='return'}) }
    $s.ToArray()
}

# The same conv for the decoder's shapes: any whole number of 32-channel input blocks and 64-channel
# output groups, kernel 1 or 3. Output groups are a loop (code size independent of the channel count) and each tap walks
# its activation pointer by register, so offsets are not bound by addi's range. Calling convention, weight order, table
# layout and plane output as New-KokoroHmxConvPlanesSteps; also uses r6, r7 and r28 (caller-saved).

function New-KokoroHmxConvPlanesLoopSteps {
    param(
        [ValidateRange(32, 2048)][int] $InputChannels = 1120,
        [ValidateRange(64, 2048)][int] $OutputChannels = 1024,
        [ValidateSet(1, 3, 5, 7, 11)][int] $Kernel = 3,
        [ValidateSet(1, 3, 5)][int] $Dilation = 1,
        [ValidateSet(1, 2)][int] $WeightPlanes = 1,
        [Parameter(Mandatory)][ValidateRange(2048, 1073741824)][long] $PlaneStride,
        [string] $LabelPrefix = 'hmxconvloop',
        [switch] $NoReturn,
        # Rows every tap reads before the centred position, as New-KokoroHmxConvPlanesSteps: output row m is the centred
        # output at row m - TapDelay, and with TapDelay >= reach the convolution reads only rows at or before m.
        [int[]] $ActivePanels, [ValidateRange(0, 32)][int] $TapDelay = 0
    )
    if ($InputChannels % 32) { throw 'Input channels must be whole 32-channel blocks' }
    if ($OutputChannels % 64) { throw 'Output channels must be whole 64-channel groups' }
    [int]$cb = $InputChannels / 32; [int]$ob = $OutputChannels / 32; [int]$groups = $OutputChannels / 64
    $accGroups = if ($WeightPlanes -eq 2) { 3 } else { 2 }
    $groupWeights = $Kernel * $cb * 2048; $wlOffset = $groups * $groupWeights
    [int]$half = ($Kernel - 1) / 2
    if ($Dilation * $half -gt 31) { throw 'Tap shift exceeds one crouton' }
    if ($PlaneStride % 2048 -ne 0) { throw 'Plane stride must keep 2 KB tile alignment' }
    $s = [Collections.Generic.List[hashtable]]::new()
    $imm = { param([int]$r,[long]$v) $u=[long]([uint32]($v -band 0xffffffffL)); $s.Add(@{Op='lo';x=$r;i=($u -band 65535)}); $s.Add(@{Op='hi';x=$r;i=($u -shr 16)}) }
    # d = s + v, through r15 when v is outside addi's range.
    $addc = { param([int]$d,[int]$src,[long]$v)
        if ($v -ge -32768 -and $v -le 32767) { $s.Add(@{Op='addi'; d=$d; s=$src; i=[int]$v}) }
        else { & $imm 15 $v; $s.Add(@{Op='add'; d=$d; s=$src; t=15}) } }
    $dy = $cb * 2048
    & $imm 9 ($dy -bor 0x7ff)                          # :single activation range
    $s.Add(@{Op='imm'; d=10; i=0x7ff})                # weight :deep range
    $s.Add(@{Op='imm'; d=11; i=0})                    # store Rt, loop compare zero
    $macs = { param([int]$act,[int]$wt)
        $previous=-1
        $s.Add(@{Op='addi'; d=12; s=$wt; i=0})
        for ($k = 0; $k -lt $Kernel; $k++) {
            $shift = $Dilation * ($k - $half) - $TapDelay
            [int]$tile = [math]::Floor($shift / 32); [int]$row = $shift - 32 * $tile
            & $addc 8 $act (($tile * $cb) * 2048 + (($row -shr 1) -shl 7) + (($row -band 1) -shl 1))
            for ($c = 0; $c -lt $cb; $c++) {
                $s.Add(@{Op='hmx-pair'; Act='act-ub-single'; Wt='wt-b-deep'; s=8; t=9; u=12; v=10})
                $s.Add(@{Op='addi'; d=8; s=8; i=2048})
                $s.Add(@{Op='addi'; d=12; s=12; i=2048})
            }
        }
    }
    $s.Add(@{Op='label'; Name="${LabelPrefix}_tile"})
    $s.Add(@{Op='addi'; d=7; s=2; i=0})               # group weights
    $s.Add(@{Op='addi'; d=28; s=3; i=0})              # group column tables
    $s.Add(@{Op='imm'; d=6; i=$groups})
    $s.Add(@{Op='label'; Name="${LabelPrefix}_group"})
    foreach ($group in 0..($accGroups - 1)) {
        $s.Add(@{Op='mxclracc'})
        if ($group -eq 0) { & $macs 0 7 }
        elseif ($group -eq 1) {
            if (-not $RoundedKernels -or $WeightPlanes -ne 1 -or $LabelPrefix -like '*_c256') { & $macs 1 7 }
            if ($WeightPlanes -eq 2) { & $addc 13 7 $wlOffset; & $macs 0 13 }
        } else { & $addc 13 7 $wlOffset; if (-not $RoundedKernels -or $WeightPlanes -ne 1 -or $LabelPrefix -like '*_c256') { & $macs 1 13 } }
        foreach ($h in 0, 1) {
            foreach ($plane in 0, 1) {
                $p = 2 * $group + $plane
                $s.Add(@{Op='addi'; d=14; s=28; i=(512 * $accGroups * $h + 256 * $p)})
                $s.Add(@{Op='bias-mxmem2'; s=14})
                & $addc 14 5 ($p * $PlaneStride + 2048 * $h)
                $s.Add(@{Op=$(if ($plane -eq 0) { 'mxmem-after-retain-sat-ub' } else { 'mxmem-after-ub' }); s=14; t=11})
            }
        }
    }
    & $addc 7 7 $groupWeights
    $s.Add(@{Op='addi'; d=28; s=28; i=(1024 * $accGroups)})
    $s.Add(@{Op='addi'; d=5; s=5; i=4096})            # two output blocks per group: after the loop r5 has moved OB * 2048
    $s.Add(@{Op='addi'; d=6; s=6; i=-1})
    $s.Add(@{Op='gtu'; d=0; s=6; t=11})
    $s.Add(@{Op='jump-p'; u=0; Label="${LabelPrefix}_group"})
    & $addc 0 0 $dy; & $addc 1 1 $dy
    $s.Add(@{Op='addi'; d=4; s=4; i=-1})
    $s.Add(@{Op='gtu'; d=0; s=4; t=11})
    $s.Add(@{Op='jump-p'; u=0; Label="${LabelPrefix}_tile"})
    if (-not $NoReturn) { $s.Add(@{Op='return'}) }
    $s.ToArray()
}
