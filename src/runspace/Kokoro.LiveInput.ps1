# The live generator's input. The front end hands over finished ticks (80 a second) in pieces of any size, and this cuts them
# into the generator's 4.8 s spans: the field with its overlap, the pitch, the noise seeds and which voice levels go where.
# When the pieces come leaves no trace in the sound. There is no length limit: every position is 64-bit.
#
# Start, Add as speech comes, Flush when nothing more is at hand (what was said comes out whole and nothing is reset),
# Add again after any wait, Drop when interrupted, End to stop. Plain bookkeeping: no pointers, no waiting, no threads.
#
# A piece is speech whose field was made together, and voice levels belong to it: the level model was fitted on whole pieces,
# and a short one leveled by its neighbours came out 14 dB too quiet. A piece of up to 540 ticks (6.75 s) has one level set, from
# its own pitch. A longer one is followed along: a set about every 1.6 s, from the 540 ticks around it. A span takes up to four.
class KokoroLiveInput {
    [long] $Ticks                       # ticks laid down, silent filling included
    [long] $Spoken                      # ticks of speech among them
    [long] $Next                        # the next span to hand over
    [long] $Spans                       # the end mark once the run ends, else 0
    [long] $Origin                      # spans this run is taken to have had before its first: only for testing long runs
    [int] $Rest                         # ticks still to come of a piece laid down in parts
    [bool] $Flushed                     # everything laid down can go
    [int] $LoopFirst                    # the first span of the generator's loop
    [int] $Closing                      # spans it runs after the loop
    [int] $FieldBytes                   # where the pitch starts in a slot
    [int] $SeedsAt                      # where the noise seed and scale are in a slot
    [int] $SlotBytes
    [int] $Seed
    [int] $NoiseScale
    [uint16[]] $Tiles                    # 64 field tiles, 25.6 s
    [long] $Touched                     # tiles made neutral so far
    [int[]] $Pitch                      # by tick, 4,096 of them
    [long[]] $SpokenAt                  # speech ticks before each tick
    [float[]] $Hertz                    # by speech tick
    [long[]] $RunFrom                   # the last 64 stretches of speech, in ticks
    [long[]] $RunTo
    [long] $Runs
    [long] $Sets                        # level sets so far; the last 256: first tick, pitch from which speech tick, how many
    [long[]] $SetFrom
    [long[]] $SetPitch
    [int[]] $SetTicks
    [bool[]] $SetInside                 # not the first of its piece

    KokoroLiveInput([int] $loopFirst, [int] $closing, [int] $fieldBytes, [int] $seedsAt, [int] $slotBytes, [int] $seed, [int] $noiseScale) {
        if ($loopFirst -lt 0 -or $closing -lt 1 -or $fieldBytes -ne 14 * 32768 -or $seedsAt -lt $fieldBytes + 1616 -or $slotBytes -lt $seedsAt + 8) { throw [ArgumentException]::new('Unexpected generator layout.') }
        $this.LoopFirst = $loopFirst; $this.Closing = $closing; $this.FieldBytes = $fieldBytes; $this.SeedsAt = $seedsAt; $this.SlotBytes = $slotBytes
        $this.Seed = $seed; $this.NoiseScale = $noiseScale; $this.Flushed = $true
        $this.Tiles = [uint16[]]::new(64 * 16384)
        $this.Pitch = [int[]]::new(4096); $this.SpokenAt = [long[]]::new(4096); $this.Hertz = [float[]]::new(4096)
        $this.RunFrom = [long[]]::new(64); $this.RunTo = [long[]]::new(64)
        $this.SetFrom = [long[]]::new(256); $this.SetPitch = [long[]]::new(256); $this.SetTicks = [int[]]::new(256); $this.SetInside = [bool[]]::new(256)
    }

