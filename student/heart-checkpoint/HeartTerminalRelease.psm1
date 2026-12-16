using module ../SpeechPerformanceScore.psm1
#requires -Version 7.7

class HeartTerminalReleasePolicy {
    [string]   $Name
    [int]      $TargetDurationUnits
    [double]   $VoicedHoldFraction
    [double[]] $NKnots
    [float]    $UnvoicedF0Value = -1.0
    [string[]] $SupportedNBins
}

function Get-HeartQuantizedNBin {
    param([double]$Value)
    $r = [Math]::Round($Value / 2.0)
    if ($r -eq 0.0 -and [BitConverter]::DoubleToInt64Bits($r) -lt 0) { return '-0' }
    return [string]([int]$r)
}

function Test-HeartNBinSupport {
    param(
        [Parameter(Mandatory)][double[]] $Values,
        [Parameter(Mandatory)] $FieldBank
    )
    $bins = [Collections.Generic.List[string]]::new()
    foreach ($v in $Values) {
        $b = Get-HeartQuantizedNBin -Value $v
        if (-not $FieldBank.ContainsKey("N0$b") -or -not $FieldBank.ContainsKey("N1$b")) {
            throw "Value $v maps to unsupported Operations bin '$b'."
        }
        if (-not $bins.Contains($b)) { $bins.Add($b) }
    }
    return $bins.ToArray()
}

function Get-HeartDurationShrinkage {
    param(
        [Parameter(Mandatory)] $Model,
        [Parameter(Mandatory)][string] $Phones,
        [double] $LrDen = 8.0,
        [double] $LrFactor = 0.9,
        [double] $TDen = 15.0,
        [int]    $TMinN = 8,
        [double] $BDen = 10.0
    )
    $row = [ScoreRow]::new(('^' + $Phones + '$'), $null, $null, $null)
    $n = $row.Seq.Length
    $d = [int[]]::new($n)
    $base = $Model.Base
    $res = $Model.Residual
    for ($i = 0; $i -lt $n; $i++) {
        $keys = $row.Keys[$i]
        $a = $base[$keys[0]]
        $v = $a[0] / $a[17]
        foreach ($slot in 1, 2) {
            if ($base.ContainsKey($keys[$slot])) {
                $b = $base[$keys[$slot]]
                $w = $LrFactor * $b[17] / ($b[17] + $LrDen)
                $v += $w * ($b[0] / $b[17] - $a[0] / $a[17])
            }
        }
        if ($base.ContainsKey($keys[3])) {
            $b = $base[$keys[3]]
            if ($b[17] -ge $TMinN) {
                $w = $b[17] / ($b[17] + $TDen)
                $v = (1.0 - $w) * $v + $w * ($b[0] / $b[17])
            }
        }
        if ($res.ContainsKey($keys[5])) {
            $b = $res[$keys[5]]
            $v += $b[0] / ($b[17] + $BDen)
        }
        $d[$i] = [int][Math]::Max(1, [Math]::Round($v))
    }
    return ,$d
}

function Find-HeartUtteranceFinalNasals {
    param([Parameter(Mandatory)][string] $Phones)
    $chars = ('^' + $Phones + '$').ToCharArray()
    $indices = [Collections.Generic.List[int]]::new()
    for ($i = 1; $i -lt $chars.Length - 1; $i++) {
        if ($chars[$i] -cnotin 'm', 'n', 'ŋ') { continue }
        $c1 = $chars[$i + 1]
        $c2 = if ($i + 2 -lt $chars.Length) { $chars[$i + 2] } else { [char]'$' }
        $isUtteranceFinal = ($c1 -cin '.', '!', '?', '$') -or ($c1 -eq ' ' -and $c2 -cin '.', '!', '?', '$')
        if ($isUtteranceFinal) { $indices.Add($i) }
    }
    return $indices.ToArray()
}

function New-HeartTerminalReleaseScore {
    <#
    .SYNOPSIS
        Builds a SpeechPerformanceScore whose Silence events drive terminal nasal release
        realization. Magnitude is 0.0 (no overloading Silence with N values).
    #>
    param(
        [Parameter(Mandatory)][string] $Phones,
        [Parameter(Mandatory)][int[]] $Durations,
        [Parameter(Mandatory)][HeartTerminalReleasePolicy] $Policy
    )
    $chars = ('^' + $Phones + '$').ToCharArray()
    $score = [SpeechPerformanceScore]::new()
    $score.Identity = 'HeartTerminalRelease/1'
    $score.Provenance = $Policy.Name
    $tick = 0
    $targets = Find-HeartUtteranceFinalNasals -Phones $Phones
    $targetSet = [Collections.Generic.HashSet[int]]::new()
    foreach ($idx in $targets) { $null = $targetSet.Add($idx) }

    for ($i = 0; $i -lt $chars.Length; $i++) {
        $m = 2 * $Durations[$i]
        if ($targetSet.Contains($i)) {
            $ev = [SpeechScoreEvent]::new()
            $ev.Tick = $tick
            $ev.DurationTicks = $m
            $ev.Gesture = [SpeechGestureKind]::Silence
            $ev.Role = [SpeechDeliveryRole]::Neutral
            $ev.Magnitude = 0.0
            $ev.RiseRatio = $Policy.VoicedHoldFraction
            $ev.ReleaseRatio = 1.0 - $Policy.VoicedHoldFraction
            $ev.ReferentOccurrence = "Token:${i}:$($chars[$i])"
            $ev.EvidenceNote = "UtteranceFinal nasal release gesture driven by SpeechPerformanceScore"
            $score.AddEvent($ev)
        }
        $tick += $m
    }
    $score.Ticks = $tick
    return $score
}

