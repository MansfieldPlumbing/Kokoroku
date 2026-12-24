# Checks that a section's saved state (-LiveState) misses nothing the sound depends on.
#
# The generator writes a list of what each section keeps between spans. This does not read that list. It runs the emitted
# scalar code of every span from the start of its restore to the end of its save, on the calling thread, the HVX workers and the
# matrix thread, with all of VTCM marked unknown before the restore. Transfers and kernels carry the marks from what they read
# to what they write. An unknown tile in main memory at the end is state that the save or the restore left out.
#
# The only part kept by hand is what a kernel reads and writes, relative to its arguments (Leaf). A kernel with no such
# declaration stops the check. The threads take turns in a fixed order, which is enough here: whether they wait correctly for
# each other is not what this checks.
class KokoroLiveStateMachine {
    static [long]$V=0x10000000L; static [long]$W=0x40000000L; static [long]$Code=0x7e000000L; static [long]$M=0xffffffffL
    [int[]]$Op; [int[]]$D; [int[]]$S; [int[]]$T; [long[]]$I; [int[]]$U; [int[]]$To; [bool[]]$Pack; [bool[]]$New; [string[]]$Names
    [long[]]$Pc; [Collections.Generic.Dictionary[long,int]]$At=[Collections.Generic.Dictionary[long,int]]::new()
    [Collections.Generic.Dictionary[string,int]]$Labels=[Collections.Generic.Dictionary[string,int]]::new()
    [Collections.Generic.Dictionary[int,string]]$Leaves=[Collections.Generic.Dictionary[int,string]]::new()
    [Collections.Generic.Dictionary[long,long]]$Words=[Collections.Generic.Dictionary[long,long]]::new()
    # Marks per 64 bytes, 1 for unknown: VTCM, and main memory from 64 MB before the workspace. Dirty: written since the restore.
    [byte[]]$Vtcm=[byte[]]::new(131072); [byte[]]$Dirty=[byte[]]::new(131072); [byte[]]$Memory; [long]$MemoryAt
    [long]$StateFrom; [long]$StateEnd; [long]$SlotDelta; [long]$Tile; [long]$Planes; [long]$Kms; [long]$Ring; [long]$JoinPlanes; [long]$JoinLow; [Collections.IDictionary]$Reach
    [int]$Lock=-1; [long]$Written; [long]$Steps; [long]$Kernels; [object[]]$Threads
    # Unknown bytes sent to the caller's buffers (from 0x90000000), and the first kernels that wrote something unknown.
    [long]$Lost; [string]$Now=''; [Collections.Generic.List[string]]$First=[Collections.Generic.List[string]]::new()

