#requires -Version 7.7
# Experimental opt-in contextual N residual acquired from 12 disjoint af_heart teacher utterances.
# Preserves original HeartScore.bin and Invoke-FastHeartScore parity paths unchanged.

$script:ContextualNResiduals = @{
    # Mean (N_teach - N_proc) at 8 normalized token knots, shrunk by n / (n + 4)
    'Nasal|PrePause' = [double[]]@(0.531, 0.305, -0.951, -1.257, -1.271, -1.407, -1.649, -1.758) # n=12, shrink=0.75
    'Stop|PrePause'  = [double[]]@(1.872, 2.075,  1.139,  0.080, -0.196, -0.303, -0.385, -0.491) # n=12, shrink=0.75
}

function Get-HeartPhoneManner {
    param([char]$Phone)
    if ($Phone -cin 'm', 'n', 'ŋ') { return 'Nasal' }
    if ($Phone -cin 'ɹ', 'ɚ') { return 'Rhotic' }
    if ($Phone -cin 'p', 'b', 't', 'd', 'k', 'g') { return 'Stop' }
    return 'Other'
}

function Convert-HeartScoreContextualN {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string] $Phones,
        [Parameter(Mandatory)][int[]] $Durations,
        [Parameter(Mandatory)][float[]] $N,
        [switch] $IncludeStopPrePause
    )
    $chars = ('^' + $Phones + '$').ToCharArray()
    if ($Durations.Length -ne $chars.Length) {
        throw "Duration count ($($Durations.Length)) disagrees with padded phone count ($($chars.Length))."
    }
    $outN = [float[]]$N.Clone()
    $tick = 0
    for ($i = 0; $i -lt $chars.Length; $i++) {
        $m = 2 * $Durations[$i]
        $manner = Get-HeartPhoneManner -Phone $chars[$i]
        $applyKey = $null
        if ($i + 1 -lt $chars.Length) {
            $next = $chars[$i + 1]
            $isPrePause = ($next -cin ' ', '.', ',', '!', '?', '$')
            if ($isPrePause -and $manner -ceq 'Nasal') {
                $applyKey = 'Nasal|PrePause'
            } elseif ($IncludeStopPrePause -and $isPrePause -and $manner -ceq 'Stop') {
                $applyKey = 'Stop|PrePause'
            }
        }
        if ($null -ne $applyKey) {
            $knots = $script:ContextualNResiduals[$applyKey]
            for ($j = 0; $j -lt $m; $j++) {
                $p = [Math]::Max(0.0, [Math]::Min(7.0, 8.0 * ($j + 0.5) / $m - 0.5))
                $k0 = [int][Math]::Floor($p)
                $k1 = [Math]::Min(7, $k0 + 1)
                $w = $p - $k0
                $delta = (1.0 - $w) * $knots[$k0] + $w * $knots[$k1]
                $outN[$tick + $j] = [float]($outN[$tick + $j] + $delta)
            }
        }
        $tick += $m
    }
    if ($tick -ne $N.Length) {
        throw "Total ticks ($tick) disagrees with N length ($($N.Length))."
    }
    return ,$outN
}

Export-ModuleMember -Function Convert-HeartScoreContextualN, Get-HeartPhoneManner
