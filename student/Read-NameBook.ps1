# The names in Moby's pronunciation list (public domain): every one-word capitalised entry, with * where the same letters are
# also an ordinary word. Sounds are not repeated here, because the dictionary has them.
param([Parameter(Mandatory)][string] $Moby, [string] $Out = "$PSScriptRoot/names.txt")
$low = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal); $names = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
foreach ($line in [IO.File]::ReadLines($Moby, [Text.Encoding]::Latin1)) { $word = $line.Split(' ')[0].Split('/')[0]; if ($word -cmatch '^[a-z]+$') { $null = $low.Add($word) } elseif ($word -cmatch '^[A-Z][a-z]+$') { $null = $names.Add($word) } }
$sorted = [string[]]@($names); [Array]::Sort($sorted, [StringComparer]::Ordinal)
[IO.File]::WriteAllText($Out, (($sorted.ForEach({ $low.Contains($_.ToLowerInvariant()) ? "$_*" : $_ }) -join "`n") + "`n"), [Text.UTF8Encoding]::new($false)); "$($sorted.Count) names"