    [byte] Unknown([long]$a,[long]$n) {
        if($a -ge [KokoroLiveStateMachine]::V -and $a -lt [KokoroLiveStateMachine]::V+8388608){
            $f=[int](($a-[KokoroLiveStateMachine]::V) -shr 6); $c=[int]((($a+$n-1-[KokoroLiveStateMachine]::V) -shr 6)-$f+1)
            if([Array]::IndexOf($this.Vtcm,[byte]1,$f,$c) -ge 0){ return 1 }; return 0 }
        if($a -ge $this.MemoryAt -and $a+$n -le $this.MemoryAt+64L*$this.Memory.Length){
            $f=[int](($a-$this.MemoryAt) -shr 6); $c=[int]((($a+$n-1-$this.MemoryAt) -shr 6)-$f+1)
            if([Array]::IndexOf($this.Memory,[byte]1,$f,$c) -ge 0){ return 1 } }
        return 0 }
    [void] Set([long]$a,[long]$n,[byte]$mark) {
        if(($a -band 63) -or ($n -band 63)){ throw "A write of $n bytes at $a is not made of whole lines." }
        if($mark -and $this.Now -and $this.First.Count -lt 6){ $this.First.Add("$($this.Now) at $a") }
        if($a -ge 0x90000000L){ $this.Written+=$n; if($mark){ $this.Lost+=$n }; return }
        if($a -ge [KokoroLiveStateMachine]::V -and $a+$n -le [KokoroLiveStateMachine]::V+8388608){
            $f=[int](($a-[KokoroLiveStateMachine]::V) -shr 6); [Array]::Fill($this.Vtcm,$mark,$f,[int]($n -shr 6)); [Array]::Fill($this.Dirty,[byte]1,$f,[int]($n -shr 6)); return }
        if($a -ge $this.MemoryAt -and $a+$n -le $this.MemoryAt+64L*$this.Memory.Length){
            [Array]::Fill($this.Memory,$mark,[int](($a-$this.MemoryAt) -shr 6),[int]($n -shr 6)); $this.Written+=$n; return }
        throw "A write at $a lies outside the workspace and VTCM." }
    [void] Copy([long]$from,[long]$to,[long]$n) {
        $base=[KokoroLiveStateMachine]::V; if($n -le 0){ throw "A transfer of $n bytes from $from to $to." }
        if($n -le 1024){ for([long]$o=0;$o -lt $n;$o+=4){ [long]$x=0; if($this.Words.TryGetValue($from+$o,[ref]$x)){ $this.Words[$to+$o]=$x } else { $null=$this.Words.Remove($to+$o) } } }
        elseif(($from -lt $this.StateEnd -and $from+$n -gt $this.StateFrom) -or ($to -lt $this.StateEnd -and $to+$n -gt $this.StateFrom)){   # the few words a large part of the state holds
            foreach($a in @($this.Words.Keys)){ if($a -ge $to -and $a -lt $to+$n -and -not $this.Words.ContainsKey($a-$to+$from)){ $null=$this.Words.Remove($a) } }
            foreach($a in @($this.Words.Keys)){ if($a -ge $from -and $a -lt $from+$n){ $this.Words[$a-$from+$to]=$this.Words[$a] } } }
        if($n -lt 64 -and ($to -band 63)+$n -le 64){ $this.Set($to-($to -band 63),64,$this.Unknown($from,$n)); return }   # a few words, such as a level table
        if($to -ge 0x90000000L){ $this.Written+=$n; if($this.Unknown($from,$n)){ $this.Lost+=$n }; return }   # sound for the caller, in any length
        if(($from -bor $to -bor $n) -band 63){ throw "A transfer of $n bytes from $from to $to is not made of whole lines." }
        for([long]$o=0;$o -lt $n;){
            # As long a run of equal marks as there is, so that a transfer costs a few calls.
            $mark=$this.Unknown($from+$o,64); [long]$run=64
            if($mark -eq 0){ if($this.Unknown($from+$o,$n-$o) -eq 0){ $run=$n-$o } else { while($o+$run -lt $n -and $this.Unknown($from+$o+$run,64) -eq 0){ $run+=64 } } }
            else { while($o+$run -lt $n -and $this.Unknown($from+$o+$run,64) -eq 1){ $run+=64 } }
            $this.Set($to+$o,$run,$mark); $o+=$run }
        # State that goes to or comes from its own place in the slot is the same there and in VTCM.
        $inside=if($to -ge $base -and $to -lt $base+8388608){ $to } else { $from }; $other=if($inside -eq $to){ $from } else { $to }
        if($inside -ge $this.StateFrom -and $inside+$n -le $this.StateEnd -and $other-$inside -eq $this.SlotDelta){ [Array]::Fill($this.Dirty,[byte]0,[int](($inside-$base) -shr 6),[int]($n -shr 6)) }
    }
    [long] Read([long]$a) {
        [long]$x=0; if($this.Words.TryGetValue($a,[ref]$x)){ return $x }
        if($a -ge $this.StateFrom -and $a -lt $this.StateEnd){ throw "A word of the state at VTCM $($a-[KokoroLiveStateMachine]::V) is read, and neither the restore nor the span has set it." }
        return 0 }
    # What a kernel reads and writes. A tile written is unknown if a tile it is made from is.
    [void] Leaf([string]$name,[long[]]$r) {
        $this.Kernels++; $this.Now=$name; $tileBytes=$this.Tile; $quarter=$this.Planes -shr 2
        if($name.StartsWith('body_turns')){
            $table=$this.Unknown($r[3],$this.Kms); $mirror=$name.Contains('_mirror')   # its second copy lies one ring below, a constant in the kernel
            for([long]$k=0;$k -lt $r[4];$k++){ $mark=$this.Unknown($r[0]+$k*$tileBytes,$tileBytes) -bor $table
                $this.Set($r[1]+$k*$tileBytes,$tileBytes,$mark); if($mirror){ $this.Set($r[1]-$this.Ring+$k*$tileBytes,$tileBytes,$mark) } } }
        elseif($name.StartsWith('body_convB_')){
            $constant=$this.Unknown($r[2],64) -bor $this.Unknown($r[3],64)
            # The tiles its taps reach, by branch and stage: the first and the last, from the tile it writes.
            [long[]]$tiles=$this.Reach[$name.Substring(11,5)]; $wide=($tiles[1]-$tiles[0]+1)*$tileBytes
            for([long]$k=0;$k -lt $r[4];$k++){ $from=($k+$tiles[0])*$tileBytes; $mark=$this.Unknown($r[0]+$from,$wide) -bor $this.Unknown($r[1]+$from,$wide) -bor $constant
                for($q=0;$q -lt 4;$q++){ $this.Set($r[5]+$q*$quarter+$k*$tileBytes,$tileBytes,$mark) } } }
        elseif($name.StartsWith('body_combine_conv_') -or $name.StartsWith('body_combine_residual_separate_')){
            $residual=$name.Contains('residual'); $constant=$this.Unknown($r[2],64)
            for([long]$k=0;$k -lt $r[3];$k++){ $mark=$constant; for($q=0;$q -lt 4;$q++){ $mark=$mark -bor $this.Unknown($r[0]+$q*$quarter+$k*$tileBytes,$tileBytes) }
                if($residual){ $mark=$mark -bor $this.Unknown($r[5]+$k*$tileBytes,$tileBytes) }; $this.Set($r[1]+$k*$tileBytes,$tileBytes,$mark) } }
        elseif($name.StartsWith('body_mean_')){
            for([long]$k=0;$k -lt $r[4];$k++){ $mark=[byte]0; for($q=0;$q -lt 3;$q++){ $mark=$mark -bor $this.Unknown($r[$q]+$k*$tileBytes,$tileBytes) }; $this.Set($r[3]+$k*$tileBytes,$tileBytes,$mark) } }
        elseif($name -ceq 'history_copy_croutons'){ for([long]$k=0;$k -lt $r[9];$k++){ $this.Set($r[8]-1024+2048*$k,2048,$this.Unknown($r[7]-1024+2048*$k,2048)) } }
        elseif($name -ceq 'body_leaky'){ for([long]$k=0;$k -lt $r[3];$k++){ $mark=$this.Unknown($r[0]+128*$k,128); $this.Set($r[1]+128*$k,128,$mark); $this.Set($r[2]+128*$k,128,$mark) } }
        elseif($name -ceq 'body_conv_post_j' -or $name -ceq 'body_conv_istft_j'){   # seven taps: a tile each side. Plane 4 is not written; the second keeps half a tile
            $post=$name -ceq 'body_conv_post_j'; $size=$(if($post){8192L}else{4096L}); $constant=$this.Unknown($r[2],64) -bor $this.Unknown($r[3],1024)
            for([long]$k=0;$k -lt $r[4];$k++){ $mark=$constant -bor $this.Unknown($r[0]+($k-1)*$size,3*$size) -bor $this.Unknown($r[1]+($k-1)*$size,3*$size)
                foreach($q in 0,1,2,3,5){ $this.Set($r[5]+$q*$this.JoinPlanes+4096*$k,$(if($post){4096L}else{2048L}),$mark) } } }
        elseif($name -ceq 'body_planes_spectrum_j' -or $name -ceq 'body_pcm_combine_pack_j'){
            $last=$name -ceq 'body_pcm_combine_pack_j'; $count=$(if($last){$r[3]}else{$r[4]}); $constant=$(if($last){[byte]0}else{$this.Unknown($r[3],64)}); $used=$(if($last){2048L}else{4096L})
            for([long]$k=0;$k -lt $count;$k++){ $mark=$constant; foreach($q in 0,1,2,3,5){ $mark=$mark -bor $this.Unknown($r[0]+$q*$this.JoinPlanes+4096*$k,$used) }
                $this.Set($r[1]+4096*$k,$used,$mark)
                if($last){ $this.Set($r[2]+320*$k,320,$mark) } else { $this.Set($r[2]+4096*$k,4096,$mark); $this.Set($r[2]+$this.JoinLow+4096*$k,4096,$mark) } } }
        else { throw "No reads and writes are declared for $name." }
        $this.Now=''
        # Nothing may rely on what a call leaves in the registers it may change.
        if($name -ceq 'history_copy_croutons'){ foreach($k in 7,8,9,10,11,15){ $r[$k]=0x33330000L } } else { for($k=0;$k -lt 16;$k++){ $r[$k]=0x33330000L }; $r[28]=0x33330000L } }

