# FP32 Heart field, FSP1. Context is token-major with 512 text and 512 duration channels.
class StudentAcousticField {
    # SM8550 lighthouse ABI, 942 frames. Write disjoint frame ranges into
    # one reusable buffer. Halfword tiles and Q16 pitch are little endian.
    static [void] PackHeart([float[]] $field, [float[]] $pitch, [double[]] $scales, [byte[]] $target, [int] $start) {
        [int] $n = $pitch.Length
        if ($n -lt 1 -or $n -gt 942 -or $start -lt 0 -or $start -gt 942 - $n -or
            $field.Length -ne 512 * $n -or $scales.Length -ne 512 -or $target.Length -ne 1552128) {
            throw [ArgumentException]::new('Invalid Heart generator frame range.')
        }
        for ($c = 0; $c -lt 512; $c++) {
            [double] $scale = $scales[$c]
            if ($scale -le 0.0) { throw [ArgumentException]::new('Invalid channel scale.') }
            [int] $column = ($c -shr 5) * 2048 + 4 * ($c -band 31)
            for ($i = 0; $i -lt $n; $i++) {
                [int] $t = $start + $i
                [int] $at = ($t -shr 5) * 32768 + $column + 64 * ($t -band 30) + 2 * ($t -band 1)
                [int] $q = 32768 + [Math]::Clamp([int][Math]::Round([double]$field[$c * $n + $i] / $scale), -32767, 32767)
                $target[$at] = [byte]($q -band 255)
                $target[$at + 1] = [byte]($q -shr 8)
            }
        }
        for ($i = 0; $i -lt $n; $i++) {
            [int] $hz = [int][Math]::Round([double]$pitch[$i] * 65536.0)
            [int] $offset = 983040 + 4 * ($start + $i)
            for ($k = 0; $k -lt 4; $k++) {
                $target[$offset + $k] = [byte](($hz -shr (8 * $k)) -band 255)
            }
        }
    }

    # Optional Heart residual curves, 128 FP32 knots per channel. Modify only
    # the native-clock motion output, before field prediction. N stays signed.
    static [void] Calibrate([float[]] $curves, [float[]] $knots) {
        if ($knots.Length -ne 256 -or $curves.Length % 2 -ne 0) {
            throw [ArgumentException]::new('Invalid calibration extent.')
        }
        [int] $ticks = [int]($curves.Length / 2)
        for ($channel = 0; $channel -lt 2; $channel++) {
            [double] $step = 20.0
            if ($channel -eq 1) { $step = 0.5 }
            for ($t = 0; $t -lt $ticks; $t++) {
                [int] $i = $channel * $ticks + $t
                [double] $v = $curves[$i]
                [double] $u = [Math]::Clamp(48.0 + $v / $step, 0.0, 126.0)
                [int] $bin = [int][Math]::Floor($u)
                [double] $f = $u - $bin
                $bin += 128 * $channel
                $curves[$i] = [float]($v + (1.0 - $f) * $knots[$bin] + $f * $knots[$bin + 1])
            }
        }
    }

