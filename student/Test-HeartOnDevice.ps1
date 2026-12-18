#requires -Version 7.7
<#
.SYNOPSIS
Exercise the 942-frame Heart regression from text on the SM8550.
.DESCRIPTION
Use the uncalibrated PSC Student assembly and the resident section-hmx-group-loop
generator. The Android host plays the verified batch once and restores startup.
No desktop predictions or activation file are sent. This is a fixed-extent
parity test. Shorter speech needs padding and explicit PCM trimming.
#>
param(
    [Parameter(Mandatory)][string] $Baseline,
    [Parameter(Mandatory)][string] $StudentAssembly,
    [Parameter(Mandatory)][string] $GeneratorAssembly,
    [Parameter(Mandatory)][string] $ScaleFixture,
    [Parameter(Mandatory)][string] $Adb,
    [Parameter(Mandatory)][string] $OutputDirectory,
    [ValidateRange(2,121)][int] $Runs = 8
)
$ErrorActionPreference = 'Stop'
$expectedInput = 'F618B5462753AB702B7507ED54EF999EA322E5ED4AE3C5A1DC96F6EA0BFAF18A'
$expectedPcm = '5D236669C2B6464CAD6726E308588C1FE060C020BAD386617B574B4652B8CAE5'
$scales = [double[]](Get-Content -LiteralPath $ScaleFixture -Raw | ConvertFrom-Json).DecoderScales
if ($scales.Length -ne 512) { throw 'Expected 512 decoder scales' }
$bytes = [byte[]]::new(4096)
[Buffer]::BlockCopy($scales,0,$bytes,0,4096)
if ([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)) -cne
    '3461183C298395DD3F128026DEE3DFC8CAA2ECBF69C83EB499D095BB604DB611') { throw 'Scale mismatch' }
$dest = (New-Item -ItemType Directory -Path $OutputDirectory).FullName
& "$PSScriptRoot/percepts/Build-HeartPercepts.ps1" -Baseline $Baseline -StudentAssembly $StudentAssembly -OutputDirectory $dest -FrontendOnly -Compress
& "$PSScriptRoot/Test-StudentAcousticField.ps1" -PackagePath "$dest/Kokoroku.dll" -Baseline $Baseline
[IO.File]::WriteAllBytes("$dest/scales.bin",$bytes)
$sentences = @('Big data makes amortization possible.','The little bird flew home.',
    'what is your name','hello',"arm's are heavy",'Big data makes amortization possible.')
[IO.File]::WriteAllLines("$dest/heart.txt",[string[]]$sentences)
Get-FileHash -LiteralPath $StudentAssembly,$GeneratorAssembly,"$dest/heart.txt","$dest/scales.bin" |
    Export-Csv "$dest/inputs.csv"
$probe = @{
    EmissionDirectory = $dest
    FixtureDirectory = $dest
    GeneratorAssembly = (Resolve-Path -LiteralPath $GeneratorAssembly).Path
    ResidentPayloads = $true
    SharedWorkspace = $true
    CapturePcm = $true
    StudentHeart = $true
    Runs = $Runs
    Adb = (Resolve-Path -LiteralPath $Adb).Path
    ExpectedPcmSHA256 = $expectedPcm
}
& "$PSScriptRoot/../tools/Invoke-GeneratorTailProbe.ps1" @probe | Tee-Object -FilePath "$dest/phone.log"
$log = Get-Content "$dest/phone.log" -Raw
$measurements = [regex]::Matches($log,'(?m)^HeartRun=(\d+) .*?TotalMs=([\d.]+) .*?InputSHA256=([A-F0-9]+)')
if ($measurements.Count -ne $Runs -or !$log.Contains('Passed=True') -or !$log.Contains('StartupRestored=True')) {
    throw 'Incomplete Heart receipt'
}
$warm = for ($i = 0; $i -lt $Runs; $i++) {
    $groups = $measurements[$i].Groups
    if ([int]$groups[1].Value -ne $i -or $groups[3].Value -cne $expectedInput) { throw "Input mismatch on run $i" }
    if ($i) { [double]::Parse($groups[2].Value,[Globalization.CultureInfo]::InvariantCulture) }
}
$sorted = @($warm | Sort-Object)
$median = ($sorted[($Runs-2) -shr 1] + $sorted[($Runs-1) -shr 1]) / 2
[pscustomobject]@{ WarmRuns=$Runs-1; MedianTextToPcmMs=$median; AudioSeconds=11.775; Speed=11775/$median }
