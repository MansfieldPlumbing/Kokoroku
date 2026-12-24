# The live generator's input on this PC, with random speech-like ticks and no phone or model. The same speech cut in many ways
# has to give the same slots, levels and speech samples to the last byte, equal to ones worked out plainly.
# Also: gaps, interruptions, ending, and positions past 32 bits. Pass -Assembly (the class compiled by PSC); one -Part per process.
param([Parameter(Mandatory)][string]$Assembly,[ValidateSet('Cuts','Parts','Voices','Gaps','Far')][string[]]$Part=@('Cuts','Parts','Voices','Gaps','Far'),[switch]$FollowPitch)
# Without -FollowPitch, both kinds of levels are tested: steady, and following the pitch.
if(-not $PSBoundParameters.ContainsKey('FollowPitch')){ foreach($one in $false,$true){ "FollowPitch=$one"; & $PSCommandPath @PSBoundParameters -FollowPitch:$one }; return }
$ErrorActionPreference='Stop'
$type=[Reflection.Assembly]::LoadFile((Resolve-Path -LiteralPath $Assembly).Path).GetType('KokoroLiveInput',$true)
$random=[Random]::new(20261223); $scales=[double[]]::new(512); for($c=0;$c -lt 512;$c++){ $scales[$c]=0.0001+$random.NextDouble()/8000 }
$live=0,31,32,300,511; $new={ $f=$type::new(2,2,458752,460416,462848,1,5417); $f.Following=[bool]$FollowPitch; $f.Voice(0,184,51); $f.Voice(1,130,30); $f }
$speech={param([int]$n) $h=[float[]]::new($n); for($i=0;$i -lt $n;$i++){ $h[$i]=$random.Next(5) ? 90+160*$random.NextDouble() : 0 }
    $f=@{}; foreach($c in $live){ $v=[float[]]::new($n); for($i=0;$i -lt $n;$i++){ $v[$i]=4*$random.NextDouble()-2 }; $f[$c]=$v }; [pscustomobject]@{Ticks=$n;Hertz=$h;Field=$f} }
$say={param($feed,$one,[int]$at,[int]$n,[int]$who=0) if(-not $feed.Fits($n)){ throw 'No room though no span was ready.' }
    $field=[float[]]::new(512*$n); foreach($c in $live){ [Array]::Copy($one.Field[$c],$at,$field,$c*$n,$n) }; $h=[float[]]::new($n); [Array]::Copy($one.Hertz,$at,$h,0,$n); $feed.Add($field,$h,$scales,$who) }
$slot=[byte[]]::new(462848)
# A span's level sets: no more than four, in order, each the voice's state at its first tick (its own, or the running one) worked out plainly from all the speech
# before it ($box.Said: From, Hertz, Who), and none more than 1.6 s old while someone speaks.
$right={param($feed,$levels,[long]$k,$said)
    if($levels.Length -gt 8){ throw 'More than four level sets.' }; $table=[int[]]$type::Switches($levels)
    for($e=1;$e -lt 4;$e++){ if($e -gt 1 -and $table[2*$e] -le $table[2*$e-2] -and $table[2*$e] -ne 2147483647){ throw "Switches out of order: $table" }; if($table[2*$e] -ne 2147483647 -and ($table[2*$e] -ge 120 -or $table[2*$e+8] -ne 6*$table[2*$e] -or $table[2*$e+1] -ne $e)){ throw "Switch table $table" } }
    for($e=0;$e -lt $levels.Length;$e+=2){ $s=$levels[$e]; $from=$feed.SetFrom[$s%256]; $got=[double[]]$feed.Level($s); $mean=@{0=184.0;1=130.0}; $var=@{0=51.0*51;1=30.0*30}; $step=$FollowPitch ? 0.0041579966 : 0.0
        if(-not $FollowPitch -and $s -gt 0 -and $feed.SetVoice[$s%256] -eq $feed.SetVoice[($s-1)%256]){ throw "Set $s starts though the voice goes on." }
        foreach($one in $said){ for($i=0;$i -lt $one.Hertz.Length -and $one.From+$i -lt $from;$i++){ if($one.Hertz[$i] -gt 10){ $off=[double]$one.Hertz[$i]-$mean[$one.Who]; $mean[$one.Who]+=$step*$off; $var[$one.Who]=(1-$step)*($var[$one.Who]+$step*$off*$off) } } }
        $who=[int]$got[0]; if([Math]::Abs($got[1]-$mean[$who]) -gt 1e-6 -or [Math]::Abs($got[2]-[Math]::Sqrt($var[$who])) -gt 1e-6){ throw "Set $s at tick $from : $got, not $($mean[$who]) $([Math]::Sqrt($var[$who]))." }
        foreach($one in $said){ if($from -ge $one.From -and $from -lt $one.From+$one.Hertz.Length -and $one.Who -ne $who){ throw "Set $s is another voice's." } } } }
