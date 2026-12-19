#requires -Version 7.7
param(
    [Parameter(Mandatory)][string] $Provenance,
    [Parameter(Mandatory)][string] $Destination
)
$ErrorActionPreference='Stop'
$Provenance=(Resolve-Path -LiteralPath $Provenance).Path
$source=Join-Path $Provenance 'driver.ps1'
if ((Get-FileHash -LiteralPath $source).Hash -cne '5DF96F16D24C38A03AFFE6E0DA9AD69062D51D6E930A3FFA044C97BBCF1261AE') {
    throw 'Expected the accepted Heart driver source.'
}
$compiler=Join-Path $Provenance 'lowering'
foreach ($line in Get-Content -LiteralPath "$compiler/verified-source.tsv" | Select-Object -Skip 1) {
    $fields=$line.Split([char]9)
    if ($fields[1] -cne '1afabe056235a570da29e268824784557d4f6cdd' -or
        (Get-FileHash -LiteralPath (Join-Path $compiler $fields[0])).Hash -cne $fields[2]) { throw 'Compiler input identity mismatch.' }
}
$authored=Get-Content -LiteralPath "$PSScriptRoot/../phonemizer/Invoke-EnglishPhonemizer.ps1" -Raw
$baseline=[IO.File]::ReadAllText($source)
$anchor='        if([CorePolish]::IsAcronym($text)){$t.Resolve([CorePolish]::Spell($text));$t.PronunciationSource=''Acronym'';return}'
$next='        if(-not $t.IsUnresolved()){return}'
$pattern='(?m)^'+[regex]::Escape($anchor)+'\r?\n(?<rule>        # Musical bass.*?\r?\n)'+[regex]::Escape($next)
$rule=[regex]::Match($authored,$pattern,[Text.RegularExpressions.RegexOptions]::Singleline)
if (!$rule.Success) { throw 'Cannot find the authored contextual rule.' }
$basePattern='(?m)^'+[regex]::Escape($anchor)+'(?<newline>\r?\n)'+[regex]::Escape($next)
$matches=[regex]::Matches($baseline,$basePattern)
if ($matches.Count -ne 1) { throw 'Expected one resolution boundary in the accepted driver.' }
$match=$matches[0]
$nl=$match.Groups['newline'].Value
$patched=$baseline.Substring(0,$match.Index)+$anchor+$nl+$rule.Groups['rule'].Value.ReplaceLineEndings($nl)+$next+$baseline.Substring($match.Index+$match.Length)
if (Test-Path -LiteralPath $Destination) { throw 'Choose a fresh candidate directory.' }
$out=[IO.Directory]::CreateDirectory($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Destination)).FullName
$inputPath="$out/driver.ps1"
$dll="$out/Phonemizer.dll"
[IO.File]::WriteAllText($inputPath,$patched)
Import-Module "$compiler/src/Dev.MansfieldPlumbing.PowerShell.Lowering.psd1" -Force
$null=Export-LoweredAssembly -SourcePath $inputPath -ClassName CoreDriver -OutputPath $dll -Deterministic
Test-LoweredAssembly -AssemblyPath $dll
Get-FileHash -LiteralPath $source,$inputPath,$dll | Export-Csv "$out/identities.csv"
