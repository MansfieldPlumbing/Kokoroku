#requires -Version 7.7
<#
.SYNOPSIS
The learned reading rules and the marks, in the whole front end. Learned in one run, used in this one.
#>
param([Parameter(Mandatory)][string] $Package, [Parameter(Mandatory)][string] $KernelPath)
$ErrorActionPreference = 'Stop'; [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false); $script:failed = 0
function Assert-Case([string] $Name, [bool] $Pass, [string] $Seen = '') { if (!$Pass) { $script:failed++ }; "$($Pass ? 'PASS' : 'FAIL') $Name$($Seen ? ": $Seen" : '')" }
$type = [Reflection.Assembly]::LoadFrom((Resolve-Path -LiteralPath $KernelPath).Path).GetType('StudentLearner', $true); $lines = [IO.File]::ReadAllLines("$PSScriptRoot/reading-rules.txt")
$one = $type::new(); $count = $one.Load($lines); $two = $type::new(); $null = $two.Load($one.Write())
$sample = [string[]]@('chemist', 'neelix', 'tricorder', 'blorptastic', 'glimmerax', 'quillfeather', 'mizzenbright'); Assert-Case "$count rules, written and read again, read the same" (($one.ReadAll($sample) -join ' ') -ceq ($two.ReadAll($sample) -join ' '))
Assert-Case 'a rule can say why' ($one.Why('chemist').Count -eq 7)
Assert-Case 'a rule that is not understood changes nothing' ($one.Propose('x | origin=Greek => z').StartsWith('NotUnderstood') -and ($one.Write() -join "`n") -ceq ($two.Write() -join "`n"))
. "$PSScriptRoot/../Kokoroku.ps1"
$system = Open-Kokoroku "$PSScriptRoot/../Kokoroku.ps1" (Resolve-Path "$(Split-Path $Package)/../..").Path 'Preferred'; $front = Open-KokorokuPronunciation $system 'Objects'
$rows = @(
    , @('nested quotation', "He said $([char]0x201C)it is $([char]0x2018)fine$([char]0x2019) now.$([char]0x201D)", 'Quote')
    , @('letters left out', "$([char]0x2019)Tis the voice.", 'Elision')
    , @('possessive', "The girls$([char]0x2019) room was red.", 'Possessive')
    , @('brackets', '[later editions] continued here.', 'Aside')
    , @('shouting', 'GET OUT of here!', 'Emphasis')
)
foreach ($row in $rows) { $r = $front.Pronounce.Invoke($row[1]); Assert-Case "$($row[0]) is spoken and remembered" ($r.Complete -and $r.Marks.Kind -ccontains $row[2] -and $r.Written -ceq $row[1]) $r.KokoroPhones }
$r = $front.Pronounce.Invoke('GET OUT of here!'); Assert-Case 'emphasis is kept although no generator uses it' (!$r.Marks[0].Used -and $r.Marks[0].Written -ceq 'GET')
foreach ($pair in ("At five o'clock.", "o'clock"), ("B'Elanna left.", "B'Elanna"), ("O'Brien left.", "O'Brien")) { $t = @($front.Pronounce.Invoke($pair[0]).Tokens.Where({ $_.Word -ceq $pair[1] }))[0]; Assert-Case "$($pair[1]) is not spelled out" ($t.PronunciationSource -ceq 'Apostrophe') $t.Pron }
foreach ($pair in ('The toys broke.', 'toys', 'tˈYz'), ('The airlock shut.', 'airlock', 'ˈɛɹlɑk'), ('The houses burned.', 'houses', 'hˈWzɪz')) { $t = @($front.Pronounce.Invoke($pair[0]).Tokens.Where({ $_.Word -ceq $pair[1] }))[0]; Assert-Case "$($pair[1]) keeps the sound laws" ($t.Pron -cin $pair[2], $pair[2].Replace('zɪz', 'sɪz')) $t.Pron }
$r = $system.Voices['Heart'].Analyze("Wait$([char]0x2014)a casual vision$([char]0x2026)"); Assert-Case 'a dash, a trailing off and the sound in vision are spoken, not refused' ($r.Phones.Contains('ʒ') -and $r.Phones.Contains(',') -and $r.Phones.EndsWith('.')) $r.Phones
$r = $front.Pronounce.Invoke('The glimmerax slept.'); $t = @($r.Tokens.Where({ $_.Word -ceq 'glimmerax' }))[0]; Assert-Case 'a word nobody listed is read by rule, with its reasons' ($t.PronunciationSource -ceq 'Rules' -and @($r.WordParts)[0].Why.Count -eq 9) $t.Pron
if ($script:failed) { "$($script:failed) failed"; exit 1 }