    hidden [void] Blank([long] $end) {
        while ($this.Touched -lt $end) {
            [uint16[]] $target = $this.Tiles; [int] $at = [int]($this.Touched % 64) * 16384
            for ([int] $i = 0; $i -lt 16384; $i++) { $target[$at + $i] = [uint16]32768 }
            $this.Touched++
        }
    }
    hidden [void] Silence([long] $end) {
        while ($this.Ticks -lt $end) {
            [int] $p = [int]($this.Ticks % 4096)
            $this.Pitch[$p] = 0; $this.SpokenAt[$p] = $this.Spoken
            $this.Ticks++
        }
        $this.Blank(($end + 31) -shr 5)
    }

    # Whether a piece of n ticks fits now. When it does not, hand over the next span first.
    [bool] Fits([int] $n) {
        if ($this.Flushed -and $this.Ready()) { return $false }
        return $this.Ticks + $n - [Math]::Max([long]0, 12 * $this.Next - 1) * 32 -le 2048
    }

    # A field of 512 channels by n ticks in the generator's numbers, with the same rounding as PackHeart: for each 32 channels,
    # for each tick, those channels side by side. The front end workers do this part.
    static [uint16[]] Round([float[]] $field, [double[]] $scales) {
        [int] $n = $field.Length -shr 9
        if ($n -lt 1 -or $field.Length -ne 512 * $n -or $scales.Length -ne 512) { throw [ArgumentException]::new('Invalid piece of field.') }
        [uint16[]] $cells = [uint16[]]::new($field.Length); [int[]] $four = [int[]]::new(4)
        [System.Runtime.Intrinsics.Vector128[double]] $top = [System.Runtime.Intrinsics.Vector128]::Create([double]32767)
        [System.Runtime.Intrinsics.Vector128[double]] $bottom = [System.Runtime.Intrinsics.Vector128]::Create([double]-32767)
        for ([int] $c = 0; $c -lt 512; $c++) {
            [double] $scale = $scales[$c]
            if ($scale -le 0.0) { throw [ArgumentException]::new('Invalid channel scale.') }
            [int] $from = $c * $n; [int] $to = ($c -shr 5) * 32 * $n + ($c -band 31); [int] $i = 0
            [System.Runtime.Intrinsics.Vector128[double]] $unit = [System.Runtime.Intrinsics.Vector128]::Create($scale)
            for (; $i + 4 -le $n; $i += 4) {
                [System.Runtime.Intrinsics.Vector128[float]] $x = [System.Runtime.Intrinsics.Vector128]::Create($field, $from + $i)
                [System.Runtime.Intrinsics.Vector128[double]] $low = [System.Runtime.Intrinsics.Vector128]::Divide([System.Runtime.Intrinsics.Vector128]::WidenLower($x), $unit)
                [System.Runtime.Intrinsics.Vector128[double]] $high = [System.Runtime.Intrinsics.Vector128]::Divide([System.Runtime.Intrinsics.Vector128]::WidenUpper($x), $unit)
                $low = [System.Runtime.Intrinsics.Vector128]::Max($bottom, [System.Runtime.Intrinsics.Vector128]::Min($top, [System.Runtime.Intrinsics.Vector128]::Round($low)))
                $high = [System.Runtime.Intrinsics.Vector128]::Max($bottom, [System.Runtime.Intrinsics.Vector128]::Min($top, [System.Runtime.Intrinsics.Vector128]::Round($high)))
                [System.Runtime.Intrinsics.Vector128]::CopyTo([System.Runtime.Intrinsics.Vector128]::ConvertToInt32([System.Runtime.Intrinsics.Vector128]::Narrow($low, $high)), $four, 0)
                $cells[$to] = [uint16](32768 + $four[0]); $cells[$to + 32] = [uint16](32768 + $four[1]); $cells[$to + 64] = [uint16](32768 + $four[2]); $cells[$to + 96] = [uint16](32768 + $four[3]); $to += 128
            }
            for (; $i -lt $n; $i++) {
                [double] $q = [Math]::Max([double]-32767, [Math]::Min([double]32767, [Math]::Round([double]$field[$from + $i] / $scale)))
                $cells[$to] = [uint16](32768 + [int]$q); $to += 32
            }
        }
        return $cells
    }