    # Packed key = slot * 257^2 + (a+1)*257 + b+1. Triple slots start
    # at 22 + (left+1). Zero in either digit represents a boundary.
    # Each sorted key binds context, duration, token, phase and phase2.
    # Outputs must be distinct. Return weak triple count or -(bad center index+1).
    static [int] Resolve([int[]] $tokens, [int[]] $keys, [int[]] $bindings,
        [int[]] $fixedRows, [int[]] $support, [int[]] $rows, [int[]] $durationRows,
        [int[]] $motionRows, [double[]] $values, [float[]] $factors, [int[]] $weak) {
        [int] $count = $tokens.Length
        for ($i = 0; $i -lt $count; $i++) {
            if ($tokens[$i] -lt 0 -or $tokens[$i] -gt 255) { return -1 - $i }
        }
        for ($j = 0; $j -lt 8; $j++) { $motionRows[$j] = $fixedRows[$j] }
        [int[]] $ids = [int[]]::new(23)
        for ($j = 1; $j -le 5; $j++) { $ids[$j] = $j * 66049 }
        [int[]] $offsets = @(-4,-3,-2,-1,1,2,3,4)
        [double] $extent = [Math]::Log(1.0 + $count) / 5.0
        [int] $missing = 0
        for ($i = 0; $i -lt $count; $i++) {
            [int] $center = $tokens[$i]
            [int] $base = $i * 23
            [int] $block = 8 + $i * 85
            $ids[0] = $center + 1
            $values[$base] = 2.0
            $values[$base + 1] = 1.0
            $values[$base + 2] = [double]$i / ($count - 1)
            $values[$base + 3] = 1.0 / ($count - $i)
            $values[$base + 4] = 1.0 / ($i + 1)
            $values[$base + 5] = $extent
            for ($j = 0; $j -lt 8; $j++) {
                [int] $slot = 6 + 2 * $j
                [int] $pos = $i + $offsets[$j]
                [int] $digit = 0
                if ($pos -ge 0 -and $pos -lt $count) { $digit = $tokens[$pos] + 1 }
                $ids[$slot] = $slot * 66049 + $digit
                $ids[$slot + 1] = $ids[$slot] + 66049 + ($center + 1) * 257
                $values[$base + $slot] = 1.0 / [Math]::Sqrt([double][Math]::Abs($offsets[$j]))
                $values[$base + $slot + 1] = $values[$base + $slot]
            }
            [int] $left = 0
            [int] $right = 0
            if ($i -gt 0) { $left = $tokens[$i - 1] + 1 }
            if ($i + 1 -lt $count) { $right = $tokens[$i + 1] + 1 }
            $ids[22] = (22 + $left) * 66049 + ($center + 1) * 257 + $right
            $values[$base + 22] = 1.0
            for ($j = 0; $j -lt 23; $j++) {
                [int] $lo = 0
                [int] $hi = $keys.Length
                while ($lo -lt $hi) {
                    [int] $mid = ($lo + $hi) -shr 1
                    if ($keys[$mid] -lt $ids[$j]) { $lo = $mid + 1 } else { $hi = $mid }
                }
                [int] $src = 0
                if ($lo -lt $keys.Length -and $keys[$lo] -eq $ids[$j]) { $src = 5 * ($lo + 1) }
                $rows[$base + $j] = $bindings[$src]
                $durationRows[$base + $j] = $bindings[$src + 1]
                $factors[$base + $j] = [float]$values[$base + $j]
                for ($k = 0; $k -lt 3; $k++) {
                    $motionRows[$block + 3 * $j + $k] = $bindings[$src + 2 + $k]
                }
            }
            [int] $row = $durationRows[$base]
            if ($row -lt 0 -or $support[$row] -lt 3) { return -1 - $i }
            $row = $durationRows[$base + 22]
            if ($row -lt 0 -or $support[$row] -lt 3) {
                $weak[$missing] = $i
                $missing++
            }
            for ($j = 0; $j -lt 16; $j++) {
                $motionRows[$block + 69 + $j] = $fixedRows[8 + 16 * $center + $j]
            }
        }
        return $missing
    }

    # FPR1 row zero holds the intercept. Missing coordinates resolve to -1.
    static [int[]] Duration([int[]] $rows, [double[]] $factors, [float[]] $weights) {
        if ($rows.Length -ne $factors.Length -or $rows.Length % 23 -ne 0 -or
            $rows.Length -lt 46 -or $rows.Length -gt 512 * 23) {
            throw [ArgumentException]::new('Invalid duration coordinates.')
        }
        [int[]] $result = [int[]]::new([int]($rows.Length / 23))
        for ($i = 0; $i -lt $result.Length; $i++) {
            [double] $sum = $weights[0]
            for ($j = 23 * $i; $j -lt 23 * ($i + 1); $j++) {
                if ($rows[$j] -ge 0) { $sum += [double]$weights[$rows[$j]] * $factors[$j] }
            }
            $result[$i] = [int][Math]::Clamp([Math]::Round([Math]::Exp($sum)), 1.0, 50.0)
        }
        return $result
    }

