#requires -Version 7.4
# A generator that leaves out residual pairs (-SkipPairs) adds each one's average output instead, folded into the bias of the convolution
# before it, so it costs nothing while it runs. Where each goes is the build's (Layout.PairAverages); how much is the voice's
# (tools/New-PairAverages.ps1). Table layout: see Kokoro.FoldedTables.ps1. These come first, and that folding after them.
#
# A convolution's output can pass 16 bits with an average in it. Halvings says how often a channel's output is halved to make room:
# every window one place up, and the ratio that follows doubled, so the result keeps its scale.
# The tables without the voice levels at their end, which may be anybody's.
function Get-KokoroTablesHash([byte[]]$Tables) { [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([IO.MemoryStream]::new($Tables, 0, $Tables.Length - 110592))) }
function Add-KokoroPairAverages {
    param([Parameter(Mandatory)][byte[]]$Tables, [Parameter(Mandatory)][object]$Pairs)
    if ((Get-KokoroTablesHash $Tables) -cne $Pairs.TablesSHA256) { throw 'The averages were worked out for other tables, or these tables already have them.' }
    $out = [byte[]]$Tables.Clone()
    $window = { param([int]$l) [math]::Pow(2, $l + 15) + $(if ($l -ge 1) { [math]::Pow(2, $l - 1) } else { 0 }) }
    foreach ($place in $Pairs.Places) {
        $values = @($Pairs.Values | Where-Object Convolution -CEQ $place.Convolution)
        if ($values.Count -ne 1 -or $values[0].Average.Count -ne $place.Channels -or $values[0].Halvings.Count -ne $place.Channels) { throw "No averages for the $($place.Channels) channels of $($place.Convolution)." }
        for ($c = 0; $c -lt $place.Channels; $c++) {
            [int]$h = $values[0].Halvings[$c]; [int]$at = $place.Tables + [math]::Floor($c / 32) * 1536 + 4 * ($c % 32)
            [int]$ratioAt = $place.Ratios + 4 * $c; $ratio = [BitConverter]::ToInt32($Tables, $ratioAt) -band 0xFFFF; $new = $ratio -shl $h
            if ($ratio -lt 1 -or $new -gt 32767 -or $h -lt 0) { throw "$($place.Convolution), channel ${c}: a ratio of $ratio cannot make up for $h halvings." }
            $(if ($place.RatioForm -ceq 'HalfwordVectors') { [BitConverter]::GetBytes([uint32]($new * 0x10001L)) } else { [BitConverter]::GetBytes([int]$new) }).CopyTo($out, $ratioAt)
            foreach ($group in 0, 1) {
                $plane = $at + 512 * $group; [long]$bias = [BitConverter]::ToInt32($Tables, $plane + 128); $l = 0
                foreach ($half in 0, 1) {
                    $scale = [BitConverter]::ToUInt32($Tables, $plane + 256 * $half); $exponent = [int]($scale -shr 10)
                    if ($scale -band 0x3FF -or $exponent - $h -lt 1 -or $exponent -gt 30) { throw "Table scale $scale of $($place.Convolution), channel $c cannot be halved $h times." }
                    if ($half) { if ($exponent -ne 24 - $l -or [BitConverter]::ToInt32($Tables, $plane + 384) -ne $bias) { throw "The two planes of $($place.Convolution), channel $c differ." } } else { $l = 16 - $exponent }
                    [BitConverter]::GetBytes([uint32](($exponent - $h) -shl 10)).CopyTo($out, $plane + 256 * $half)
                }
                $bias += [long]((& $window ($l + $h)) - (& $window $l))
                # The average, from the residual stream's units to the convolution's, in the second group's accumulator.
                if ($group) { $bias += [long][math]::Round($values[0].Average[$c] * 32768 / $ratio * [math]::Pow(2, $l)) }
                if ([math]::Abs($bias) -gt [int]::MaxValue) { throw "The table bias of $($place.Convolution), channel $c overflows." }
                foreach ($half in 0, 1) { [BitConverter]::GetBytes([int]$bias).CopyTo($out, $plane + 256 * $half + 128) }
            }
            if ($place.Shifts -ge 0) {
                [int]$shiftAt = $place.Shifts + 4 * $c; $shift = ([BitConverter]::ToInt32($Tables, $shiftAt) -band 0xFFFF) + $h
                if ($shift -gt 15) { throw "The third group of $($place.Convolution), channel $c cannot be halved $h times." }
                [BitConverter]::GetBytes([uint32]($shift * 0x10001L)).CopyTo($out, $shiftAt)
            }
        }
    }
    , $out
}
# What a build says of the pairs it leaves out (pair-averages.clixml), or nothing.
function Get-KokoroPairAverages {
    param([Parameter(Mandatory)][string]$EmissionDirectory)
    $file = Join-Path $EmissionDirectory 'pair-averages.clixml'; if (Test-Path -LiteralPath $file) { Import-Clixml -LiteralPath $file }
}