# Hands over every ready span: a digest of all it holds goes to $log, and the speech samples found so far are counted in $box.
$take={param($feed,$log,$box) while($feed.Ready()){ $k=$feed.Next; $all=[Security.Cryptography.IncrementalHash]::CreateHash('SHA256'); $levels=[long[]]$feed.Levels(); $all.AppendData([Text.Encoding]::ASCII.GetBytes("$levels")); for($e=0;$e -lt $levels.Length;$e+=2){ $all.AppendData([Text.Encoding]::ASCII.GetBytes([string]::Join(' ',[double[]]$feed.Level($levels[$e])))) }; if($box.Said){ & $right $feed $levels $k $box.Said }
    $feed.Take($slot); $all.AppendData($slot); $log.Add([Convert]::ToHexString($all.GetHashAndReset()))
    $pairs=[int[]]$feed.Speech($k); for($i=1;$i -lt $pairs.Length;$i+=2){ $box.Samples+=$pairs[$i] }; if($box.Check){ . $box.Check $k } } }
if('Cuts' -in $Part){ foreach($total in 1,53,369,370,541,1700,2943){
    $one=& $speech $total; $first=$null
    for($cut=0;$cut -lt 3;$cut++){
        $feed=& $new; $log=[Collections.Generic.List[string]]::new(); $box=@{Samples=0L;Said=$(if(-not $cut){ @([pscustomobject]@{From=0L;Hertz=[float[]]$one.Hertz;Who=0}) })}; $at=0
        if(-not $cut){ $box.Check={param($k) $tile=[Math]::Max(0,12*$k-1); $frame=$k ? 384*$k+16 : 0
            foreach($c in $live){ for($t=32*$tile;$t -lt 32*($tile+($k ? 14 : 13));$t+=3){ $o=$t-32*$tile; $o=($o -shr 5)*32768+($c -shr 5)*2048+4*($c%32)+64*(($t%32) -band 30)+2*($t%2)
                $want=$t -lt $total ? 32768+[Math]::Clamp([int][Math]::Round([double]$one.Field[$c][$t]/$scales[$c]),-32767,32767) : 32768; if([BitConverter]::ToUInt16($slot,$o) -ne $want){ throw "Field at tick $t channel $c of $total." } } }
            for($i=0;$i -lt 416;$i++){ $want=$i -lt ($k ? 388 : 404) -and $frame+$i -lt $total ? [int][Math]::Round([double]$one.Hertz[$frame+$i]*65536) : 0; if([BitConverter]::ToInt32($slot,458752+4*$i) -ne $want){ throw "Pitch at $($frame+$i) of $total." } } } }
        while($at -lt $total){ $n=[Math]::Min($total-$at,$(switch($cut){0{942}1{$random.Next(1,90)}2{$random.Next(1,943)}})); & $say $feed $one $at $n; $at+=$n; & $take $feed $log $box }
        $feed.Flush(); & $take $feed $log $box; $sound=$log.Count; if($box.Samples -ne 300*$total){ throw "$($box.Samples) samples for $total ticks." }
        if(115200*$sound-4640 -lt 300*$total -or ($sound -gt 1 -and 115200*($sound-1)-4640 -ge 300*$total)){ throw "$sound spans for $total ticks." }
        $feed.End(); if($feed.Spans -ne [Math]::Max($sound,2)+3){ throw "End mark $($feed.Spans) after $sound spans." }; & $take $feed $log $box; if($log.Count -ne $feed.Spans){ throw 'The end was not reached.' }
        $digest=$log -join ' '; $first ??= $digest; if($digest -cne $first){ throw "Cut $cut of $total ticks changed the generator's input." } }
    "Ticks=$total Spans=$sound+$($log.Count-$sound) the same for 3 cuts, and right" } }
