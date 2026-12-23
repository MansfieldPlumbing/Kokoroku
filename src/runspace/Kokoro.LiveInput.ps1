# The live generator's input. The front end hands over finished ticks (80 a second) in pieces of any size, and this cuts them
# into the generator's 4.8 s spans: the field with its overlap, the pitch, the noise seeds and which voice levels go where.
# Where the pieces were cut leaves no trace. There is no length limit: every position is 64-bit.
#
# Start, Add as speech comes, Flush when nothing more is at hand (what was said comes out whole and nothing is reset),
# Add again after any wait, Drop when interrupted, End to stop. Plain bookkeeping: no pointers, no waiting, no threads.
#
# Levels follow the speech, not the passages: one set for every 1.6 s (step j is centred on tick 128 j), from the pitch of
# the 6.75 s of speech around it. A span uses steps 3k to 3k + 3, in banks j mod 4, with switches 20, 60 and 100 tiles in.
class KokoroLiveInput {
    [long] $Ticks                       # ticks laid down, silent filling included
    [long] $Spoken                      # ticks of speech among them
    [long] $Next                        # the next span to hand over
    [long] $Spans                       # the end mark once the run ends, else 0
    [long] $Origin                      # spans this run is taken to have had before its first: only for testing long runs
    [long] $Turn                        # counts the flushes: levels are worked out anew after one
    [bool] $Flushed                     # everything laid down can go
    [int] $LoopFirst                    # the first span of the generator's loop
    [int] $Closing                      # spans it runs after the loop
    [int] $FieldBytes                   # where the pitch starts in a slot
    [int] $SeedsAt                      # where the noise seed and scale are in a slot
    [int] $SlotBytes
    [int] $Seed
    [int] $NoiseScale
    [byte[]] $Tiles                     # 64 field tiles, 25.6 s
    [long] $Touched                     # tiles made neutral so far
    [int[]] $Pitch                      # by tick, 4,096 of them
    [long[]] $SpokenAt                  # speech ticks before each tick
    [float[]] $Hertz                    # by speech tick
    [long[]] $RunFrom                   # the last 64 stretches of speech, in ticks
    [long[]] $RunTo
    [long] $Runs

    KokoroLiveInput([int] $loopFirst, [int] $closing, [int] $fieldBytes, [int] $seedsAt, [int] $slotBytes, [int] $seed, [int] $noiseScale) {
        if ($loopFirst -lt 0 -or $closing -lt 1 -or $fieldBytes -ne 14 * 32768 -or $seedsAt -lt $fieldBytes + 1616 -or $slotBytes -lt $seedsAt + 8) { throw [ArgumentException]::new('Unexpected generator layout.') }
        $this.LoopFirst = $loopFirst; $this.Closing = $closing; $this.FieldBytes = $fieldBytes; $this.SeedsAt = $seedsAt; $this.SlotBytes = $slotBytes
        $this.Seed = $seed; $this.NoiseScale = $noiseScale; $this.Flushed = $true
        $this.Tiles = [byte[]]::new(64 * 32768)
        $this.Pitch = [int[]]::new(4096); $this.SpokenAt = [long[]]::new(4096); $this.Hertz = [float[]]::new(4096)
        $this.RunFrom = [long[]]::new(64); $this.RunTo = [long[]]::new(64)
    }