    # Each motion coordinate addresses an interleaved FP32 (pitch, signed N) pair.
    # Keep binary64 accumulation in acquisition order, then emit channel-major FP32.
    static [float[]] Motion([int[]] $durations, [double[]] $factors, [int[]] $rows, [float[]] $weights) {
        [int] $count = $durations.Length
        if ($count -lt 2 -or $count -gt 512 -or $factors.Length -ne 23 * $count -or
            $rows.Length -ne 8 + 85 * $count -or $weights.Length -lt 2 -or $weights.Length % 2 -ne 0) {
            throw [ArgumentException]::new('Invalid motion coordinates.')
        }
        [int[]] $starts = [int[]]::new($count + 1)
        for ($i = 0; $i -lt $count; $i++) {
            if ($durations[$i] -lt 1 -or $durations[$i] -gt 50) { throw [ArgumentException]::new('Invalid duration.') }
            $starts[$i + 1] = $starts[$i] + 2 * $durations[$i]
        }
        [int] $ticks = $starts[$count]
        [int[]] $owner = [int[]]::new($ticks)
        for ($i = 0; $i -lt $count; $i++) {
            for ($t = $starts[$i]; $t -lt $starts[$i + 1]; $t++) { $owner[$t] = $i }
        }
        [int[]] $lags = @(-16,-8,-4,-2,-1,0,1,2,4,8,16)
        [float[]] $result = [float[]]::new(2 * $ticks)
        [double[]] $values = [double[]]::new(8)
        $values[0] = 1
        for ($t = 0; $t -lt $ticks; $t++) {
            $i = $owner[$t]
            [int] $block = 8 + 85 * $i
            [double] $phase = 2.0 * (($t - $starts[$i] + 0.5) / (2 * $durations[$i])) - 1.0
            $values[1] = $phase
            $values[2] = $phase * $phase
            $values[3] = [Math]::Log(1.0 + $durations[$i])
            $values[4] = [double]$t / ($ticks - 1)
            $values[5] = 1.0 / ($t + 1)
            $values[6] = 1.0 / ($ticks - $t)
            $values[7] = $t % 2
            for ($channel = 0; $channel -lt 2; $channel++) {
                [double] $sum = $weights[$channel]
                for ($j = 0; $j -lt 8; $j++) {
                    if ($rows[$j] -ge 0) { $sum += [double]$weights[2 * $rows[$j] + $channel] * $values[$j] }
                }
                for ($j = 0; $j -lt 23; $j++) {
                    [double] $factor = $factors[23 * $i + $j]
                    [int] $key = $block + 3 * $j
                    if ($rows[$key] -ge 0) { $sum += [double]$weights[2 * $rows[$key] + $channel] * $factor }
                    if ($rows[$key + 1] -ge 0) {
                        $sum += [double]$weights[2 * $rows[$key + 1] + $channel] * ($factor * $phase)
                    }
                    if ($rows[$key + 2] -ge 0) {
                        $sum += [double]$weights[2 * $rows[$key + 2] + $channel] * ($factor * (1.5 * $phase * $phase - 0.5))
                    }
                }
                for ($j = 0; $j -lt 11; $j++) {
                    [int] $neighbor = $owner[[Math]::Clamp($t + $lags[$j], 0, $ticks - 1)]
                    [int] $row = $rows[8 + 85 * $neighbor + 69 + $j]
                    if ($row -ge 0) { $sum += $weights[2 * $row + $channel] }
                }
                for ($j = -1; $j -le 1; $j++) {
                    $neighbor = $i + $j
                    if ($neighbor -lt 0 -or $neighbor -ge $count) { continue }
                    $row = $rows[8 + 85 * $neighbor + 81 + $j]
                    if ($row -ge 0) { $sum += [double]$weights[2 * $row + $channel] * [Math]::Log(1.0 + $durations[$neighbor]) }
                }
                $row = $rows[$block + 83]
                if ($row -ge 0) { $sum += [double]$weights[2 * $row + $channel] * [Math]::Log(1.0 + $t - $starts[$i]) }
                $row = $rows[$block + 84]
                if ($row -ge 0) { $sum += [double]$weights[2 * $row + $channel] * [Math]::Log([double]($starts[$i + 1] - $t)) }
                $result[$channel * $ticks + $t] = [float]$sum
            }
        }
        return $result
    }

