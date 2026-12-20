#requires -Version 7.7
<#
.SYNOPSIS
What three public-domain books say about how words are made: their parts, origin, syllables and stress.
.DESCRIPTION
Reads Project Gutenberg's text of Webster's Unabridged (1913), Swinton's New Word-Analysis (1879) and Moby Hyphenator.
Writes one row a statement: source, line, word, syllables, stress (the stressed syllable counted from the end, 0 unknown),
origin (the first language the etymology names) and parts. No definition is copied. This is acquisition, outside deployment.
#>
param([Parameter(Mandatory)][string] $Webster, [Parameter(Mandatory)][string] $Swinton, [Parameter(Mandatory)][string] $Hyphenation, [Parameter(Mandatory)][string] $OutputPath)
$ErrorActionPreference = 'Stop'
$rows = [Collections.Generic.List[string]]::new(); $rows.Add("source`tline`tword`tsyllables`tstress`torigin`tparts")
$names = [ordered]@{ 'F' = 'French'; 'OF' = 'French'; 'L' = 'Latin'; 'LL' = 'Latin'; 'NL' = 'Latin'; 'Gr' = 'Greek'; 'AS' = 'English'; 'OE' = 'English'; 'It' = 'Italian'; 'Sp' = 'Spanish'; 'D' = 'Dutch'; 'G' = 'German'; 'Icel' = 'Norse'; 'Heb' = 'Hebrew'; 'Ar' = 'Arabic'; 'Skr' = 'Sanskrit'; 'Per' = 'Persian'; 'Pg' = 'Portuguese'; 'Turk' = 'Turkish'; 'Russ' = 'Russian'; 'Jap' = 'Japanese'; 'Malay' = 'Malay' }
# An abbreviation after Cf. is a cousin, not a parent, so it does not count.
$first = [regex]::new('(?<!Cf\. ?)(?<![A-Za-z.])(' + (($names.Keys | Sort-Object Length -Descending) -join '|') + ')\.(?=[\s,\]:;]|$)')
$plus = [regex]::new('(?:Pref\. )?([A-Za-z]+-?) \+ (?:E\. )?(-?[A-Za-z]+)(?: \+ (-?[A-Za-z]+))?')

# 837 words carry two main marks, as In*flex"i*bil"i*ty and Back"bone". Our dictionary sides with the first 191 times and the last 145, so their stress is 0.
# Webster: a headword in capitals on its own line, then the word respelled. " follows the stressed syllable, ` a lighter one, * and - part the rest.
$lines = [IO.File]::ReadAllLines($Webster); $head = [regex]::new("^[A-Z][A-Z'-]{2,}$")
for ($i = 0; $i -lt $lines.Count - 1; $i++) {
    if (!$head.IsMatch($lines[$i])) { continue }
    $said = $lines[$i + 1]; $cut = $said.IndexOf(','); $open = $said.IndexOf(' ('); if ($cut -lt 0 -or ($open -ge 0 -and $open -lt $cut)) { $cut = $open }; if ($cut -lt 1) { continue }
    $word = $lines[$i].ToLowerInvariant(); $said = $said.Substring(0, $cut).Trim()
    if (($said -replace '[^A-Za-z]', '').ToLowerInvariant() -cne ($word -replace '[^a-z]', '')) { continue }
    $syllables = @([regex]::Split($said.TrimEnd('"', '`', '*', '-'), '["`*-]+')).Count; $mark = $said.IndexOf('"')
    $stress = $mark -ne $said.LastIndexOf('"') ? 0 : $mark -lt 0 ? ($syllables -eq 1 ? 1 : 0) : $syllables - @([regex]::Split($said.Substring(0, $mark), '["`*-]+')).Count + 1
    $text = [Text.StringBuilder]::new(); for ($j = $i + 1; $j -lt $lines.Count -and $j -lt $i + 12 -and $lines[$j]; $j++) { $null = $text.Append($lines[$j]).Append(' ') }
    $text = $text.ToString(); $at = $text.IndexOf('Etym: ['); $at = $at -ge 0 ? $at + 7 : [regex]::Match($text, '(?<=\.) \[(?=[A-Z][A-Za-z]{0,4}\.)').Index + 2
    $origin = ''; $parts = ''
    if ($at -gt 2) { $end = $text.IndexOf(']', $at); $etym = $end -lt 0 ? $text.Substring($at) : $text.Substring($at, $end - $at); $m = $first.Match($etym); if ($m.Success) { $origin = $names[$m.Groups[1].Value] }
        $m = $plus.Match($etym); if ($m.Success) { $parts = ($m.Groups[1..3].Value.Where({ $_ }) -join ' + ').ToLowerInvariant() } else { $m = [regex]::Match($etym, '^(?:From|Fr\.|See) ([A-Z][a-z]+)'); if ($m.Success) { $parts = $m.Groups[1].Value.ToLowerInvariant() + ' +' } } }
    $rows.Add("webster`t$($i + 1)`t$word`t$syllables`t$stress`t$origin`t$parts")
}

# Swinton: 1. PED'AL: ped + al = ... The division a root stands in is its origin, and ' follows the stressed syllable.
$lines = [IO.File]::ReadAllLines($Swinton); $origin = ''; $derived = [regex]::new("^(?:\d+\.\s+)?([A-Z][A-Z']{2,})(?:, [a-z.]+)?:\s+([^=;]*\+[^=;.]*)")
for ($i = 180; $i -lt $lines.Count; $i++) {
    if ($lines[$i] -cmatch '^PART (II|III|IV|V)\.') { $origin = @{ II = 'Latin'; III = 'Greek'; IV = 'English'; V = '' }[$Matches[1]] }
    $m = $derived.Match($lines[$i]); if (!$m.Success) { continue }
    $parts = ($m.Groups[2].Value -replace '\(([^)]*)\)', '' -replace '[_]', '').Trim().ToLowerInvariant()
    $rows.Add("swinton`t$($i + 1)`t$($m.Groups[1].Value.Replace("'", '').ToLowerInvariant())`t0`t0`t$origin`t$parts")
}

# Moby: syllables parted by byte A5. It gives no stress.
$n = 0; foreach ($line in [IO.File]::ReadAllLines($Hyphenation, [Text.Encoding]::Latin1)) { $n++; if ($line -cnotmatch '^[a-z\u00A5]+$') { continue }; $rows.Add("moby`t$n`t$($line.Replace([string][char]0xA5, ''))`t$($line.Split([char]0xA5).Count)`t0`t`t") }
[IO.File]::WriteAllLines([IO.Path]::GetFullPath($OutputPath), $rows)
$rows | Select-Object -Skip 1 | ForEach-Object { $_.Split("`t")[0] } | Group-Object | ForEach-Object { "$($_.Name) $($_.Count)" }
