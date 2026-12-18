# FP32 Heart field, FSP1. Context is token-major with 512 text and 512 duration channels.
class StudentAcousticField {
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
            for ($j = 0; $j -lt 2576; $j++) {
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