    [void] Add([float[]] $field, [float[]] $speech, [double[]] $scales) { $this.Lay([KokoroLiveInput]::Round($field, $scales), $speech) }

    # The next speech: a field as Round leaves it, and its pitch in Hz.
    [void] Lay([uint16[]] $cells, [float[]] $speech) {
        if ($cells.Length -ne 512 * $speech.Length) { throw [ArgumentException]::new('Invalid piece of field.') }
        $this.Plan($speech)
        $this.LayPart($cells, $speech, 0)
    }

    # How many ticks of a new piece make the next span ready, for a front end that can finish its beginning first.
    [int] Lead() { return [int][Math]::Max([long]0, 384 * $this.Next + 416 - $this.Ticks) }

    # The next speech in parts. Plan first, with the pitch of the whole piece: its level sets are there from then on, before any of
    # its field. Then the field from tick $offset on, part after part, always with that pitch. It sounds as the piece does whole.
    [void] Plan([float[]] $speech) {
        if ($this.Spans -ne 0) { throw [InvalidOperationException]::new('The run has ended.') }
        if ($speech.Length -lt 1) { throw [ArgumentException]::new('A piece without speech.') }
        if ($this.Rest -ne 0) { throw [InvalidOperationException]::new('The rest of a piece is still to come.') }
        $this.Rest = $speech.Length
        $this.Level($this.Ticks, $speech)
    }
    [void] LayPart([uint16[]] $cells, [float[]] $speech, [int] $offset) {
        [int] $n = $cells.Length -shr 9; [int] $length = $speech.Length
        if ($this.Spans -ne 0) { throw [InvalidOperationException]::new('The run has ended.') }
        if ($n -lt 1 -or $cells.Length -ne 512 * $n -or $offset -lt 0 -or $offset + $n -gt $length) { throw [ArgumentException]::new('Invalid piece of field.') }
        if ($this.Rest -ne $length - $offset) { throw [InvalidOperationException]::new('The parts of a piece follow each other.') }
        if (-not $this.Fits($n)) { throw [InvalidOperationException]::new('No room: hand over a span first.') }
        [long] $from = $this.Ticks
        $this.Blank(($from + $n + 31) -shr 5)
        [int] $start = [int]($from % 2048)
        [uint16[]] $target = $this.Tiles; [int] $cell = 0
        for ([int] $block = 0; $block -lt 16; $block++) {
            for ([int] $i = 0; $i -lt $n; $i++) {
                [int] $t = ($start + $i) -band 2047
                [int] $at = ($t -shr 5) * 16384 + $block * 1024 + 32 * ($t -band 30) + ($t -band 1)
                [int] $stop = $cell + 32
                while ($cell -lt $stop) { $target[$at] = $cells[$cell]; $at += 2; $cell++ }
            }
        }
        for ([int] $i = 0; $i -lt $n; $i++) {
            [int] $p = [int](($from + $i) % 4096)
            $this.Pitch[$p] = [int][Math]::Round([double]$speech[$offset + $i] * 65536.0); $this.SpokenAt[$p] = $this.Spoken + $i
        }
        $this.Rest = $length - $offset - $n
        $this.Ticks = $from + $n; $this.Spoken += $n
        if ($this.Flushed) { $this.RunFrom[[int]($this.Runs % 64)] = $from; $this.Runs++; $this.Flushed = $false }
        $this.RunTo[[int](($this.Runs - 1) % 64)] = $this.Ticks
    }