    # Each token has six general features, eight offset/pair pairs and one triple.
    # The loader resolves missing keys to -1 and stores the bias in row zero.
    static [float[]] Encode([int[]] $rows, [float[]] $factors, [float[]] $coefficients) {
        if ($rows.Length -ne $factors.Length -or $rows.Length % 23 -ne 0 -or
            $rows.Length -lt 23 -or $rows.Length -gt 512 * 23 -or $coefficients.Length % 1024 -ne 0) {
            throw [ArgumentException]::new('Invalid context coordinates.')
        }
        [int] $count = [int]($rows.Length / 23)
        [float[]] $context = [float[]]::new($count * 1024)
        [double[]] $sum = [double[]]::new(1024)
        for ($i = 0; $i -lt $count; $i++) {
            for ($c = 0; $c -lt 1024; $c++) { $sum[$c] = $coefficients[$c] }
            for ($j = $i * 23; $j -lt ($i + 1) * 23; $j++) {
                if ($rows[$j] -eq -1) { continue }
                if ($rows[$j] -lt 1 -or $rows[$j] -ge $coefficients.Length / 1024) {
                    throw [ArgumentException]::new('Invalid context row.')
                }
                [int] $offset = $rows[$j] * 1024
                for ($c = 0; $c -lt 1024; $c++) {
                    $sum[$c] += [double]$factors[$j] * $coefficients[$offset + $c]
                }
            }
            for ($c = 0; $c -lt 1024; $c++) { $context[$i * 1024 + $c] = [float]$sum[$c] }
        }
        return $context
    }