function Invoke-HeartTerminalReleaseProjection {
    <#
    .SYNOPSIS
        Realizes a SpeechPerformanceScore's Silence release events onto Durations, F0, and N.
        When Score.Events is empty, returns exact clones of the baseline arrays.
    #>
    param(
        [Parameter(Mandatory)][string] $Phones,
        [Parameter(Mandatory)][int[]] $BaseDurations,
        [Parameter(Mandatory)][float[]] $BaseF0,
        [Parameter(Mandatory)][float[]] $BaseN,
        [Parameter(Mandatory)][HeartTerminalReleasePolicy] $Policy,
        [switch] $ExtendDuration,
        [switch] $ApplyF0Release,
        [switch] $ApplyNTrajectory,
        [switch] $DisableAll
    )
    if ($DisableAll) {
        $emptyScore = [SpeechPerformanceScore]::new()
        $emptyScore.Identity = 'HeartTerminalRelease/Disabled'
        $emptyScore.Ticks = $BaseF0.Length
        return [pscustomobject]@{
            Durations = [int[]]$BaseDurations.Clone()
            F0 = [float[]]$BaseF0.Clone()
            N = [float[]]$BaseN.Clone()
            PerformanceScore = $emptyScore
        }
    }

    $tokens = $BaseDurations.Length
    $newD = [int[]]$BaseDurations.Clone()
    $targets = Find-HeartUtteranceFinalNasals -Phones $Phones
    $targetSet = [Collections.Generic.HashSet[int]]::new()
    foreach ($idx in $targets) { $null = $targetSet.Add($idx) }

    if ($ExtendDuration) {
        foreach ($idx in $targets) {
            if ($newD[$idx] -lt $Policy.TargetDurationUnits) {
                $newD[$idx] = $Policy.TargetDurationUnits
            }
        }
    }

    # Build the SpeechPerformanceScore FIRST so its events drive realization
    $score = New-HeartTerminalReleaseScore -Phones $Phones -Durations $newD -Policy $Policy

    $oldStart = [int[]]::new($tokens + 1)
    $newStart = [int[]]::new($tokens + 1)
    for ($i = 0; $i -lt $tokens; $i++) {
        $oldStart[$i + 1] = $oldStart[$i] + 2 * $BaseDurations[$i]
        $newStart[$i + 1] = $newStart[$i] + 2 * $newD[$i]
    }
    $totalTicks = $newStart[$tokens]
    $newF0 = [float[]]::new($totalTicks)
    $newN  = [float[]]::new($totalTicks)

    # First, resample baseline F0 and N onto the new duration clock
    for ($i = 0; $i -lt $tokens; $i++) {
        $oldLen = 2 * $BaseDurations[$i]
        $newLen = 2 * $newD[$i]
        $s0 = $oldStart[$i]
        $d0 = $newStart[$i]
        for ($j = 0; $j -lt $newLen; $j++) {
            if ($newLen -eq $oldLen) {
                $newF0[$d0 + $j] = $BaseF0[$s0 + $j]
                $newN[$d0 + $j]  = $BaseN[$s0 + $j]
            } else {
                $x = ($j + 0.5) * $oldLen / $newLen - 0.5
                $x = [Math]::Max(0.0, [Math]::Min($oldLen - 1.0, $x))
                $k0 = [int][Math]::Floor($x); $k1 = [Math]::Min($oldLen - 1, $k0 + 1); $w = $x - $k0
                $newF0[$d0 + $j] = [float]((1.0 - $w) * $BaseF0[$s0 + $k0] + $w * $BaseF0[$s0 + $k1])
                $newN[$d0 + $j]  = [float]((1.0 - $w) * $BaseN[$s0 + $k0]  + $w * $BaseN[$s0 + $k1])
            }
        }
    }

    # Drive release realization directly from SpeechPerformanceScore.Events
    foreach ($ev in $score.Events) {
        if ($ev.Gesture -ne [SpeechGestureKind]::Silence) { continue }
        $t0 = $ev.Tick
        $len = $ev.DurationTicks
        $holdTicks = [Math]::Max(2, [int][Math]::Round($len * $ev.RiseRatio))

        if ($ApplyF0Release) {
            # Preserve voiced hold inside [t0 .. t0 + holdTicks), transition to unvoiced afterward
            for ($j = $holdTicks; $j -lt $len; $j++) {
                $newF0[$t0 + $j] = $Policy.UnvoicedF0Value
            }
        }
        if ($ApplyNTrajectory) {
            for ($j = 0; $j -lt $len; $j++) {
                $p = [Math]::Max(0.0, [Math]::Min(7.0, 8.0 * ($j + 0.5) / $len - 0.5))
                $k0 = [int][Math]::Floor($p); $k1 = [Math]::Min(7, $k0 + 1); $w = $p - $k0
                $newN[$t0 + $j] = [float]((1.0 - $w) * $Policy.NKnots[$k0] + $w * $Policy.NKnots[$k1])
            }
        }
        $ev.Committed = $true
    }

    return [pscustomobject]@{
        Durations = $newD
        F0 = $newF0
        N = $newN
        PerformanceScore = $score
    }
}

Export-ModuleMember -Function Get-HeartQuantizedNBin, Test-HeartNBinSupport, Get-HeartDurationShrinkage, Find-HeartUtteranceFinalNasals, New-HeartTerminalReleaseScore, Invoke-HeartTerminalReleaseProjection
