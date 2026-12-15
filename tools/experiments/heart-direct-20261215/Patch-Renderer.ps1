param([string]$Source,[string]$Destination)
$ErrorActionPreference='Stop'
$txt=[IO.File]::ReadAllText($Source)
$begin=$txt.IndexOf('$modelPath = Join-Path $InputRepository', [StringComparison]::Ordinal)
$end=$txt.IndexOf('$weightCache = ', $begin, [StringComparison]::Ordinal)
if($begin -lt 0 -or $end -lt 0){throw 'Source mismatch'}
$replacement=@'
if ($Mode -cne 'Library') { throw 'Generator-only entry supports Library mode only.' }
. "$PSScriptRoot/GeneratorBank.ps1"
$checkpoint = Open-GeneratorBank (Join-Path $InputRepository 'Generator.bin') 'FE3C7EB0CE696CCFD3AFB333388C81AAC53E8F2C518ACA3B9C343A64E46E484C'
'@ + "`n"
$txt=$txt.Substring(0,$begin)+$replacement+$txt.Substring($end)
$old='$raw = & $reader.Bytes $checkpoint $Name; $values = [float[]]::new($tensor.Count)'
$new='$raw = Read-GeneratorBankBytes $checkpoint $Name; $values = [float[]]::new($tensor.Count)'
if(!$txt.Contains($old)){throw 'Reader call missing'}
$txt=$txt.Replace($old,$new)
[IO.File]::WriteAllText($Destination,$txt)