    # A new piece's level sets, from its whole pitch. Steps whose window is the same share one.
    hidden [void] Level([long] $from, [float[]] $speech) {
        [int] $n = $speech.Length
        for ([int] $i = 0; $i -lt $n; $i++) { $this.Hertz[[int](($this.Spoken + $i) % 4096)] = $speech[$i] }
        [int] $steps = 1; [long] $window = -1
        if ($n -gt 540) { $steps = $n -shr 7 }
        for ([int] $e = 0; $e -lt $steps; $e++) {
            [long] $a = [Math]::DivRem([long]$n * (2 * $e + 1), [long](2 * $steps)).Item1 - 270
            $a = [Math]::Max([long]0, [Math]::Min([long]($n - 540), $a))
            if ($a -eq $window) { continue }
            [int] $s = [int]($this.Sets % 256); $window = $a
            $this.SetFrom[$s] = $from + [Math]::DivRem([long]$n * $e, [long]$steps).Item1; $this.SetPitch[$s] = $this.Spoken + $a
            $this.SetTicks[$s] = [Math]::Min($n, 540); $this.SetInside[$s] = $e -gt 0; $this.Sets++
        }
    }

    # Nothing more is at hand: fills up with silence, so that all speech so far comes out. The speech to come starts in the
    # next span, after at least 31 silent ticks, and the player leaves the filling out.
    [void] Flush() {
        if ($this.Flushed) { return }
        if ($this.Rest -ne 0) { throw [InvalidOperationException]::new('The rest of a piece is still to come.') }
        # The last span with speech in it: its samples end 29 PCM tiles, 15.5 ticks, before the next span's first tick.
        [long] $last = ($this.Ticks + 15) -shr 7
        $last = [Math]::DivRem($last, [long]3).Item1
        $this.Silence(384 * $last + 416)
        $this.Flushed = $true
    }

    # One silent span, for a generator that has waited long: its wait limit then starts again.
    [void] Idle() {
        if (-not $this.Flushed -or $this.Ready() -or $this.Spans -ne 0) { throw [InvalidOperationException]::new('Only a generator with nothing to say idles.') }
        $this.Silence([Math]::Max([long]416, $this.Ticks + 384))
    }

    # Interrupted: forgets the speech not handed over yet. What was handed over is the player's to leave out.
    [void] Drop() {
        if ($this.Spans -ne 0) { return }
        [long] $keep = 0
        if ($this.Next -gt 0) { $keep = 384 * $this.Next + 32 }
        if ($this.Ticks -gt $keep) {
            $this.Spoken = $this.SpokenAt[[int]($keep % 4096)]
            $this.Ticks = $keep; $this.Touched = $keep -shr 5
        }
        # With it the levels of speech that will not come.
        while ($this.Sets -gt 0 -and $this.SetFrom[[int](($this.Sets - 1) % 256)] -ge $this.Ticks) { $this.Sets-- }
        $this.Rest = 0
        # The coming spans' sound starts 15.5 ticks before their first tick: none of the old speech is in it.
        [long] $heard = [Math]::Max([long]0, 384 * $this.Next - 16)
        for ([long] $r = [Math]::Max([long]0, $this.Runs - 64); $r -lt $this.Runs; $r++) {
            [int] $i = [int]($r % 64)
            $this.RunTo[$i] = [Math]::Min($this.RunTo[$i], $heard); $this.RunFrom[$i] = [Math]::Min($this.RunFrom[$i], $heard)
        }
        if ($this.Next -gt 0) { $this.Silence($keep + 32) }
        $this.Flushed = $true
    }

    # The end: all speech comes out, then one silent span in the loop and the closing ones. Hand over what Ready() still has
    # first. The generator must see Spans (the end mark) before the next span: it reads the mark after each span of its loop.
    [void] End() {
        if ($this.Spans -ne 0) { return }
        if (-not $this.Flushed -or $this.Ready()) { throw [InvalidOperationException]::new('Flush and hand over the last speech first.') }
        $this.Spans = [Math]::Max($this.Next, [long]$this.LoopFirst) + 1 + $this.Closing
    }

    # Whether the next span can go: its field is there, and with it its levels.
    [bool] Ready() {
        if ($this.Spans -ne 0) { return $this.Next -lt $this.Spans }
        return $this.Ticks -ge 384 * $this.Next + 416
    }

    # The pitch that makes level set s.
    [float[]] LevelPitch([long] $s) {
        [int] $i = [int]($s % 256); [long] $a = $this.SetPitch[$i]; [int] $n = $this.SetTicks[$i]
        [float[]] $out = [float[]]::new($n)
        for ([int] $j = 0; $j -lt $n; $j++) { $out[$j] = $this.Hertz[[int](($a + $j) % 4096)] }
        return $out
    }

