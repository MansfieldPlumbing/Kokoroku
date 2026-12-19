#requires -Version 7.7
param(
    [Parameter(Mandatory)][string] $Baseline,
    [Parameter(Mandatory)][string] $Candidate,
    [Parameter(Mandatory)][string] $Destination
)
$ErrorActionPreference='Stop'
. "$PSScriptRoot/../Kokoroku.ps1"
if (Test-Path -LiteralPath $Destination) { throw 'Choose a fresh evidence directory.' }
$out=[IO.Directory]::CreateDirectory($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Destination)).FullName
$p=[Reflection.Assembly]::LoadFile((Resolve-Path "$Baseline/Kokoroku.dll").Path)
$q=[Reflection.Assembly]::LoadFile((Resolve-Path "$Candidate/Kokoroku.dll").Path)
[string[]]$oldNames=@($p.GetManifestResourceNames() | Sort-Object -CaseSensitive)
[string[]]$newNames=@($q.GetManifestResourceNames() | Sort-Object -CaseSensitive)
if (![Linq.Enumerable]::SequenceEqual[string]($oldNames,$newNames)) { throw 'Resource inventory changed.' }
$changes=@(foreach ($name in $oldNames) {
    $old=$p.GetManifestResourceStream($name); $new=$q.GetManifestResourceStream($name)
    try {
        $a=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($old))
        $b=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($new))
        if ($a -cne $b) { [pscustomobject]@{Resource=$name; Before=$a; After=$b} }
    } finally { $old.Dispose(); $new.Dispose() }
})
if ($changes.Count -ne 1 -or $changes[0].Resource -cne 'Phonemizer.dll') { throw 'Expected one changed resource.' }
$changes | Export-Csv "$out/resources.csv"
$oldFront=Open-StudentPronunciation $p
$newFront=Open-StudentPronunciation $q
$cases=[ordered]@{
    'He played bass in the band.'=$true
    'She plays bass.'=$true
    'The bass guitar is loud.'=$true
    'A bass swam past the boat.'=$false
    'They played. Bass swam past us.'=$false
    'The bass was large.'=$false
}
$rows=foreach ($line in $cases.Keys) {
    $a=$oldFront.Pronounce.Invoke($line); $b=$newFront.Pronounce.Invoke($line)
    $bass=@($b.Tokens | Where-Object Word -EQ 'bass')
    if (!$a.Complete -or !$b.Complete -or $bass.Count -ne 1) { throw "Missing target token in $line" }
    $expect=if ($cases[$line]) {'bˈAs'} else {'bˈæs'}
    $expectedPhones=if ($cases[$line]) {$a.KokoroPhones.Replace('bˈæs','bˈAs')} else {$a.KokoroPhones}
    if ($bass[0].Pron -cne $expect -or $b.KokoroPhones -cne $expectedPhones) { throw "Unexpected pronunciation for '$line' ($($b.KokoroPhones), expected $expectedPhones)." }
    [pscustomobject]@{Text=$line; Before=$a.KokoroPhones; After=$b.KokoroPhones; Bass=$bass[0].Pron; Source=$bass[0].PronunciationSource}
}
$rows | Export-Csv "$out/phones.csv"

function Measure-HeartPronunciationWave([string] $Directory, [string] $Text, [string] $Name) {
    $result=@(& "$Directory/Kokoroku.ps1" -Text $Text -NoPlayback 6>&1)
    $paths=@($result | ForEach-Object {if ("$_" -match '(?i)[A-Z]:[\\/].+\.wav$') {$Matches[0]}})
    if ($paths.Count -ne 1) { throw "Missing launcher WAV for $Name." }
    Copy-Item -LiteralPath $paths[0] -Destination "$out/$Name.wav"
    return (Get-FileHash -LiteralPath "$out/$Name.wav").Hash
}
# Keep new renders outside the accepted package directory.
$baselineStage=[IO.Directory]::CreateDirectory("$out/baseline").FullName
Copy-Item -LiteralPath "$Baseline/Kokoroku.ps1","$Baseline/Kokoroku.dll" -Destination $baselineStage
$text='He played bass in the band.'
$before=Measure-HeartPronunciationWave $baselineStage $text 'before'
$after=Measure-HeartPronunciationWave $Candidate $text 'after'
if ($before -ceq $after) { throw 'Corrected phone did not reach launcher PCM.' }
$pins=[ordered]@{
    'The blue kettle whistled twice before breakfast.'='CE6451590D08EDDE452E20D1327445E9CF12A05EB852E3BF507D1CD5BA635892'
    'Can the quokka borrow my umbrella?'='F9C28D0AEFB13C32325211C1632392AB90CE3C239185915674CAE5D66A6CA648'
}
$id=0
foreach ($line in $pins.Keys) {
    $hash=Measure-HeartPronunciationWave $Candidate $line "heart-$id"
    if ($hash -cne $pins[$line]) { throw "Accepted Heart waveform changed for $line" }
    "PASS $hash $line"
    $id++
}
"PASS musical and fish readings, one changed resource, distinct candidate PCM, and both accepted Heart WAV hashes."
Get-FileHash -LiteralPath "$out/before.wav","$out/after.wav","$out/heart-0.wav","$out/heart-1.wav" | Export-Csv "$out/waves.csv"
