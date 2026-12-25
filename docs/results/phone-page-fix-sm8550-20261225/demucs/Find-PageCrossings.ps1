#requires -Version 7.4
# Read-only: decodes the step lists in weights.bin with the kernels in the library, and lists matrix reads whose two tiles lie in different VTCM pages.
param([string]$Root='C:\dev\demucs-phone-whole\Demucs-whole-phone-test\library',[ValidateSet('one','six')][string]$Job='one')
$ErrorActionPreference='Stop'
[byte[]]$so=[IO.File]::ReadAllBytes("$Root\$Job\libkokoro_generator_tail_skel.so"); [byte[]]$w=[IO.File]::ReadAllBytes("$Root\weights.bin")
$code=[uint32[]]::new([int][Math]::Floor($so.Length/4)); [Buffer]::BlockCopy($so,0,$code,0,4*$code.Length)
$here=@(0..($code.Length-1)|Where-Object{ ($code[$_] -band 0xFFFF3FFFL) -eq 0x6A490013L }); "add-pc r19 at: $(($here|ForEach-Object{ '0x{0:X}' -f (4*$_) }) -join ' ')"; [long]$base=4*$here[-1]
# step lists: back from the end
[int]$end=$w.Length; while([BitConverter]::ToUInt64($w,$end-8) -eq 0){ $end-=8 }; $end=[int]([Math]::Ceiling($end/32.0)*32)
$at=$end-32; while($at -ge 0 -and [BitConverter]::ToUInt32($w,$at) -lt (1 -shl 18) -and [BitConverter]::ToUInt32($w,$at+4) -lt 0x20000 -and [BitConverter]::ToUInt32($w,$at+4) -gt 0){ $at-=32 }
"steps from 0x{0:X} to 0x{1:X}: {2}" -f ($at+32),$end,(($end-$at-32)/32)
function Read-Kernel([long]$file){                                   # -> offsets of each product's data from r0, and bytes from one tile to the next
    $r=[long[]]::new(32); $r[0]=0; $r[29]=0; $seen=[Collections.Generic.SortedSet[long]]::new(); [long]$dy=-1; [int]$i=$file/4
    for([int]$n=0;$n -lt 4000;$n++){ $new=$r.Clone(); do{ [uint32]$u=$code[$i]; $i++; [int]$d=$u -band 31; [int]$s=($u -shr 16) -band 31; [int]$t=($u -shr 8) -band 31
            if(($u -band 0xF0000000L) -eq 0xB0000000L){ [long]$v=((($u -shr 21) -band 127) -shl 9) -bor (($u -shr 5) -band 511); if($v -ge 32768){ $v-=65536 }; $new[$d]=$r[$s]+$v }
            elseif(($u -band 0xFF200000L) -eq 0x71200000L){ [long]$v=((($u -shr 22) -band 3) -shl 14) -bor ($u -band 0x3FFF); $new[$s]=($new[$s] -band 0xFFFF0000L) -bor $v }
            elseif(($u -band 0xFF200000L) -eq 0x72200000L){ [long]$v=((($u -shr 22) -band 3) -shl 14) -bor ($u -band 0x3FFF); $new[$s]=($new[$s] -band 0xFFFFL) -bor ($v -shl 16) }
            elseif(($u -band 0xFFE00000L) -eq 0xF3000000L){ [long]$v=($r[$s]+$r[$t]) -band 0xFFFFFFFFL; if($v -ge 0x80000000L){ $v-=0x100000000L }; $new[$d]=$v }
            elseif(($u -band 0xFFE020FFL) -eq 0x920000F0L){ $null=$seen.Add($r[$s]); $dy=$r[$t] -band -2048 }
            elseif(($u -band 0xFFE00000L) -eq 0x52800000L){ return @{Data=@($seen);Dy=$dy} } }while(($u -band 0xC000) -eq 0x4000 -or ($u -band 0xC000) -eq 0x8000); $r=$new }
    @{Data=@($seen);Dy=$dy} }
$first=$null; $mats=@{}; $count=@{}; $places=@{}; [int]$steps=0; [int]$run=0; $prev=-1
# only the list of this job: 'one' is the first list. Its steps have no waits; it ends at the first step whose routine this library does not have as an entry
for([int]$o=$at+32;$o -lt $end;$o+=32){
    [uint32]$k=[BitConverter]::ToUInt32($w,$o); [long]$f=[BitConverter]::ToUInt32($w,$o+4)+$base; $steps++
    if(!$mats.ContainsKey($f)){ [bool]$is=$false; if($f+400 -lt $so.Length -and ($f%4) -eq 0){ for([int]$z=0;$z -lt 80;$z++){ [uint32]$u=$code[$f/4+$z]; if(($u -band 0xFFE020FFL) -eq 0x920000F0L){ $is=$true; break }; if(($u -band 0xFFE00000L) -eq 0x52800000L){ break } } }; $mats[$f]=if($is){ Read-Kernel $f }else{ $null } }
    $m=$mats[$f]; if(!$m){ continue }
    if((($k) -band 7) -ne 3){ continue }
    [long]$x=[BitConverter]::ToInt32($w,$o+8); [int]$c=[BitConverter]::ToInt32($w,$o+24)
    if(!$first){ $first=1; 'first matrix step: index {0}, kernel at 0x{1:X}, data at fast+0x{2:X}, {3} tiles, dy 0x{4:X}, products at {5}' -f $steps,$f,$x,$c,$m.Dy,(($m.Data|ForEach-Object{ $_ }) -join ' ') }
    foreach($p in 262144,1048576,2097152,4194304){ [bool]$hit=$false; for([int]$t=0;$t -lt $c -and !$hit;$t++){ foreach($q in $m.Data){ [long]$a=($x+$t*$m.Dy+$q) -band -2048L; if([Math]::Floor($a/$p) -ne [Math]::Floor(($a+$m.Dy+2047)/$p)){ $hit=$true; if($p -eq 1048576 -and !$places.shown){ $places.shown=1; 'first crossing of 1 MB: step {0}, tile {1}, product {2}: 0x{3:X} and 0x{4:X}' -f $steps,$t,$q,$a,($a+$m.Dy) }; break } } }; if($hit){ $count[$p]++ } }
    $count.all++
}
"matrix steps read as this job's kernels: $($count.all) of $steps steps (the lists of the other job have other addresses)"; foreach($p in 262144,1048576,2097152,4194304){ '{0,5} KB pages: {1} steps cross' -f ($p/1024),[int]$count[$p] }