if('Parts' -in $Part){
    $drain={param($feed,$log) while($feed.Ready()){ $levels=[long[]]$feed.Levels(); $log.Add([string]::Join(',',$levels)); for($e=0;$e -lt $levels.Length;$e+=2){ $log.Add([string]::Join(',',[double[]]$feed.Level($levels[$e]))) }; $feed.Take($slot); $log.Add([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($slot))) } }
    # A piece laid down in parts, its first span handed over before the rest is there, is the same as the piece whole.
    foreach($n in 385,420,541,942){ foreach($before in 0,37,300){ $lead=& $speech ([Math]::Max(1,$before)); $one=& $speech $n; $digest=@(); $early=0
        foreach($split in 0,1,2){ $feed=& $new; $log=[Collections.Generic.List[string]]::new(); $box=@{Samples=0L}
            if($before){ & $say $feed $lead 0 $before; if($before -eq 300){ $feed.Flush(); & $take $feed $log $box } }
            $flat=[float[]]::new(512*$n); foreach($c in $live){ [Array]::Copy([float[]]$one.Field[$c],0,$flat,$c*$n,$n) }; $cells=$type::Round($flat,$scales); $sets=$feed.Sets
            $feed.Plan($one.Hertz,0); $all=$feed.Sets-$sets; $cutAt=@{0=@();1=@($feed.Lead());2=@(100,250,$feed.Lead())}[$split]; $from=0
            foreach($to in @($cutAt)+$n){ if($to -le $from -or $to -gt $n){ continue }; $m=$to-$from; $some=[uint16[]]::new(512*$m); for($b=0;$b -lt 16;$b++){ [Array]::Copy($cells,32*($b*$n+$from),$some,32*$b*$m,32*$m) }
                $feed.LayPart($some,$one.Hertz,$from); if($feed.Sets-$sets -ne $all){ throw 'A part made levels.' }; $from=$to
                if($split -eq 1 -and $to -lt $n){ if(-not $feed.Ready()){ throw 'The lead is too short.' }; $early++; $denied=$false; try{ $feed.Flush() }catch{ $denied=$true }; if(-not $denied){ throw 'Flushed inside a piece.' } }
                & $drain $feed $log }
            $feed.Flush(); & $drain $feed $log; $digest+=$log -join ' ' }
        if($digest[1] -cne $digest[0] -or $digest[2] -cne $digest[0]){ throw "$n ticks after $before sound different in parts." }
        # Interrupted between two parts: the rest is forgotten, its levels too.
        $feed=& $new; $long=$one.Hertz.Length -gt 416 ? $one.Hertz : [float[]]::new(500); $feed.Plan($long,0); $feed.LayPart([uint16[]]::new(512*416),$long,0); $feed.Take($slot); $feed.Drop(); if($feed.Rest -or $feed.Ready() -or $feed.Sets -gt 1 -and $feed.SetFrom[$feed.Sets-1] -ge $feed.Ticks){ throw 'Something of a dropped piece stayed.' }; & $say $feed $one 0 $n; $feed.Flush() } }
    'In parts and whole: the same slots and levels, and nothing left of a dropped rest' }
if('Voices' -in $Part){
    # Two voices in turn, with rests: each keeps its own state. Then an interruption, after which it is as if the rest was never said.
    $feed=& $new; $log=[Collections.Generic.List[string]]::new(); $said=[Collections.Generic.List[object]]::new(); $box=@{Samples=0L;Said=$said}; $who=0
    foreach($n in 300,500,20,942,60,400){ $one=& $speech $n; $said.Add([pscustomobject]@{From=$feed.Ticks;Hertz=$one.Hertz;Who=$who}); & $say $feed $one 0 $n $who; $who=1-$who; & $take $feed $log $box; if($n -eq 20){ $feed.Flush(); & $take $feed $log $box } }
    $feed.Flush(); & $take $feed $log $box; $one=& $speech 900; $two=& $speech 700; $from=$feed.Ticks; $said.Add([pscustomobject]@{From=$from;Hertz=$one.Hertz;Who=1}); & $say $feed $one 0 900 1; & $take $feed $log $box; $feed.Drop(); $kept=$feed.Ticks
    $state=[double[]]($feed.Mean[0],$feed.Mean[1]); $last=[double[]]$feed.Level($feed.Sets-1); if($feed.SetFrom[($feed.Sets-1)%256] -ge $kept){ throw 'A level of dropped speech stayed.' }
    $two=& $speech 700; & $say $feed $two 0 700 0; $feed.Flush(); $n=0; while($feed.Ready()){ foreach($e in 0..($feed.Levels().Length/2-1)){ $q=[double[]]$feed.Level($feed.Levels()[2*$e]); if($q[0] -eq 0){ $n++ } }; $feed.Take($slot) }; if(-not $n){ throw 'The answer has no level of its voice.' }
    "Two voices in turn, each with a state of its own; $n levels after an interruption" }