    static [float[]] Predict([int[]] $tokens, [int[]] $durations, [float[]] $context,
        [float[]] $pitch, [float[]] $noise, [float[]] $mean, [float[]] $scale,
        [float[]] $bias, [int[]] $indices, [float[]] $weights) {
        [int] $count = $tokens.Length
        [int] $ticks = $pitch.Length
        if ($count -lt 1 -or $count -gt 512 -or $durations.Length -ne $count -or
            $context.Length -ne 1024 * $count -or $noise.Length -ne $ticks -or
            $mean.Length -ne 2576 -or $scale.Length -ne 2576 -or $bias.Length -ne 512 -or
            $indices.Length -ne 65536 -or $weights.Length -ne 65536) {
            throw [ArgumentException]::new('Invalid Heart field dimensions.')
        }
        [int] $extent = 0
        for ($i = 0; $i -lt $count; $i++) {
            if ($tokens[$i] -lt 0 -or $tokens[$i] -ge 256 -or $durations[$i] -lt 1 -or $durations[$i] -gt 50) {
                throw [ArgumentException]::new('Invalid token or duration.')
            }
            $extent += 2 * $durations[$i]
        }
        if ($extent -ne $ticks) { throw [ArgumentException]::new('Heart field clock mismatch.') }

        [int[]] $owner = [int[]]::new($ticks)
        [int] $start = 0
        for ($i = 0; $i -lt $count; $i++) {
            [int] $end = $start + 2 * $durations[$i]
            for ($t = $start; $t -lt $end; $t++) { $owner[$t] = $i }
            $start = $end
        }

        # Reuse a single tick. Normalize separately to preserve both FP32 roundings.
        [float[]] $row = [float[]]::new(2576)
        [float[]] $normalized = [float[]]::new(2576)
        [float[]] $field = [float[]]::new(512 * $ticks)
        $start = 0
        for ($t = 0; $t -lt $ticks; $t++) {
            $i = $owner[$t]
            if ($t -gt 0 -and $owner[$t - 1] -ne $i) { $start = $t }
            [double] $phase = ($t - $start + 0.5) / (2 * $durations[$i])
            [int] $left = [Math]::Max(0, $t - 4)
            [int] $right = [Math]::Min($ticks - 1, $t + 4)
            [int] $previous = [Math]::Max(0, $t - 1)
            [int] $next = [Math]::Min($ticks - 1, $t + 1)
            $row[$tokens[$i]] = 1
            $row[256 + $tokens[$i]] = [float]($phase - 0.5)
            $row[512] = [float]$phase
            $row[513] = [float]($phase * $phase)
            $row[514] = [float]($phase * $phase * $phase)
            $row[515] = [float][Math]::Log(1.0 + $durations[$i])
            $row[516] = $pitch[$t]
            $row[517] = $noise[$t]
            $row[518] = $pitch[$previous] - $pitch[$t]
            $row[519] = $noise[$previous] - $noise[$t]
            $row[520] = $pitch[$next] - $pitch[$t]
            $row[521] = $noise[$next] - $noise[$t]
            $row[522] = $pitch[$left] - $pitch[$t]
            $row[523] = $noise[$left] - $noise[$t]
            $row[524] = $pitch[$right] - $pitch[$t]
            $row[525] = $noise[$right] - $noise[$t]
            $row[526] = [float]([double]$t / ($ticks - 1))
            $row[527] = $t % 2
            for ($c = 0; $c -lt 512; $c++) {
                [float] $current = $context[$i * 1024 + $c]
                $row[528 + $c] = $current
                $row[1040 + $c] = $context[$i * 1024 + 512 + $c]
                $row[1552 + $c] = $context[$owner[$left] * 1024 + $c] - $current
                $row[2064 + $c] = $context[$owner[$right] * 1024 + $c] - $current
            }
            # Vector<float> uses 128-bit lanes on ARM64 with hardware SIMD.
            # Preserve FP32 subtract then divide, and the ordered FP64 reduction below.
            [int] $width = [System.Numerics.Vector[float]]::Count
            for ($j = 0; $j -le 2576 - $width; $j += $width) {
                [System.Numerics.Vector[float]] $v = [System.Numerics.Vector[float]]::new($row,$j)
                [System.Numerics.Vector[float]] $m = [System.Numerics.Vector[float]]::new($mean,$j)
                [System.Numerics.Vector[float]] $s = [System.Numerics.Vector[float]]::new($scale,$j)
                [System.Numerics.Vector[float]] $d = [System.Numerics.Vector[float]]::op_Subtraction($v,$m)
                [System.Numerics.Vector[float]] $result = [System.Numerics.Vector[float]]::op_Division($d,$s)
                $result.CopyTo($normalized,$j)
            }
            for (; $j -lt 2576; $j++) {
                $normalized[$j] = [float]($row[$j] - $mean[$j]) / $scale[$j]
            }
            for ($c = 0; $c -lt 512; $c++) {
                [double] $sum = $bias[$c]
                for ($j = 128 * $c; $j -lt 128 * ($c + 1); $j++) {
                    $sum += [double]$weights[$j] * $normalized[$indices[$j]]
                }
                $field[$c * $ticks + $t] = [float]$sum
            }
            $row[$tokens[$i]] = 0
            $row[256 + $tokens[$i]] = 0
        }
        return $field
    }
}