    # Runs one thread until it waits, or to $end. True at $end.
    [bool] Turn([hashtable]$thread,[int]$end) {
        [long[]]$r=$thread.R; [bool[]]$p=$thread.P; [long[]]$old=$thread.Old; [long[]]$q=$r; [int]$ip=$thread.Ip; [int]$jump=-1; $mask=[KokoroLiveStateMachine]::M; $codeAt=[KokoroLiveStateMachine]::Code
        [int[]]$ops=$this.Op; [int[]]$dd=$this.D; [int[]]$ss=$this.S; [int[]]$tt=$this.T; [long[]]$ii=$this.I; [bool[]]$packs=$this.Pack; [bool[]]$news=$this.New; [bool]$in=$false; [long]$count=0
        while($true){
            if($ip -eq $end){ $thread.Ip=$ip; $this.Steps+=$count; return $true }
            if(++$count -gt 2000000){ throw "Thread $($thread.K) does not wait or finish near $($this.Names[$ip])." }
            [int]$kind=$ops[$ip]; [bool]$more=$packs[$ip]; [int]$next=$ip+1; [bool]$yield=$false
            # A packet's instructions read the registers from before the packet.
            if($more -and -not $in){ [Array]::Copy($r,$old,32); $in=$true }
            $q=if($in -and -not $news[$ip]){ $old } else { $r }; [int]$into=$dd[$ip]; [long]$value=$ii[$ip]
            if($kind -lt 8){
                if($kind -eq 0){ $r[$into]=($r[$into] -band 0xffff0000L) -bor ($value -band 0xffff) }
                elseif($kind -eq 1){ $r[$into]=($r[$into] -band 0xffffL) -bor (($value -band 0xffff) -shl 16) }
                elseif($kind -eq 2){ $r[$into]=($q[$ss[$ip]]+$q[$tt[$ip]]) -band $mask }
                elseif($kind -eq 3){ $r[$into]=($q[$ss[$ip]]+$value) -band $mask }
                elseif($kind -eq 4){ $r[$into]=$this.Read(($q[$ss[$ip]]+$value) -band $mask) }
                elseif($kind -eq 5){ $this.Words[($q[$ss[$ip]]+$value) -band $mask]=$q[$tt[$ip]] }
                elseif($kind -eq 6){ $p[$into]=$q[$ss[$ip]] -eq $q[$tt[$ip]] }
                elseif($jump -lt 0 -and $p[$this.U[$ip]]){ $jump=$this.To[$ip] } }
            elseif($kind -lt 20){
                if($kind -eq 8){ $r[$into]=$value -band $mask }
                elseif($kind -eq 9){ $r[$into]=($q[$ss[$ip]] -shl $value) -band $mask }
                elseif($kind -eq 10){ $r[$into]=$q[$ss[$ip]] -band $q[$tt[$ip]] }
                elseif($kind -eq 11){ $r[$into]=($q[$ss[$ip]]-$q[$tt[$ip]]) -band $mask }
                elseif($kind -eq 12){ $r[$into]=$q[$ss[$ip]] -shr $value }
                elseif($kind -eq 13){ $p[$into]=$q[$ss[$ip]] -gt $q[$tt[$ip]] }
                elseif($kind -eq 14){ $r[$into]=($q[$ss[$ip]]*$q[$tt[$ip]]) -band $mask }
                elseif($kind -eq 15){ $r[$into]=$q[$ss[$ip]] -bor $q[$tt[$ip]] }
                elseif($kind -eq 16){ $r[$into]=$q[$ss[$ip]] -bxor $q[$tt[$ip]] }
                else { [long]$one=$q[$ss[$ip]]; [long]$two=$q[$tt[$ip]]; if($one -gt 0x7fffffffL){ $one-=0x100000000L }; if($two -gt 0x7fffffffL){ $two-=0x100000000L }
                    if($kind -eq 17){ $p[$into]=$one -gt $two } elseif($kind -eq 18){ $r[$into]=[math]::Max($one,$two) -band $mask } else { $r[$into]=[math]::Min($one,$two) -band $mask } } }
            elseif($kind -eq 20){ }
            elseif($kind -eq 21 -or $kind -eq 22){   # a call, by label or by address
                $target=if($kind -eq 21){ $this.To[$ip] } else { [int]$x=0; if(-not $this.At.TryGetValue($q[$ss[$ip]]-$codeAt,[ref]$x)){ throw "A call to $($q[$ss[$ip]]) near $($this.Names[$ip])." }; $x }
                [string]$leaf=''; if($this.Leaves.TryGetValue($target,[ref]$leaf)){ $this.Leaf($leaf,$r) } else { if($this.Names[$target] -ceq 'spin_failed'){ throw 'A wait gave up.' }; $r[31]=$codeAt+$this.Pc[$next]; $next=$target } }
            elseif($kind -eq 23){ $r[$into]=$codeAt+$this.Pc[$ip]+$value }
            elseif($kind -eq 24){ $yield=$true }
            elseif($kind -eq 25){ $a=($q[$ss[$ip]]+$value) -band $mask; $r[$into]=$this.Read($a); $r[$into+1]=$this.Read($a+4) }
            elseif($kind -eq 26){ $a=($q[$ss[$ip]]+$value) -band $mask; $this.Words[$a]=$q[$tt[$ip]]; $this.Words[$a+4]=$q[$tt[$ip]+1] }
            elseif($kind -eq 27){ $a=$r[29]-8; $this.Words[$a]=$r[30]; $this.Words[$a+4]=$r[31]; $r[30]=$a; $r[29]=$a-$value }
            elseif($kind -eq 28 -or $kind -eq 29){
                if($kind -eq 28){ $a=$r[30]; $r[30]=$this.Read($a); $r[31]=$this.Read($a+4); $r[29]=$a+8 }
                [int]$x=0; if(-not $this.At.TryGetValue($r[31]-$codeAt,[ref]$x)){ throw "A return to $($r[31]) near $($this.Names[$ip])." }; $next=$x }
            elseif($kind -eq 30 -or $kind -eq 31){ $a=$q[$(if($kind -eq 30){ $ss[$ip] } else { $tt[$ip] })]; $this.Copy($this.Read($a+8),$this.Read($a+12),($this.Read($a+4) -band 0xffffff)) }
            elseif($kind -eq 32){ $r[$into]=0 }
            elseif($kind -eq 33){ $r[$into]=0; $r[$into+1]=0 }   # the time stands still, so that no wait gives up
            elseif($kind -eq 34){
                if($value -eq 0x1d){   # the matrix lock: r5 is 2 to try, 1 to leave
                    if($r[5] -eq 2){ if($this.Lock -lt 0 -or $this.Lock -eq $thread.K){ $this.Lock=$thread.K; $r[0]=0 } else { $r[0]=1; $yield=$true } }
                    else { if($this.Lock -eq $thread.K){ $this.Lock=-1 }; $r[0]=0 } }
                elseif($value -eq 0x20){ if($this.Read($r[0]) -eq $r[1]){ $next=$ip; $yield=$true } else { $r[0]=0 } }
                elseif($value -eq 0x11 -or $value -eq 0x55){ $r[0]=0 }
                else { throw "Trap $value is not known here." } }
            elseif($kind -eq 35){ $r[$into]=$this.Read($q[$ss[$ip]]); $thread.Reserved=$q[$ss[$ip]]; $thread.Seen=$r[$into] }
            elseif($kind -eq 36){ $a=$q[$ss[$ip]]; $p[$into]=($thread.Reserved -eq $a -and $this.Read($a) -eq $thread.Seen); if($p[$into]){ $this.Words[$a]=$q[$tt[$ip]] }; $thread.Reserved=-1L }
            elseif($kind -eq 37){   # the lock of a build with MatrixLockApi waits instead of failing
                $import=$this.Names[$ip]; if($import -cmatch 'hmx_lock'){ if($this.Lock -ge 0 -and $this.Lock -ne $thread.K){ $next=$ip; $yield=$true } else { $this.Lock=$thread.K; $r[0]=0 } }
                elseif($import -cmatch 'hmx_unlock'){ if($this.Lock -eq $thread.K){ $this.Lock=-1 }; $r[0]=0 } else { throw "A call to $import is not known here." } }
            # Vectors outside the kernels, such as the fills of a tile's end: a vector is unknown if one it is made from is.
            elseif($kind -eq 38){ $thread.V[$into]=0 }
            elseif($kind -eq 39){ $thread.V[$into]=$this.Unknown(($q[$ss[$ip]]+$value) -band $mask,128) }
            elseif($kind -eq 40){ $this.Set(($q[$ss[$ip]]+$value) -band $mask,128,$thread.V[$tt[$ip]]) }
            elseif($kind -eq 41){ $thread.V[$into]=$thread.V[$ss[$ip]] -bor $thread.V[$tt[$ip]] }
            else { throw "The step $($this.Names[$ip]) is not known here: a kernel without a declaration?" }
            if(-not $more){ $in=$false; if($jump -ge 0){ $next=$jump; $jump=-1 } }
            $ip=$next
            if($yield -and -not $in){ $thread.Ip=$ip; $this.Steps+=$count; return $false }
        }
        return $false }
}

