#requires -Version 7.4
# The second accumulator group of a convolution without a low input plane, as one constant per channel. Its accumulator is
# zero, so its two stores are fixed bytes, w2 = sat_u8(B2 / 2^(L2 + 8)) << 8 | (B2 / 2^L2) & 255 (floors). The constant is
# the signed window, w2 - 32768, in both halfwords of the channel's word at Rest. The combine adds it with the saturating
# add that took the stored planes. (Adding it to the first group's bias instead is not exact: that moves the point where
# the first window clips, and the low byte wraps there.)
# Table layout per 32 channels: planes 0..5 (group p/2; high, low), each 32 fp16 scale words then 32 int32 biases. The high
# plane's exponent field is 16 - L.
function Convert-KokoroFoldedTables {
    param([Parameter(Mandatory)][byte[]]$Tables, [Parameter(Mandatory)][object[]]$Folds)
    $out = [byte[]]$Tables.Clone()
    foreach ($fold in $Folds) {
        for ($c = 0; $c -lt $fold.Channels; $c++) {
            [int]$at = $fold.Offset + [math]::Floor($c / 32) * 1536 + 4 * ($c % 32) + 512
            $scale = [BitConverter]::ToUInt32($Tables, $at)
            if ($scale -band 0x3FF -or $scale -lt 0x400 -or $scale -gt 0x4000) { throw "Table scale $scale at $at is not a window of shift 0 to 15." }
            $shift = 16 - [int]($scale -shr 10)
            [long]$bias = [BitConverter]::ToInt32($Tables, $at + 128)
            if ([BitConverter]::ToInt32($Tables, $at + 256 + 128) -ne $bias) { throw "The group's two planes differ in bias at $at." }
            [long]$constant = (([math]::Clamp($bias -shr ($shift + 8), 0L, 255L) -shl 8) -bor (($bias -shr $shift) -band 255)) - 32768
            [BitConverter]::GetBytes([uint32](($constant -band 0xFFFF) * 0x10001L)).CopyTo($out, [int]$fold.Rest + 4 * $c)
        }
    }
    , $out
}
# What a build says of its folded tables: folded-tables.clixml, or folded-tables.json from the builds that still write that. Else nothing.
function Get-KokoroFolds {
    param([Parameter(Mandatory)][string]$EmissionDirectory)
    $file = Join-Path $EmissionDirectory 'folded-tables.clixml'; if (Test-Path -LiteralPath $file) { return Import-Clixml -LiteralPath $file }
    $file = Join-Path $EmissionDirectory 'folded-tables.json'; if (Test-Path -LiteralPath $file) { Get-Content -LiteralPath $file -Raw | ConvertFrom-Json }
}
# The tables a build needs: the fixture's own, or for a build that folded some, a folded copy beside it. Folding
# tables that are already folded changes nothing. A build that leaves out residual pairs has their averages put in first.
function Get-KokoroBuildTables {
    param([Parameter(Mandatory)][string]$EmissionDirectory, [Parameter(Mandatory)][string]$FixtureDirectory)
    $tables = Join-Path $FixtureDirectory 'tables.bin'; $folds = @(Get-KokoroFolds $EmissionDirectory)
    if (-not $folds.Count) { return $tables }
    $bytes = [IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $tables).Path)
    . (Join-Path $PSScriptRoot 'Kokoro.PairAverages.ps1'); if ($pairs = Get-KokoroPairAverages $EmissionDirectory) { $bytes = Add-KokoroPairAverages $bytes $pairs }
    $path = Join-Path $EmissionDirectory 'folded-tables.bin'
    [IO.File]::WriteAllBytes($path, (Convert-KokoroFoldedTables $bytes $folds))
    $path
}
