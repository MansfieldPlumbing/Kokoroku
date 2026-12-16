#requires -Version 7.7
$ErrorActionPreference='Stop';$root=Split-Path $PSScriptRoot -Parent
$assembly=Join-Path $root 'Phonemizer.dll'
if((Get-FileHash $assembly).Hash -cne '0E42E746E5B076874CFD2BB1D79DC1BE694633901B39D12C8D393B46AFA6781B'){throw 'Phonemizer pin mismatch'}
$t=[Reflection.Assembly]::LoadFrom($assembly).GetType('CorePhonics',$true)
$sw=[Diagnostics.Stopwatch]::StartNew();$stats=[string]$t.GetMethod('ExportStatistics').Invoke($null,$null);if(!$stats.Length){throw 'Empty statistics'}
$path=Join-Path $root 'faculty/PhonicsStatistics.txt';[IO.File]::WriteAllText($path,$stats,[Text.UTF8Encoding]::new($false));"Exported $($stats.Length) chars in $($sw.Elapsed.TotalSeconds) seconds";Get-FileHash $path