function Test-KokoroLiveState {
    # -Steps: the emitted steps with the live_* labels. -Map: the layout's LiveState. One line per span; throws if a span fails.
    param([Parameter(Mandatory)][object]$Steps,[Parameter(Mandatory)][object]$Map,
        # Only these sections, such as _c128; all when not given.
        [string[]]$Sections)
    $isa=Get-InstructionSet; $n=$Steps.Count; $m=[KokoroLiveStateMachine]::new(); $base=[KokoroLiveStateMachine]::V; $memory=[KokoroLiveStateMachine]::W
    foreach($name in 'Op','D','S','T','U','To'){ $m.$name=[int[]]::new($n+1) }; $m.I=[long[]]::new($n+1); $m.Pc=[long[]]::new($n+1); $m.Pack=[bool[]]::new($n+1); $m.New=[bool[]]::new($n+1); $m.Names=[string[]]::new($n+1)
    $codes=[Collections.Generic.Dictionary[string,int]]::new(); $k=0
    foreach($op in 'lo','hi','add','addi','load','store','eq','jump-p','imm','asl-i','and','sub','lsr-i','gtu','mpyi','or','xor','gt','max','min','nothing','call-direct','callr','add-pc','pause','load-d','store-d','allocframe','dealloc-return','return','dmstart','dmlink','dmwait','hwticks','trap0','load-locked','store-locked','got-call','vsplat','vload','vstore','vand'){ $codes[$op]=$k++ }
    foreach($op in 'label','syncht','release-at','barrier','isync'){ $codes[$op]=20 }
    foreach($op in 'vor','vxor','vadd-w'){ $codes[$op]=41 }
    $lengths=[Collections.Generic.Dictionary[string,int]]::new(); $pc=0L; $near=''; $jumps=[Collections.Generic.List[int]]::new()
    [int[]]$ops=$m.Op; [int[]]$dd=$m.D; [int[]]$ss=$m.S; [int[]]$tt=$m.T; [int[]]$uu=$m.U; [long[]]$ii=$m.I; [long[]]$pcs=$m.Pc; [bool[]]$packs=$m.Pack; [bool[]]$news=$m.New; [string[]]$names=$m.Names
    for($k=0;$k -lt $n;$k++){
        [hashtable]$step=$Steps[$k]; [string]$op=$step['Op']; $pcs[$k]=$pc; $code=-1; if(-not $codes.TryGetValue($op,[ref]$code)){ $code=99 }; $ops[$k]=$code
        if($op -ceq 'label'){ $near=$step['Name']; $m.Labels[$near]=$k }; $names[$k]=$near
        if($code -eq 99){ $names[$k]="$op after $near" }   # never run: only its length counts
        elseif($code -ne 20){
            if($op -ceq 'got-call'){ $names[$k]=$step['Import'] }
            $x=$step['d']; if($null -eq $x){ $x=$step['x'] }; if($null -ne $x){ $dd[$k]=$x }; $x=$step['s']; if($null -ne $x){ $ss[$k]=$x }; $x=$step['t']; if($null -ne $x){ $tt[$k]=$x }; $x=$step['u']; if($null -ne $x){ $uu[$k]=$x }
            $x=$step['Offset']; if($null -eq $x){ $x=$step['Bytes']; if($null -eq $x){ $x=$step['i'] } }; if($null -ne $x){ $ii[$k]=$x }
            if($code -eq 7 -or $code -eq 21){ $jumps.Add($k) } }
        if($step['Pack']){ $packs[$k]=$true }; if($step['New']){ $news[$k]=$true }
        if(-not $m.At.ContainsKey($pc)){ $m.At[$pc]=$k }
        $length=0; if(-not $lengths.TryGetValue($op,[ref]$length)){ $length=& $isa.Length $step; $lengths[$op]=$length }; $pc+=$length }
    foreach($k in $jumps){ $m.To[$k]=$m.At[$m.Pc[$m.Labels[$Steps[$k].Label]]] }
    foreach($name in $m.Labels.Keys){ if($name -cmatch '^(body_turns(_mirror)?_[cn]\d+(_next)?|body_convB_b\d_s\d_[cn]\d+|body_combine_(conv|residual|residual_separate)_[cn]\d+|body_mean_[cn]\d+|body_leaky|body_(conv_post|conv_istft|planes_spectrum|pcm_combine_pack)_j|history_copy_croutons)$'){ $m.Leaves[$m.At[$m.Pc[$m.Labels[$name]]]]=$name } }

    # Main memory from 64 MB before the workspace, and the threads as the generator starts them.
    $m.MemoryAt=$memory-67108864; $top=(@($Map.Sections.Values | ForEach-Object { $_.Slot+$_.StateBytes }) | Measure-Object -Maximum).Maximum; $m.Memory=[byte[]]::new([int](([math]::Max($top,402653184L)+67108864) -shr 6))
    $start={param([int]$k,[int]$ip) $r=[long[]]::new(32); for($q=0;$q -lt 32;$q++){ $r[$q]=0x33330000L }; $r[29]=0x60000000L+0x1000000L*$k; @{K=$k;Ip=$ip;R=$r;P=[bool[]]::new(4);V=[byte[]]::new(32);Old=[long[]]::new(32);Reserved=-1L;Seen=0L} }
    $caller=& $start 0 0; $bases=@{18=$base;25=$memory;24=0x90000000L;20=0xa0000000L;21=0xb0000000L;22=0xb8000000L;23=0xc0000000L}
    $threads=[Collections.Generic.List[hashtable]]::new(); $threads.Add($caller); $pool=$memory+$Map.Pool
    for($k=1;$k -lt $Map.Threads;$k++){ $one=& $start $k $m.Labels['hvx_worker']; $one.R[0]=$pool+64*$k; $m.Words[$pool+64*$k+32]=$pool; $threads.Add($one) }
    if($m.Labels.ContainsKey('hmx_worker')){ $one=& $start 4 $m.Labels['hmx_worker']; $one.R[0]=$memory+$Map.List; $threads.Add($one) }

    $failed=[Collections.Generic.List[string]]::new()
    if($Sections){ foreach($suffix in $Sections){ if(-not $Map.Sections.Contains($suffix)){ throw "There is no section $suffix." } } } else { $Sections=@($Map.Sections.Keys) }
    foreach($suffix in $Sections){
        $section=$Map.Sections[$suffix]; $m.StateFrom=$base+$section.StateFrom; $m.StateEnd=$m.StateFrom+$section.StateBytes; $m.SlotDelta=$memory+$section.Slot-$m.StateFrom
        $m.Tile=$section.Tile; $m.Planes=$section.Planes; $m.Kms=$section.Kms; $m.Ring=$section.Ring; $m.JoinPlanes=$section.JoinPlanes; $m.JoinLow=$section.JoinLow; $m.Reach=$section.Reach; $first=[int]($section.StateFrom -shr 6); $lines=[int]($section.StateBytes -shr 6); $slotAt=[int](($memory+$section.Slot-$m.MemoryAt) -shr 6)
        $spans=@($m.Labels.Keys | Where-Object { $_.StartsWith("live_in$($suffix)_") } | ForEach-Object { [int]$_.Substring("live_in$($suffix)_".Length) } | Sort-Object)
        if(-not $spans.Count){ throw "Section $suffix has no span that starts from saved state." }
        # The span in the loop runs more than once: what it saves must also do for itself.
        $order=@(foreach($span in $spans){ $span; if($span -eq $Map.LoopSpan){ $span } }); [Array]::Fill($m.Memory,[byte]0)
        $ran=-1
        foreach($span in $order){
            # After a span that is not run here (the one that began the section, or the loop's later turns) the slot holds the
            # progress words of the steps before this one.
            if($section.Progress -and $ran -ne $span -and $ran -ne $span-1){ for($k=0;$k -lt $section.Progress.Count;$k++){ $m.Words[$memory+$section.Slot+$section.Progress.At-$section.StateFrom+4*$k]=$section.Progress.Spans[$span] } }
            $ran=$span
            [Array]::Fill($m.Vtcm,[byte]1); [Array]::Fill($m.Dirty,[byte]0); $m.Written=0; $m.Lost=0; $m.First.Clear(); $m.Kernels=0; $m.Steps=0
            foreach($a in @($m.Words.Keys | Where-Object { $_ -ge $base -and $_ -lt $base+8388608 })){ $null=$m.Words.Remove($a) }
            foreach($k in $bases.Keys){ $caller.R[$k]=$bases[$k] }; $caller.R[16]=$span; $caller.R[29]=0x60000000L; $caller.Ip=$m.Labels["live_in$($suffix)_$span"]; $end=$m.Labels["live_out$($suffix)_$span"]
            $clock=[Diagnostics.Stopwatch]::StartNew(); $idle=0; $before=-1L; $done=$false
            while(-not $done){ foreach($thread in $threads){ if($m.Turn($thread,$(if($thread.K){ -1 } else { $end }))){ $done=$true; break } }
                if($m.Kernels -eq $before){ if(++$idle -gt 5000){ throw "Section $suffix, span $($span): the threads wait for each other." } } else { $before=$m.Kernels; $idle=0 } }
            # A place this span changed and did not save holds something older in the slot.
            for($k=0;($k=[Array]::IndexOf($m.Dirty,[byte]1,$first+$k,$lines-$k)) -ge 0;){ $k-=$first; $m.Memory[$slotAt+$k]=1; if(++$k -ge $lines){ break } }
            $unknown=$m.Lost; $where=-1L
            for($k=0;$k -lt $m.Memory.Length -and ($k=[Array]::IndexOf($m.Memory,[byte]1,$k)) -ge 0;$k++){ $slot=$false
                foreach($other in $Map.Sections.Values){ $from=[long](($memory+$other.Slot-$m.MemoryAt) -shr 6); if($k -ge $from -and $k -lt $from+($other.StateBytes -shr 6)){ $k=[int]($from+($other.StateBytes -shr 6)-1); $slot=$true; break } }
                if(-not $slot){ if(-not $unknown){ $where=64L*$k+$m.MemoryAt-$memory }; $unknown+=64 } }
            $good=-not $unknown -and $m.Written -gt $section.Tile
            "Live state$suffix span $($span): $($m.Written) bytes written to main memory, $unknown unknown, $($m.Kernels) kernels, $($m.Steps) steps, $([math]::Round($clock.Elapsed.TotalSeconds,1)) s"
            if(-not $good){ $failed.Add("section $suffix, span $($span): $unknown unknown bytes from workspace offset $where, $($m.Written) written; first $($m.First -join ', ')") }
        }
    }
    if($failed.Count){ throw "The saved state is not complete. $($failed -join '; ')" }
}
