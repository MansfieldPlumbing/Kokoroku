# Investigation kernels. Decoder and generator retain their original arithmetic.
class HeartDecoderReduction {
    static [float[]] Style([float[]] $style, [float[]] $weight, [float[]] $bias) {
        $result = [float[]]::new($bias.Length)
        for ($row = 0; $row -lt $result.Length; $row++) {
            $sum = [float]0
            for ($j = 0; $j -lt $style.Length; $j++) {
                $sum = [float]($sum + [float]($weight[$row * $style.Length + $j] * $style[$j]))
            }
            $result[$row] = [float]($sum + $bias[$row])
            if ($row -lt $result.Length / 2) { $result[$row] = [float]([float]1 + $result[$row]) }
        }
        return $result
    }

    static [double[]] Levels([float[]] $values, [int] $frames, [int[]] $tokenFrames) {
        $channels = [int]($values.Length / $frames)
        $result = [double[]]::new(2 * $channels)
        for ($channel = 0; $channel -lt $channels; $channel++) {
            $at = $channel * $frames
            $total = [double]0; $totalSquared = [double]0
            foreach ($duration in $tokenFrames) {
                $sum = [double]0; $squares = [double]0
                for ($tick = 0; $tick -lt $duration; $tick++) {
                    $value = [double]$values[$at]
                    $sum += $value; $squares += $value * $value; $at++
                }
                $total += $sum; $totalSquared += $squares
            }
            $mean = $total / [double]$frames
            $result[$channel] = [double][float]$mean
            $result[$channel + $channels] = [double][float][Math]::Max([double]0, $totalSquared / [double]$frames - $mean * $mean)
        }
        return $result
    }

    static [float[]] Normalize([float[]] $values, [int] $frames, [float[]] $style,
        [float[]] $weight, [float[]] $bias, [double[]] $levels, [bool] $activate, [bool] $sharedVariance) {
        $channels = $weight.Length
        $varianceSum = [double]0
        if ($sharedVariance) {
            for ($c = 0; $c -lt $channels; $c++) { $varianceSum += $levels[$channels + $c] }
        }
        $result = [float[]]::new($values.Length)
        for ($c = 0; $c -lt $channels; $c++) {
            $variance = [float]$levels[$channels + $c]
            if ($sharedVariance) { $variance = [float]($varianceSum / [double]$channels) }
            $mean = [float]$levels[$c]
            $inverse = [float]([float]1 / [MathF]::Sqrt([float]($variance + [float]0.00001)))
            for ($t = 0; $t -lt $frames; $t++) {
                $index = $c * $frames + $t
                $normal = [float]([float]($values[$index] - $mean) * $inverse)
                $normal = [float]([float]($normal * $weight[$c]) + $bias[$c])
                $value = [float]([float]($normal * $style[$c]) + $style[$c + $channels])
                if ($activate -and $value -lt [float]0) { $value = [float]($value * [float]0.2) }
                $result[$index] = $value
            }
        }
        return $result
    }

    static [float[]] Center([float[]] $weights) {
        $result = [float[]]::new([int]($weights.Length / 3))
        for ($i = 0; $i -lt $result.Length; $i++) { $result[$i] = $weights[3 * $i + 1] }
        return $result
    }

    static [float[]] Expand([float[]] $values, [int] $frames, [float[]] $weights, [float[]] $bias) {
        $output = [float[]]::new(2 * $values.Length)
        for ($c = 0; $c -lt $bias.Length; $c++) {
            $at = $c * $frames
            $w0 = $weights[3 * $c]; $w1 = $weights[3 * $c + 1]; $w2 = $weights[3 * $c + 2]
            for ($t = 0; $t -lt $frames; $t++) {
                $value = $values[$at + $t]
                $following = [float]0
                if ($t + 1 -lt $frames) { $following = $values[$at + $t + 1] }
                $even = [float]([float]0 + [float]($value * $w1))
                $odd = [float]([float]0 + [float]($following * $w0))
                $odd = [float]($odd + [float]($value * $w2))
                $outAt = 2 * ($at + $t)
                $output[$outAt] = [float]($even + $bias[$c])
                $output[$outAt + 1] = [float]($odd + $bias[$c])
            }
        }
        return $output
    }

    static [double[]] Error([float[]] $field, [float[]] $reference) {
        if ($field.Length -ne $reference.Length -or $field.Length % 2 -ne 0) { throw [ArgumentException]::new('Field extent mismatch.') }
        $pairMean = [double]0; $pairDifference = [double]0; $peak = [double]0
        for ($i = 0; $i -lt $field.Length; $i += 2) {
            $a = [double]$field[$i] - $reference[$i]; $b = [double]$field[$i + 1] - $reference[$i + 1]
            if (-not [double]::IsFinite($a) -or -not [double]::IsFinite($b)) { throw [ArgumentException]::new('Nonfinite field.') }
            $pairMean += ($a + $b) * ($a + $b) * [double]0.5
            $pairDifference += ($a - $b) * ($a - $b) * [double]0.5
            $peak = [Math]::Max($peak, [Math]::Max([Math]::Abs($a), [Math]::Abs($b)))
        }
        $result = [double[]]::new(3)
        $result[0] = $pairMean / [double]$field.Length
        $result[1] = $pairDifference / [double]$field.Length
        $result[2] = $peak
        return $result
    }

    static [float[]] Text([float[]] $context, [int] $tokens) {
        $text = [float[]]::new(512 * $tokens)
        for ($i = 0; $i -lt $tokens; $i++) {
            for ($c = 0; $c -lt 512; $c++) { $text[$c * $tokens + $i] = $context[$i * 1024 + $c] }
        }
        return $text
    }
}