    hidden [void] Blank([long] $end) {
        while ($this.Touched -lt $end) {
            [int] $at = [int]($this.Touched % 64) * 32768
            for ([int] $i = 0; $i -lt 32768; $i += 2) { $this.Tiles[$at + $i] = [byte]0; $this.Tiles[$at + $i + 1] = [byte]128 }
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

    # The next speech: field of 512 channels by n ticks, pitch in Hz. Same rounding as PackHeart.
    [void] Add([float[]] $field, [float[]] $speech, [double[]] $scales) {
        [int] $n = $speech.Length
        if ($this.Spans -ne 0) { throw [InvalidOperationException]::new('The run has ended.') }
        if ($n -lt 1 -or $field.Length -ne 512 * $n -or $scales.Length -ne 512) { throw [ArgumentException]::new('Invalid piece of field.') }
        if (-not $this.Fits($n)) { throw [InvalidOperationException]::new('No room: hand over a span first.') }
        [long] $from = $this.Ticks
        $this.Blank(($from + $n + 31) -shr 5)
        [int] $start = [int]($from % 2048)
        [byte[]] $target = $this.Tiles
        for ([int] $c = 0; $c -lt 512; $c++) {
            [double] $scale = $scales[$c]
            if ($scale -le 0.0) { throw [ArgumentException]::new('Invalid channel scale.') }
            [int] $column = ($c -shr 5) * 2048 + 4 * ($c -band 31)
            for ([int] $i = 0; $i -lt $n; $i++) {
                [int] $t = ($start + $i) -band 2047
                [int] $at = ($t -shr 5) * 32768 + $column + 64 * ($t -band 30) + 2 * ($t -band 1)
                [int] $q = 32768 + [Math]::Clamp([int][Math]::Round([double]$field[$c * $n + $i] / $scale), -32767, 32767)
                $target[$at] = [byte]($q -band 255)
                $target[$at + 1] = [byte]($q -shr 8)
            }
        }
        for ([int] $i = 0; $i -lt $n; $i++) {
            [int] $p = [int](($from + $i) % 4096)
            $this.Pitch[$p] = [int][Math]::Round([double]$speech[$i] * 65536.0); $this.SpokenAt[$p] = $this.Spoken + $i
            $this.Hertz[[int](($this.Spoken + $i) % 4096)] = $speech[$i]
        }
        $this.Ticks = $from + $n; $this.Spoken += $n
        if ($this.Flushed) { $this.RunFrom[[int]($this.Runs % 64)] = $from; $this.Runs++; $this.Flushed = $false }
        $this.RunTo[[int](($this.Runs - 1) % 64)] = $this.Ticks
    }

    # Nothing more is at hand: fills up with silence, so that all speech so far comes out. The speech to come starts in the
    # next span, after at least 31 silent ticks, and the player leaves the filling out.
    [void] Flush() {
        if ($this.Flushed) { return }
        # The last span with speech in it: its samples end 29 PCM tiles, 15.5 ticks, before the next span's first tick.
        [long] $last = ($this.Ticks + 15) -shr 7
        $last = [Math]::DivRem($last, [long]3).Item1
        $this.Silence(384 * $last + 416)
        $this.Flushed = $true; $this.Turn++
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
        # The coming spans' sound starts 15.5 ticks before their first tick: none of the old speech is in it.
        [long] $heard = [Math]::Max([long]0, 384 * $this.Next - 16)
        for ([long] $r = [Math]::Max([long]0, $this.Runs - 64); $r -lt $this.Runs; $r++) {
            [int] $i = [int]($r % 64)
            $this.RunTo[$i] = [Math]::Min($this.RunTo[$i], $heard); $this.RunFrom[$i] = [Math]::Min($this.RunFrom[$i], $heard)
        }
        if ($this.Next -gt 0) { $this.Silence($keep + 32) }
        $this.Flushed = $true; $this.Turn++
    }

    # The end: all speech comes out, then one silent span in the loop and the closing ones. Hand over what Ready() still has
    # first. The generator must see Spans (the end mark) before the next span: it reads the mark after each span of its loop.
    [void] End() {
        if ($this.Spans -ne 0) { return }
        if (-not $this.Flushed -or $this.Ready()) { throw [InvalidOperationException]::new('Flush and hand over the last speech first.') }
        $this.Spans = [Math]::Max($this.Next, [long]$this.LoopFirst) + 1 + $this.Closing
    }

    # Whether the next span can go: its field is there and its levels are settled.
    [bool] Ready() {
        if ($this.Spans -ne 0) { return $this.Next -lt $this.Spans }
        if ($this.Ticks -lt 384 * $this.Next + 416) { return $false }
        if ($this.Flushed) { return $true }
        return $this.SpokenAt[[int]((384 * $this.Next + 384) % 4096)] + 270 -le $this.Spoken
    }

    # The pitch that sets the next span's level step e, 0 to 3. Empty before any speech.
    [float[]] LevelPitch([int] $e) {
        [long] $centre = 384 * $this.Next + 128 * $e
        [long] $at = $this.Spoken
        if ($centre -lt $this.Ticks) { $at = $this.SpokenAt[[int]($centre % 4096)] }
        [long] $a = [Math]::Max([long]0, $at - 270); [long] $b = [Math]::Min($this.Spoken, $a + 540); $a = [Math]::Max([long]0, $b - 540)
        [int] $n = [int]($b - $a)
        [float[]] $out = [float[]]::new($n)
        for ([int] $i = 0; $i -lt $n; $i++) { $out[$i] = $this.Hertz[[int](($a + $i) % 4096)] }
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

    # A span's two switch tables: the 256 channels' (tiles of 3.2 ticks), then the 128 channels' (six times finer).
    static [int[]] Switches([long] $span) {
        [int[]] $out = [int[]]::new(16)
        for ([int] $e = 0; $e -lt 4; $e++) {
            [int] $bank = [int]((3 * $span + $e) % 4)
            [int] $first = 0
            if ($e -gt 0) { $first = 40 * $e - 20 }
            $out[2 * $e] = $first; $out[2 * $e + 1] = $bank; $out[2 * $e + 8] = 6 * $first; $out[2 * $e + 9] = $bank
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
