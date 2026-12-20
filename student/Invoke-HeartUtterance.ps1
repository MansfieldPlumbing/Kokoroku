#requires -Version 7.7
# Prepare just the host K/M/S records for one selected Heart row. The phone
# checks the style digest before submitting the request on its resident handle.
param(
    [Parameter(Mandatory)][string[]] $Text,
    # The frontend package with scales.bin. With -Composition, the two files from Build-Kokoroku.ps1 are used instead.
    [Parameter(Mandatory)][string] $HeartDirectory,
    [Parameter(Mandatory)][string] $CpuPackage,
    [ValidatePattern('^[A-Za-z]*$')][string] $Composition,
    # Passages in Text are then said as one document this many times, overlapped and not.
    [ValidateRange(0, 100)][int] $Document,
    [ValidateRange(1, 6)][int] $Workers = 1,
    [string] $ScalesPath = "$HeartDirectory/scales.bin",
    [Parameter(Mandatory)][string] $GeneratorAssembly,
    [string] $PackingPath,
    [Parameter(Mandatory)][string] $OutputDirectory,
    [Parameter(Mandatory)][string] $Adb,
    [ValidateRange(2,121)][int] $Runs = 3
)
$ErrorActionPreference = 'Stop'
if (@($Text).Where({ !$_.Trim() -or $_ -match '[\r\n]' }).Count -or ($Text.Count -gt 1 -and !$Document)) { throw 'Expected one utterance' }
$dest = (New-Item -ItemType Directory -Path $OutputDirectory).FullName
. "$PSScriptRoot/../Kokoroku.ps1"
if (!$PackingPath) {
    $PackingPath = "$dest/packing.json"
    & {
        . "$PSScriptRoot/../Invoke-HexagonDevelopment.ps1"
        . "$PSScriptRoot/../src/jobs/Kokoro.Generator60x16Run.ps1"
        $job = New-KokoroGenerator60x16RunSteps -Frames 56521 -BatchTiles 4 -HvxThreads 4 -AdaInMode Constants -Tail -Front -Whole -Source -Schedule Backward -SpanTiles 120 -SeededNoise -WeightPlanes 1 -ResidentSourceChannels @(128,256) -AsyncWeights -HostCoefficients -VectorPackets -PowerVotes @('HvxPower','CoreMax','HmxPower')
        $job.Layout.ConstantPacking | ConvertTo-Json -Depth 6 | Set-Content $PackingPath
    }
}
$packing = Get-Content -LiteralPath $PackingPath -Raw | ConvertFrom-Json
if ($packing.MomentSites.Count -ne 48 -or $packing.HostCoefficientsOffset -ne 1593344 -or
    $packing.KmBytes -ne 110592 -or $packing.ConstantsTableOffset -ne 1445888) { throw 'Unexpected generator layout' }
$generator = [Reflection.Assembly]::LoadFrom((Resolve-Path $GeneratorAssembly).Path).GetType('Kokoroku.Generator',$true)
$stream = $generator.GetMethod('OpenTables').Invoke($null,$null)
try {
    $tables = [byte[]]::new($stream.Length)
    $stream.ReadExactly($tables,0,$tables.Length)
} finally { $stream.Dispose() }
if ([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($tables)) -cne
    '0CECC381D7F0FC692CA958C4AC890FD2B32F0DA699A34EF2BA8898B0785985A5') { throw 'Unknown generator tables' }
