#requires -Version 7.4
# Combine the four byte planes of a two-group HMX conv (Kokoro.HmxConvPlanes.ps1) into 16-bit values.
# Groups 1 and 2 rebuild their biased 16-bit
# window w = high << 8 | low (bias 32768); the value is the sum of the signed windows, saturated to int16.
# -Groups 3 adds the low x low group of -WeightPlanes 2, whose window (shift L + 8, |w| < 128) is its low
# plane alone, sign-extended (tools/New-KokoroGenerator60x16Fixture.ps1 tables). With -Group3Shifts that window
# sits at shift L + 8 + g per channel (range +-127 * 2^g) and is sign-extended by a per-lane arithmetic shift of
# 8 - g, from halfword vectors at r2 + 1024 (one per 32-channel block, both halfwords of a lane equal).
#   -Mode Conv:     store the value biased (u16 = v + 32768): conv1 output C.
#   -Mode Residual: O = v * ratio_c (Q15 rounding multiply, per channel), R = sat(R + O), stored biased:
#                   conv2 output added into the residual stream in one pass.
# Native croutons: tile t, block ob at (t*OB + ob)*2048 in every plane and in the output; each 128-byte
# vector is a row pair x 32 channels; word lane j is channel 32*ob + j for both rows.
# r0 = plane base (plane p at r0 + p*PlaneStride; high bytes in odd positions), r1 = output tiles
# (Residual: also the R input), r2 = Residual: ratio Q15 per channel as int32[C] (low halfword used),
# r3 = tiles >= 1. r16..r27 are untouched.
function New-KokoroPlaneCombineSteps {
    param(
        [ValidateSet('Conv','Residual')][string] $Mode = 'Conv',
        [ValidateSet(64, 128, 256)][int] $Channels = 128,
        [ValidateSet(1,2,3)][int] $Groups = 2,
        [switch] $Group3Shifts,
        [Parameter(Mandatory)][ValidateRange(2048, 1073741824)][long] $PlaneStride,
        [string] $LabelPrefix = 'planecombine',
        [switch] $NoReturn,
        # Residual: read R from r5 instead of the output tiles r1 (the residual of another ring, written to r1).
        [switch] $FirstBlockOnly, [switch] $SeparateResidual,
        # The second group's bytes are in the even positions of planes 2 and 3 (Kokoro.HmxConvPlanes.ps1 -OnePass).
        [switch] $OnePass,
        # The noise convolution starts with R = 0. Its destination can be written directly.
        [switch] $ZeroResidual
    )
    if ($PlaneStride % 2048 -ne 0) { throw 'Plane stride must keep 2 KB tile alignment' }
    if ($FirstBlockOnly -and ($Mode -ne 'Conv' -or $Channels -ne 64)) { throw 'FirstBlockOnly expects a 64-channel convolution output.' }
    if ($SeparateResidual -and $Mode -ne 'Residual') { throw 'A separate residual source is a residual combine option.' }
    $ob = $Channels / 32
    # Per-block vector registers: residual ratios from v20 and group 3 shifts from v16 for up to four blocks; with eight
    # blocks (256 channels) a residual combine keeps ratios in v16..v23 and shifts in v8..v15 (v24, v25 are setup temps).
    $ratioBase = if ($ob -gt 4) { 16 } else { 20 }
    $shiftBase = if ($ob -gt 4 -and $Mode -eq 'Residual') { 8 } else { 16 }
    $s = [Collections.Generic.List[hashtable]]::new()
    $imm = { param([int]$r,[long]$v) $u=[long]([uint32]($v -band 0xffffffffL)); $s.Add(@{Op='lo';x=$r;i=($u -band 65535)}); $s.Add(@{Op='hi';x=$r;i=($u -shr 16)}) }
    & $imm 13 0xFF00FF00L; $s.Add(@{Op='vsplat';d=31;s=13})
    & $imm 13 0x00FF00FFL; $s.Add(@{Op='vsplat';d=30;s=13})
    & $imm 13 0x80008000L; $s.Add(@{Op='vsplat';d=29;s=13})
    $s.Add(@{Op='imm';d=8;i=8}); $s.Add(@{Op='imm';d=9;i=16}); $s.Add(@{Op='imm';d=7;i=0})
    & $imm 10 $PlaneStride
    if ($Mode -eq 'Residual') {
        # Per-channel Q15 ratio in both halfwords of each word lane, one vector per block.
        for ($b = 0; $b -lt $ob; $b++) {
            $s.Add(@{Op='addi';d=6;s=2;i=(128*$b)})
            $s.Add(@{Op='vload';d=($ratioBase+$b);s=6;Offset=0})
            $s.Add(@{Op='vasl-w';d=24;s=($ratioBase+$b);t=9})                # low halfword into the high one
            $s.Add(@{Op='vlsr-uw';d=25;s=24;t=9})                    # and back down: clear any high bits
            $s.Add(@{Op='vor';d=($ratioBase+$b);s=24;t=25})
        }
    }
    if ($Group3Shifts) {
        if ($Groups -ne 3) { throw 'Group 3 shifts need three groups' }
        for ($b = 0; $b -lt $ob; $b++) { $s.Add(@{Op='addi';d=6;s=2;i=(1024+128*$b)}); $s.Add(@{Op='vload';d=($shiftBase+$b);s=6;Offset=0}) }
    }
    $s.Add(@{Op='addi';d=15;s=3;i=0})
    $hardwareRowLoop = $RoundedKernels -and $Groups -le 2 -and !$NoReturn
    $tile = "${LabelPrefix}_tile"
    $s.Add(@{Op='label';Name=$tile})
    for ($b = 0; $b -lt $ob; $b++) {
        if($FirstBlockOnly -and $b -gt 0){ $s.Add(@{Op="addi";d=0;s=0;i=2048}); $s.Add(@{Op="addi";d=1;s=1;i=2048}); continue }
        $width=if($Group3Shifts -and $shiftBase -lt 16){1}else{4}
        $s.Add(@{Op='imm';d=14;i=(16/$width)})
        $pair = "${LabelPrefix}_b${b}"
        # -Groups 1: the second group's signed window is one constant per channel, at r2 + 1024 in both modes.
        if ($Groups -eq 1) { $s.Add(@{Op='addi';d=6;s=2;i=(1024+128*$b)}); $s.Add(@{Op='vload';d=24;s=6;Offset=0}) }
        if ($hardwareRowLoop) { $s.Add(@{Op='loop0-r';s=14;Label=$pair}) }
        $s.Add(@{Op='label';Name=$pair})
        # Planes: r0 (A1 high), r0+S (A1 low), r0+2S (A2 high), r0+3S (A2 low).
        $innerStart=$s.Count
        $s.Add(@{Op='vload';d=0;s=0;Offset=0})
        $s.Add(@{Op='add';d=11;s=0;t=10}); $s.Add(@{Op='vload';d=1;s=11;Offset=0})
        if ($Groups -gt 1) {
            $s.Add(@{Op='add';d=11;s=11;t=10}); $s.Add(@{Op='vload';d=2;s=11;Offset=0})
            $s.Add(@{Op='add';d=11;s=11;t=10}); $s.Add(@{Op='vload';d=3;s=11;Offset=0})
        }
        $pairs = @(if ($Groups -eq 1) { ,@(0,1) } else { @(0,1),@(2,3) })
        if ($Groups -eq 3) {
            # Low x low group: only its low plane (r0+5S) is read; the byte is its whole signed window.
            $s.Add(@{Op='add';d=11;s=11;t=10}); $s.Add(@{Op='add';d=11;s=11;t=10}); $s.Add(@{Op='vload';d=6;s=11;Offset=0})
            if ($Group3Shifts) { $s.Add(@{Op='vasr-hv';d=6;s=6;t=($shiftBase+$b)}) }   # sign-extend, times 2^g
            else { $s.Add(@{Op='vasr-h';d=6;s=6;t=8}) }                     # sign-extend the odd byte
        }
        foreach ($g in $pairs) {
            $s.Add(@{Op=$(if ($OnePass -and $g[0] -eq 2) { 'vshuffe-b' } else { 'vshuffo-b' });d=$g[0];s=$g[0];t=$g[1]})
            $s.Add(@{Op='vxor';d=$g[0];s=$g[0];t=29})                 # signed window
        }
        $s.Add(@{Op='vadd-h-sat';d=4;s=0;t=$(if ($Groups -eq 1) { 24 } else { 2 })})   # value, int16
        if ($Groups -eq 3) { $s.Add(@{Op='vadd-h-sat';d=4;s=4;t=6}) }
        if ($Mode -eq 'Residual') {
            $s.Add(@{Op='vmpy-h-rnd-sat';d=4;s=4;t=($ratioBase+$b)})          # O = v * ratio_c
            if (!$ZeroResidual) {
                $s.Add(@{Op='vload';d=5;s=$(if ($SeparateResidual) { 5 } else { 1 });Offset=0})
                $s.Add(@{Op='vxor';d=5;s=5;t=29})
                $s.Add(@{Op='vadd-h-sat';d=4;s=5;t=4})                    # R + O
            }
        }
        $s.Add(@{Op='vxor';d=4;s=4;t=29})
        $s.Add(@{Op='vstore';s=1;t=4;Offset=0})
        if($width -eq 4){
            $body=$s.GetRange($innerStart,$s.Count-$innerStart)
            $s.RemoveRange($innerStart,$body.Count)
            # Each row pair owns four temporaries. After the saturating add,
            # the output and residual can reuse the first two registers.
            foreach($step in $body){
                if($step.Op -eq 'add'){ $s.Add($step);continue }
                foreach($lane in 0..3){
                    $copy=$step.Clone()
                    $fields=switch($step.Op){
                        'vload' {'d';break}
                        'vstore' {'t';break}
                        'vlsr-uw' {'d';'s';break}
                        default {'d';'s';'t'}
                    }
                    foreach($field in $fields){if($step[$field] -eq 6){$copy[$field]=24+$lane}elseif($step[$field] -lt 6){$copy[$field]=(@(0,1,2,3,0,1)[$step[$field]])+4*$lane}}
                    if($copy.ContainsKey('Offset')){$copy.Offset=128*$lane}
                    $s.Add($copy)
                }
            }
        }
        if ($hardwareRowLoop) {
            $s.Add(@{Op='addi';d=0;s=0;i=(128*$width);Pack=2})
            $s.Add(@{Op='addi';d=1;s=1;i=(128*$width);Pack=[int][bool]$SeparateResidual})
            if ($SeparateResidual) { $s.Add(@{Op='addi';d=5;s=5;i=(128*$width);Pack=0}) }
        } else {
            $s.Add(@{Op='addi';d=0;s=0;i=(128*$width)}); $s.Add(@{Op='addi';d=1;s=1;i=(128*$width)})
            if ($SeparateResidual) { $s.Add(@{Op='addi';d=5;s=5;i=(128*$width)}) }
            $s.Add(@{Op='addi';d=14;s=14;i=-1})
            $s.Add(@{Op='gtu';d=0;s=14;t=7})
            $s.Add(@{Op='jump-p';u=0;Label=$pair})
        }
    }
    $s.Add(@{Op='addi';d=15;s=15;i=-1})
    $s.Add(@{Op='gtu';d=0;s=15;t=7})
    $s.Add(@{Op='jump-p';u=0;Label=$tile})
    if (-not $NoReturn) { $s.Add(@{Op='return'}) }
    $s.ToArray()
}