if('Gaps' -in $Part){
    $feed=& $new; $log=[Collections.Generic.List[string]]::new(); $box=@{Samples=0L}; $sum=0
    foreach($n in 40,400,942,7,370){ $one=& $speech $n; & $say $feed $one 0 $n; & $take $feed $log $box; $feed.Flush(); & $take $feed $log $box; $sum+=$n
        if($box.Samples -ne 300*$sum){ throw "After a flush $($box.Samples) samples of $(300*$sum) were out." }; if($n -eq 942){ foreach($i in 1..3){ $feed.Idle(); & $take $feed $log $box } }; if($feed.Fits(942) -ne $true){ throw 'No room after a flush.' } }
    if($box.Samples -ne 300*$sum){ throw 'Idle spans gave speech.' }
    # Interrupted with speech laid down but not handed over: it leaves no trace in what follows.
    $one=& $speech 900; & $say $feed $one 0 900; & $take $feed $log $box; $feed.Drop(); if($feed.Ready()){ throw 'A dropped span is ready.' }; $was=$box.Samples; $now=$feed.Ticks
    $two=& $speech 100; & $say $feed $two 0 100; $feed.Flush(); $box.Check={param($k) $tile=12*$k-1; foreach($c in $live){ for($t=32*$tile;$t -lt 32*($tile+14);$t++){ if($t -lt 384*$k+32){ continue }; $o=$t-32*$tile; $o=($o -shr 5)*32768+($c -shr 5)*2048+4*($c%32)+64*(($t%32) -band 30)+2*($t%2)
        $want=$t -ge $now -and $t -lt $now+100 ? 32768+[Math]::Clamp([int][Math]::Round([double]$two.Field[$c][$t-$now]/$scales[$c]),-32767,32767) : 32768; if([BitConverter]::ToUInt16($slot,$o) -ne $want){ throw "Dropped speech shows at tick $t." } } } }
    & $take $feed $log $box; if($box.Samples-$was -ne 30000){ throw "$($box.Samples-$was) samples after an interruption." }; $feed.End(); & $take $feed $log $box
    "Gaps, waiting and interruption: all speech came out, nothing dropped came back. Spans=$($feed.Spans)" }
if('Far' -in $Part){
    # The seed's mix against big integers; then the same speech at the start and 300 years in: only the seed may differ.
    $mix={param($x) $m=[bigint]4294967295; $x=[bigint]$x; $x=$x -bxor ($x -shr 16); $x=($x*2146121005) -band $m; $x=$x -bxor ($x -shr 15); $x=($x*2221713035) -band $m; $x -bxor ($x -shr 16) }
    foreach($h in 0L,1L,2L,3L,65535L,4294967295L,4294967296L,81604378625L){ $want=$h ? (& $mix (([bigint]$h -band 4294967295) -bxor (& $mix ($h -shr 32)))) -bxor 1 : [bigint]1; $got=[bigint]([long]$type::SpanSeed(1,$h*16384+77) -band 4294967295L); if($got -ne $want){ throw "Seed $h : $got, not $want." } }
    $one=& $speech 700; $slots=@{}; foreach($from in 0L,2000000000L){ $feed=& $new; $feed.Origin=$from; & $say $feed $one 0 700; $feed.Flush(); $list=@(); while($feed.Ready()){ $feed.Take($slot); $list+=,[byte[]]$slot.Clone() }; $slots[$from]=$list }
    # Far along in its own count too: positions, rings and sample ranges past 2^32.
    $far=& $new; $at=3L*1000000000; $far.Next=$at; $far.Ticks=384*$at+32; $far.Touched=12*$at+1; [Array]::Fill[uint16]($far.Tiles,32768)
    $near=& $new; $near.Next=3; $near.Ticks=3*384+32; $near.Touched=37; [Array]::Fill[uint16]($near.Tiles,32768)
    foreach($f in $far,$near){ & $say $f $one 0 700; $f.Flush() }; $n=0; while($near.Ready()){ $k=$near.Next; $q=$far.Next; $l0=[string]::Join(',',[double[]]$near.Level($near.Levels()[0])); $l1=[string]::Join(',',[double[]]$far.Level($far.Levels()[0])); $near.Take($slot); $a=[byte[]]$slot.Clone(); $far.Take($slot); if($l0 -cne $l1 -or -not [Linq.Enumerable]::SequenceEqual([ArraySegment[byte]]::new($a,0,460416),[ArraySegment[byte]]::new($slot,0,460416)) -or "$($near.Speech($k))" -cne "$($far.Speech($q))"){ throw "Span $k differs far along." }; $n++ }
    for($i=0;$i -lt $slots[0L].Count;$i++){ $a=$slots[0L][$i]; $b=$slots[2000000000L][$i]; if(-not [Linq.Enumerable]::SequenceEqual([ArraySegment[byte]]::new($a,0,460416),[ArraySegment[byte]]::new($b,0,460416)) -or [BitConverter]::ToInt32($a,460416) -ne 1 -or [BitConverter]::ToInt32($b,460416) -eq 1){ throw 'The origin changed more than the seed.' } }
    "Far along: $n spans the same at span 3 and span 3,000,000,000 (about 450 years); seeds right" }
'Passed'