$layout = [pscustomobject]@{ ConstantPacking=$packing }
$check = ConvertTo-KokoroGeneratorStageCoefficients $tables $layout
$original = [byte[]]::new($packing.KmBytes)
[Buffer]::BlockCopy($tables,$packing.HostCoefficientsOffset,$original,0,$original.Length)
if (![Linq.Enumerable]::SequenceEqual[byte]($check,$original)) { throw 'Base coefficient parity failed' }
$cpu = [Reflection.Assembly]::Load([IO.File]::ReadAllBytes((Resolve-Path $CpuPackage).Path))
$checkpoint = @{ Tensors=@{} }
foreach ($name in $cpu.GetManifestResourceNames()) { $checkpoint.Tensors[($name -creplace '\.br$','')] = $true }
function Read-OfflineWeight([string] $Name) {
    $bytes = Read-HeartResource $cpu $Name
    $offset = 4*(1+[BitConverter]::ToInt32($bytes,0))
    $values = [float[]]::new(($bytes.Length-$offset)/4)
    [Buffer]::BlockCopy($bytes,$offset,$values,0,$bytes.Length-$offset)
    return ,$values
}
$system = $Composition ? (Open-Kokoroku (Resolve-Path "$HeartDirectory/Kokoroku.ps1").Path '' $Composition) : $null
$payloads = foreach ($Passage in $Text) {
if ($Composition) {
    $made = Invoke-KokorokuStages $system $Passage
    if ($made.F0.Length -gt 942) { throw "The generator takes 942 ticks and this is $($made.F0.Length)." }
    $style = $made.Style; Write-Host "Ticks=$($made.F0.Length) Seconds=$($made.F0.Length / 80.0)"
} else {
$heart = [Reflection.Assembly]::Load([IO.File]::ReadAllBytes((Resolve-Path "$HeartDirectory/Kokoroku.dll").Path))
$front = Open-StudentPronunciation $heart
$phones = $front.Pronounce.Invoke($Passage)
$n = $phones.KokoroPhones.Length
if (!$phones.Complete -or $n -lt 1 -or $n -gt 510) { throw 'FAIL_PHONEMIZER' }
$style = [float[]]::new(128)
[Array]::Copy($front.Styles,128*($n-1),$style,0,128)
}
$styleBytes = [byte[]]::new(512)
[Buffer]::BlockCopy($style,0,$styleBytes,0,512)
Set-OfflineGeneratorStyle $tables $packing.MomentSites $style
$kms = ConvertTo-KokoroGeneratorStageCoefficients $tables $layout
# One row is the generator's own, so a document may hold a passage that changes nothing.
if (!$Document -and [Linq.Enumerable]::SequenceEqual[byte]($kms,$original)) { throw 'Style failed to change coefficients' }
$payload = [byte[]]::new(32+$kms.Length)
[Security.Cryptography.SHA256]::HashData($styleBytes).CopyTo($payload,0)
$kms.CopyTo($payload,32)
, $payload
}
[IO.File]::WriteAllBytes("$dest/heart-style.bin",[byte[]]@(@($payloads).ForEach({ $_ })))
[IO.File]::WriteAllText("$dest/heart.txt",($Text -join "`n"))
Copy-Item -LiteralPath "$HeartDirectory/Kokoroku.dll",$ScalesPath -Destination $dest
if ($Composition) { Copy-Item -LiteralPath "$HeartDirectory/Kokoroku.ps1" -Destination $dest }
Get-FileHash -LiteralPath $CpuPackage,$GeneratorAssembly,$PackingPath,"$dest/heart-style.bin","$dest/heart.txt","$dest/Kokoroku.dll","$dest/scales.bin" | Export-Csv "$dest/inputs.csv"
& "$PSScriptRoot/../tools/Invoke-GeneratorTailProbe.ps1" -EmissionDirectory $dest -FixtureDirectory $dest -GeneratorAssembly (Resolve-Path $GeneratorAssembly).Path -StudentHeart -HeartStyle -SharedWorkspace -ResidentPayloads -CapturePcm -Composition $Composition -Document $Document -Workers $Workers -Runs $Runs -Adb $Adb | Tee-Object -FilePath "$dest/phone.log"
$log = Get-Content "$dest/phone.log" -Raw
if (!$log.Contains('Passed=True') -or !$log.Contains('StartupRestored=True') -or
    !$log.Contains('HeartStyleSHA256=') -or !$log.Contains('XRunCount=0')) { throw 'Incomplete Heart playback' }
$pcm = [IO.File]::ReadAllBytes((Get-Item "$dest/device-pcm-*.bin").FullName)
$wav = [IO.BinaryWriter]::new([IO.File]::Open("$dest/Heart.wav",'CreateNew'))
try {
    $wav.Write([Text.Encoding]::ASCII.GetBytes('RIFF'))
    $wav.Write([int](36+$pcm.Length))
    $wav.Write([Text.Encoding]::ASCII.GetBytes('WAVEfmt '))
    $wav.Write(16)
    $wav.Write([short]1)
    $wav.Write([short]1)
    $wav.Write(24000)
    $wav.Write(48000)
    $wav.Write([short]2)
    $wav.Write([short]16)
    $wav.Write([Text.Encoding]::ASCII.GetBytes('data'))
    $wav.Write([int]$pcm.Length)
    $wav.Write($pcm)
} finally { $wav.Dispose() }
Get-FileHash "$dest/Heart.wav"