# Two-group combine for the decoder's channel counts: any whole number of 32-channel blocks, a
# loop over blocks, per-block ratios read from memory. Modes as New-KokoroPlaneCombineSteps, plus
#   -Mode Scale: R = sat(v * ratio_c), stored biased (no R input): the first term of a sum that a Residual pass completes,
#                as the decoder block's shortcut before (conv2 + conv1x1) / sqrt(2).
# r2 = ratios (Residual, Scale): 128 bytes per block, Q15 in both halfwords of word lane j (channel 32*ob + j).
# Uses r4..r15 and v0..v5, v20, v29..v31; r16..r27 are untouched.
function New-KokoroPlaneCombineLoopSteps {
    param(
        [ValidateSet('Conv','Residual','Scale')][string] $Mode = 'Conv',
        [ValidateRange(32, 2048)][int] $Channels = 1024,
        [Parameter(Mandatory)][ValidateRange(2048, 1073741824)][long] $PlaneStride,
        # Bytes added to the output pointer after each tile: the output is a wider tensor (tile stride 64 * Channels + skip).
        [ValidateRange(0, 1048576)][long] $OutputTileSkip = 0,
        [string] $LabelPrefix = 'planecombineloop',
        [switch] $NoReturn
    )
    if ($Channels % 32) { throw 'Channels must be whole 32-channel blocks' }
    if ($PlaneStride % 2048 -ne 0) { throw 'Plane stride must keep 2 KB tile alignment' }
    $ob = $Channels / 32
    $s = [Collections.Generic.List[hashtable]]::new()
    $imm = { param([int]$r,[long]$v) $u=[long]([uint32]($v -band 0xffffffffL)); $s.Add(@{Op='lo';x=$r;i=($u -band 65535)}); $s.Add(@{Op='hi';x=$r;i=($u -shr 16)}) }
    & $imm 13 0xFF00FF00L; $s.Add(@{Op='vsplat';d=31;s=13})
    & $imm 13 0x00FF00FFL; $s.Add(@{Op='vsplat';d=30;s=13})
    & $imm 13 0x80008000L; $s.Add(@{Op='vsplat';d=29;s=13})
    $s.Add(@{Op='imm';d=8;i=8}); $s.Add(@{Op='imm';d=7;i=0})
    & $imm 10 $PlaneStride
    $s.Add(@{Op='addi';d=15;s=3;i=0})
    $s.Add(@{Op='label';Name="${LabelPrefix}_tile"})
    $s.Add(@{Op='addi';d=4;s=2;i=0})                                    # ratio vector of block 0
    $s.Add(@{Op='imm';d=5;i=$ob})
    $s.Add(@{Op='label';Name="${LabelPrefix}_block"})
    if ($Mode -ne 'Conv') { $s.Add(@{Op='vload';d=20;s=4;Offset=0}) }
    $s.Add(@{Op='imm';d=14;i=16})
    $s.Add(@{Op='label';Name="${LabelPrefix}_pair"})
    $s.Add(@{Op='vload';d=0;s=0;Offset=0})
    $s.Add(@{Op='add';d=11;s=0;t=10}); $s.Add(@{Op='vload';d=1;s=11;Offset=0})
    $s.Add(@{Op='add';d=11;s=11;t=10}); $s.Add(@{Op='vload';d=2;s=11;Offset=0})
    $s.Add(@{Op='add';d=11;s=11;t=10}); $s.Add(@{Op='vload';d=3;s=11;Offset=0})
    foreach ($g in @(@(0,1),@(2,3))) {
        $s.Add(@{Op='vand';d=$g[0];s=$g[0];t=31})
        $s.Add(@{Op='vlsr-uw';d=$g[1];s=$g[1];t=8})
        $s.Add(@{Op='vand';d=$g[1];s=$g[1];t=30})
        $s.Add(@{Op='vor';d=$g[0];s=$g[0];t=$g[1]})
        $s.Add(@{Op='vxor';d=$g[0];s=$g[0];t=29})
    }
    $s.Add(@{Op='vadd-h-sat';d=4;s=0;t=2})
    if ($Mode -ne 'Conv') { $s.Add(@{Op='vmpy-h-rnd-sat';d=4;s=4;t=20}) }
    if ($Mode -eq 'Residual') {
        $s.Add(@{Op='vload';d=5;s=1;Offset=0})
        $s.Add(@{Op='vxor';d=5;s=5;t=29})
        $s.Add(@{Op='vadd-h-sat';d=4;s=5;t=4})
    }
    $s.Add(@{Op='vxor';d=4;s=4;t=29})
    $s.Add(@{Op='vstore';s=1;t=4;Offset=0})
    $s.Add(@{Op='addi';d=0;s=0;i=128}); $s.Add(@{Op='addi';d=1;s=1;i=128})
    $s.Add(@{Op='addi';d=14;s=14;i=-1})
    $s.Add(@{Op='gtu';d=0;s=14;t=7})
    $s.Add(@{Op='jump-p';u=0;Label="${LabelPrefix}_pair"})
    $s.Add(@{Op='addi';d=4;s=4;i=128})
    $s.Add(@{Op='addi';d=5;s=5;i=-1})
    $s.Add(@{Op='gtu';d=0;s=5;t=7})
    $s.Add(@{Op='jump-p';u=0;Label="${LabelPrefix}_block"})
    if ($OutputTileSkip -gt 0) { if ($OutputTileSkip % 128) { throw 'Output tile skip must keep vector alignment' }; & $imm 13 $OutputTileSkip; $s.Add(@{Op='add';d=1;s=1;t=13}) }
    $s.Add(@{Op='addi';d=15;s=15;i=-1})
    $s.Add(@{Op='gtu';d=0;s=15;t=7})
    $s.Add(@{Op='jump-p';u=0;Label="${LabelPrefix}_tile"})
    if (-not $NoReturn) { $s.Add(@{Op='return'}) }
    $s.ToArray()
}
