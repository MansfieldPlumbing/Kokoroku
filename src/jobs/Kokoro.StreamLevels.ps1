# Levels per passage in one unbroken generator stream (the producer's side).
#
# Each passage has its own generator levels (the AdaIN K/M/S of every site, ConvertTo-KokoroGeneratorStageCoefficients).
# In a stream the DSP holds four banks of them for each section and picks a tile's bank from a small table the producer
# writes for every span: up to four entries (first step, bank), sorted by step, padded with step 0xFFFFFFFF. A tile takes
# the bank of the last entry at or below its own step, in the section's own step order. Entry 0 always has step 0, so a
# span with no boundary is one entry and the samples are those of one passage throughout.
#
# Passage p uses bank p mod 4. A span may hold at most three boundaries in any section (four passages, four banks); when
# a fourth would fall inside one, the pause before it is stretched until it falls in the next span, and the stretch is
# reported. Boundaries are meant to sit in a pause (at least 100 ms of it), where the convolutions that reach across a
# boundary mix two passages' levels unheard.

# The stream's timeline: each passage's first tick after the stretches. Ticks are the front end's (80 a second).
# Sections: one entry per section with the generator's rate (frames per tick: 10 for the 256-channel section, 60 for the
# 128-channel one), tiles per step, and per span the [First, End) of its steps, as the generator's layout gives them.
function Get-KokoroStreamLevelPlan {
    param(
        [Parameter(Mandatory)][int[]]$PassageTicks,
        [Parameter(Mandatory)][object[]]$Sections,
        [ValidateRange(1,4)][int]$Banks=4
    )
    $stepOf={param($section,[long]$tick) [long][math]::Floor([math]::Floor($tick*$section.FramesPerTick/32)/$section.TilesPerStep) }
    $starts=[long[]]::new($PassageTicks.Count); $at=0L; $stretches=[Collections.Generic.List[object]]::new()
    for($p=0;$p -lt $PassageTicks.Count;$p++){
        if($PassageTicks[$p] -lt 1){throw "Passage $p has no ticks."}
        if($p){
            # Would this boundary be the Banks-th in a span of some section? Then move it to that span's end.
            do {
                $moved=$false
                foreach($section in $Sections){
                    $step=& $stepOf $section $at
                    $span=@($section.Spans | Where-Object { $step -ge $_.First -and $step -lt $_.End })
                    if(-not $span.Count){ continue }
                    $inside=@(for($q=1;$q -lt $p;$q++){ $s=& $stepOf $section $starts[$q]; if($s -ge $span[0].First -and $s -lt $span[0].End){ $q } }).Count
                    if($inside -ge $Banks-1){
                        $to=[long][math]::Ceiling($span[0].End*$section.TilesPerStep*32/$section.FramesPerTick)
                        while((& $stepOf $section $to) -lt $span[0].End){ $to++ }
                        $stretches.Add([pscustomobject]@{Passage=$p;Ticks=($to-$at);Section=$section.Name}); $at=$to; $moved=$true
                    }
                }
            } while($moved)
        }
        $starts[$p]=$at; $at+=$PassageTicks[$p]
    }
    # Every section's table per span.
    $tables=foreach($section in $Sections){
        $span=0
        foreach($one in $section.Spans){
            $entries=[Collections.Generic.List[long[]]]::new()
            $first=@(for($p=0;$p -lt $starts.Count;$p++){ if((& $stepOf $section $starts[$p]) -le $one.First){ $p } })[-1]
            $entries.Add([long[]]@(0L,($first % $Banks)))
            for($p=$first+1;$p -lt $starts.Count;$p++){
                $s=& $stepOf $section $starts[$p]
                if($s -ge $one.End){ break }
                $rel=$s-$one.First
                if($entries[-1][0] -eq $rel){ $entries[-1][1]=$p % $Banks } else { $entries.Add([long[]]@($rel,($p % $Banks))) }
            }
            if($entries.Count -gt $Banks){throw "Span $span of $($section.Name) holds $($entries.Count) passages."}
            [pscustomobject]@{Section=$section.Name;Span=$span;First=$one.First;Entries=$entries.ToArray()}
            $span++
        }
    }
    [pscustomobject]@{Starts=$starts;Ticks=$at;Stretches=$stretches.ToArray();Tables=@($tables)}
}

# One span's table bytes: for each section in order, Banks entries of (step uint32, bank uint32), padded.
function ConvertTo-KokoroStreamLevelTable {
    param([Parameter(Mandatory)][object]$Plan,[Parameter(Mandatory)][int]$Span,[Parameter(Mandatory)][string[]]$SectionOrder,[int]$Banks=4)
    $out=[byte[]]::new(8*$Banks*$SectionOrder.Count); $at=0
    foreach($name in $SectionOrder){
        $t=@($Plan.Tables | Where-Object { $_.Section -ceq $name -and $_.Span -eq $Span })
        if($t.Count -ne 1){throw "No table for $name span $Span."}
        for($e=0;$e -lt $Banks;$e++){
            $step=if($e -lt $t[0].Entries.Count){[uint32]$t[0].Entries[$e][0]}else{[uint32]::MaxValue}
            $bank=if($e -lt $t[0].Entries.Count){[uint32]$t[0].Entries[$e][1]}else{0}
            [BitConverter]::GetBytes($step).CopyTo($out,$at); [BitConverter]::GetBytes($bank).CopyTo($out,$at+4); $at+=8
        }
    }
    ,$out
}