    # The next span's level sets, up to four pairs: the set, and its first tile (3.2 ticks) counted from the span's first. The
    # first pair is in force from before the span. A stage of the generator lags by up to 8 tiles, so sets that end there count.
    # Empty before any speech.
    [long[]] Levels() {
        [long] $first = 384 * $this.Next; [long[]] $which = [long[]]::new(256); [long[]] $tile = [long[]]::new(256); [int] $count = 0
        for ([long] $s = [Math]::Max([long]0, $this.Sets - 256); $s -lt $this.Sets; $s++) {
            [long] $from = $this.SetFrom[[int]($s % 256)] - $first
            if ($from -ge 384) { break }
            [long] $at = -8
            if ($from -gt -25) { $at = [Math]::DivRem(5 * ($from + 32), [long]16).Item1 - 10 }
            # The one in force at the start, or two within a tile: the later one.
            if ($count -gt 0 -and $tile[$count - 1] -eq $at) { $count-- }
            $which[$count] = $s; $tile[$count] = $at; $count++
        }
        while ($count -gt 4) {
            # Too many. Out goes one that ends before the span, else a change inside a piece, else the shortest; the one before it goes on.
            [int] $gone = 0; [long] $short = 1000
            if ($tile[1] -gt 0) {
                for ([int] $e = 1; $e -lt $count; $e++) {
                    [long] $size = 120 - $tile[$e]
                    if ($e + 1 -lt $count) { $size = $tile[$e + 1] - $tile[$e] }
                    if ($this.SetInside[[int]($which[$e] % 256)]) { $size -= 500 }
                    if ($size -lt $short) { $short = $size; $gone = $e }
                }
            }
            for ([int] $e = $gone; $e + 1 -lt $count; $e++) { $which[$e] = $which[$e + 1]; $tile[$e] = $tile[$e + 1] }
            $count--
        }
        [long[]] $out = [long[]]::new(2 * $count)
        for ([int] $e = 0; $e -lt $count; $e++) { $out[2 * $e] = $which[$e]; $out[2 * $e + 1] = $tile[$e] }
        return $out
    }

    # 32 bits of noise position reach 49.7 hours, and the noise repeats after 24.8. The rest of the 64-bit position goes into
    # the seed: a new one every 16,384 spans (21.8 hours), the first of them the run's own.
    static [int] SpanSeed([int] $base, [long] $span) {
        [long] $h = $span -shr 14
        if ($h -eq 0) { return $base }
        [long] $x = [KokoroLiveInput]::Mix(($h -band 4294967295) -bxor [KokoroLiveInput]::Mix(($h -shr 32) -band 4294967295))
        $x = $x -bxor ([long]$base -band 4294967295)
        if ($x -gt 2147483647) { $x -= 4294967296 }
        return [int]$x
    }
    static [long] Mix([long] $x) {
        $x = $x -bxor ($x -shr 16); $x = ($x * 2146121005) -band 4294967295
        $x = $x -bxor ($x -shr 15); $x = [KokoroLiveInput]::Times($x, 2221713035)
        return $x -bxor ($x -shr 16)
    }
    # The low 32 bits of a product of two unsigned 32-bit numbers, which could pass 63 bits whole.
    static [long] Times([long] $x, [long] $y) { return ((($x * ($y -shr 16)) -band 65535) * 65536 + $x * ($y -band 65535)) -band 4294967295 }

