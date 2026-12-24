# Writes what tools/Export-LiveGenerator.ps1 -PairAverages needs: one voice's average output of the residual pairs that build leaves out.
# -Values: a table with the columns convolution, channel, average (in units of the residual stream) and halvings (the headroom the
# channel's convolution needs with the average in it), channels in order. -Tables: the generator's tables.bin they were worked out for.
param([Parameter(Mandatory)][string]$Values,[Parameter(Mandatory)][string]$Tables,[Parameter(Mandatory)][string]$OutputPath)
$ErrorActionPreference='Stop'; $exact=[Globalization.CultureInfo]::InvariantCulture; . "$PSScriptRoot/../src/jobs/Kokoro.PairAverages.ps1"
$made=@(Import-Csv -LiteralPath $Values | Group-Object convolution | ForEach-Object { $rows=@($_.Group); for($c=0;$c -lt $rows.Count;$c++){ if([int]$rows[$c].channel -ne $c){ throw "The channels of $($_.Name) are not in order." } }
    [pscustomobject]@{Convolution=$_.Name;Average=[double[]]@($rows.ForEach{ [double]::Parse($_.average,$exact) });Halvings=[int[]]@($rows.ForEach{ [int]$_.halvings })} })
[pscustomobject]@{TablesSHA256=(Get-KokoroTablesHash ([IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $Tables).Path)));Values=$made} | Export-Clixml -Depth 4 -LiteralPath $OutputPath