    # The next span's slot: 14 field tiles from its first, its pitch frames, its noise seed and scale.
    [void] Take([byte[]] $slot) {
        if (-not $this.Ready()) { throw [InvalidOperationException]::new('The next span is not ready.') }
        if ($slot.Length -ne $this.SlotBytes) { throw [ArgumentException]::new('Wrong slot size.') }
        [long] $k = $this.Next
        [long] $tile = [Math]::Max([long]0, 12 * $k - 1)
        $this.Blank($tile + 14)
        for ([int] $i = 0; $i -lt 14; $i++) { [Buffer]::BlockCopy($this.Tiles, [int](($tile + $i) % 64) * 32768, $slot, $i * 32768, 32768) }
        # The first span reads 13 tiles. What the 14th held depended on how much had been laid down by then.
        if ($k -eq 0) { for ([int] $i = 13 * 32768; $i -lt 14 * 32768; $i += 2) { $slot[$i] = 0; $slot[$i + 1] = 128 } }
        [int[]] $words = [int[]]::new(404)
        # The pitch frames the generator reads: to 404 past the span's first tick.
        [long] $frame = 0; [int] $frames = 404
        if ($k -gt 0) { $frame = 384 * $k + 16; $frames = 388 }
        for ([int] $i = 0; $i -lt $frames; $i++) { if ($frame + $i -lt $this.Ticks) { $words[$i] = $this.Pitch[[int](($frame + $i) % 4096)] } }
        [Buffer]::BlockCopy($words, 0, $slot, $this.FieldBytes, 1616)
        [int[]] $noise = [int[]]::new(2)
        $noise[0] = [KokoroLiveInput]::SpanSeed($this.Seed, $this.Origin + $k); $noise[1] = $this.NoiseScale
        [Buffer]::BlockCopy($noise, 0, $slot, $this.SeedsAt, 8)
        $this.Next = $k + 1
    }

    # A span's two switch tables from its Levels(), pair e in bank e: the 256 channels', then the 128 channels' (six times finer).
    static [int[]] Switches([long[]] $levels) {
        [int[]] $out = [int[]]::new(16)
        for ([int] $e = 0; $e -lt 4; $e++) {
            [int] $first = 2147483647; [int] $fine = 2147483647
            if ($e -eq 0) { $first = 0; $fine = 0 } elseif (2 * $e -lt $levels.Length) { $first = [int]$levels[2 * $e + 1]; $fine = 6 * $first }
            $out[2 * $e] = $first; $out[2 * $e + 8] = $fine
            if (2 * $e -lt $levels.Length) { $out[2 * $e + 1] = $e; $out[2 * $e + 9] = $e }
        }
        return $out
    }

    # Which of a handed-over span's samples are speech: pairs of offset and count. Its sound starts 29 PCM tiles early.
    [int[]] Speech([long] $span) {
        [long] $a = [Math]::Max([long]0, 115200 * $span - 4640); [long] $b = 115200 * $span + 110560
        [int[]] $found = [int[]]::new(128); [int] $count = 0
        for ([long] $r = [Math]::Max([long]0, $this.Runs - 64); $r -lt $this.Runs; $r++) {
            [int] $i = [int]($r % 64)
            [long] $from = [Math]::Max($a, 300 * $this.RunFrom[$i]); [long] $to = [Math]::Min($b, 300 * $this.RunTo[$i])
            if ($to -gt $from) { $found[$count] = [int]($from - $a); $found[$count + 1] = [int]($to - $from); $count += 2 }
        }
        [int[]] $out = [int[]]::new($count)
        [Array]::Copy($found, $out, $count)
        return $out
    }

    # Multiplies $count samples from $from by $gain / 32768, rounded to nearest: a voice's own volume.
    static [void] Trim([byte[]] $pcm, [int] $from, [int] $count, [int] $gain) {
        for ([int] $i = 2 * $from; $i -lt 2 * ($from + $count); $i += 2) {
            [int] $v = [int]$pcm[$i] -bor ([int]$pcm[$i + 1] -shl 8)
            if ($v -ge 32768) { $v = $v - 65536 }
            [long] $w = ([long]$v * $gain + 16384) -shr 15
            if ($w -gt 32767) { $w = 32767 }
            if ($w -lt -32768) { $w = -32768 }
            $v = [int]($w -band 65535)
            $pcm[$i] = [byte]($v -band 255); $pcm[$i + 1] = [byte]($v -shr 8)
        }
    }
}
