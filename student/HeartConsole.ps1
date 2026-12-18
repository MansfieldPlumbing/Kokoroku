#requires -Version 7.7
param(
    [string] $Text,
    [switch] $NoPlayback,
    [switch] $PreviewProcess
)
$ErrorActionPreference = 'Stop'
if (!$PreviewProcess) {
    # Keep the renderer's module state, types and loaded assemblies in a dedicated process.
    $arguments = @('-NoProfile', '-File', $PSCommandPath, '-PreviewProcess')
    if ($NoPlayback) { $arguments += '-NoPlayback' }
    if ($Text) { $arguments += @('-Text', $Text) }
    & (Join-Path $PSHOME 'pwsh.exe') @arguments
    if ($LASTEXITCODE) { throw "Heart preview exited with code $LASTEXITCODE" }
    return
}
# PREVIEW_DECLARATIONS
$packagePath = Join-Path $PSScriptRoot 'Kokoroku.dll'
$packageBytes = [IO.File]::ReadAllBytes($packagePath)
if ([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($packageBytes)) -cne 'PREVIEW_SHA256') {
    throw 'Kokoroku.dll does not match this preview.'
}
$package = [Reflection.Assembly]::Load($packageBytes)
$packageBytes = $null
$previewText = $Text
$previewSilent = $NoPlayback
$previewKernel = [Reflection.Assembly]::Load((Read-HeartResource $package 'StudentProsody.dll')).GetType('StudentAcousticField', $true)
$previewModel = Open-StudentHeart $package
$previewFrontend = Open-StudentPronunciation $package
$assembly = [Reflection.Assembly]::Load((Read-HeartResource $package 'Kokoro.OfflineRender.dll'))
$Mode = 'Library'
$Threads = 4
$Convolution = 'Direct'
$ConvolutionTileFrames = 1024
$Seed = 17
$profile = [Collections.Generic.List[object]]::new()
$convolutionCache = [Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
$adaInCache = [Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
$generatorBlockCache = [Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
$weightCache = [Collections.Generic.Dictionary[string,float[]]]::new([StringComparer]::Ordinal)
$checkpoint = @{ Tensors = @{} }
foreach ($key in $package.GetManifestResourceNames()) {
    if (!$key.StartsWith('decoder.module.generator.', [StringComparison]::Ordinal)) { continue }
    if ($key.EndsWith('.br')) { $key = $key.Substring(0, $key.Length - 3) }
    $reader = [IO.BinaryReader]::new((Open-HeartStream $package $key))
    try {
        $shape = [int[]]::new($reader.ReadInt32())
        $count = 1
        for ($axis = 0; $axis -lt $shape.Length; $axis++) {
            $shape[$axis] = $reader.ReadInt32()
            $count *= $shape[$axis]
        }
        $values = Read-StudentVector $reader.ReadBytes(4 * $count)
        if ($values.Length -ne $count -or $reader.BaseStream.Position -ne $reader.BaseStream.Length) {
            throw "Invalid tensor $key"
        }
        $checkpoint.Tensors[$key] = @{ Shape = $shape }
        $weightCache.Add($key, $values)
    } finally { $reader.Dispose() }
}
function Read-OfflineWeight([string] $Name) {
    if (!$weightCache.ContainsKey($Name)) { throw "Missing weight $Name" }
    return ,$weightCache[$Name]
}
# PREVIEW_BINDINGS
$output = [IO.Directory]::CreateDirectory((Join-Path $PSScriptRoot 'audio')).FullName

function Invoke-HeartPreview([string] $Sentence) {
    $profile.Clear()
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $prediction = ConvertTo-StudentHeartInput $previewKernel $previewModel $previewFrontend $Sentence
    $frontMs = $timer.Elapsed.TotalMilliseconds
    $samples = $prediction.F0.Length * 300
    $random = New-OfflineDraws $samples
    $audio = Invoke-OfflineGenerator $prediction.Field $prediction.Style $prediction.F0 $random.Uniform $random.Harmonic $random.Extra
    $timer.Stop()
    if ($audio.Length -ne $samples) { throw 'Unexpected sample count' }
    $peak = 0.0
    foreach ($sample in $audio) {
        if (![float]::IsFinite($sample)) { throw 'Nonfinite sample' }
        $peak = [Math]::Max($peak, [double][Math]::Abs($sample))
    }
    if ($peak -lt 0.00001 -or $peak -gt 1) { throw "Invalid peak $peak" }
    $wave = Join-Path $output "$([guid]::NewGuid()).wav"
    Write-OfflineWave $wave $audio
    $seconds = $samples / 24000.0
    $elapsed = $timer.Elapsed.TotalMilliseconds
    Write-Host ('{0:N2} s audio   {1:N0} ms synthesis   {2:N2}x real time   RTF {3:N3}' -f
        $seconds, $elapsed, (1000 * $seconds / $elapsed), ($elapsed / (1000 * $seconds))) -ForegroundColor Cyan
    Write-Host ('Frontend {0:N0} ms   Generator + draws {1:N0} ms   Peak {2:N1} dBFS   {3} ticks' -f
        $frontMs, ($elapsed - $frontMs), (20 * [Math]::Log10($peak)), $prediction.F0.Length)
    Write-Host ('{0}   {1}/{2} contexts below threshold' -f $prediction.Status, $prediction.Unsupported.Count, $prediction.Durations.Length)
    Write-Host $wave -ForegroundColor DarkGray
    if ($previewSilent) { return }
    # SoundPlayer expects PCM. Preserve the float WAV for exact comparisons.
    $stream = [IO.MemoryStream]::new()
    $writer = [IO.BinaryWriter]::new($stream)
    try {
        $writer.Write([Text.Encoding]::ASCII.GetBytes('RIFF'))
        $writer.Write([int](36 + 2 * $samples))
        $writer.Write([Text.Encoding]::ASCII.GetBytes('WAVEfmt '))
        $writer.Write([int]16)
        $writer.Write([short]1)
        $writer.Write([short]1)
        $writer.Write([int]24000)
        $writer.Write([int]48000)
        $writer.Write([short]2)
        $writer.Write([short]16)
        $writer.Write([Text.Encoding]::ASCII.GetBytes('data'))
        $writer.Write([int](2 * $samples))
        foreach ($sample in $audio) { $writer.Write([short]($sample * 32767)) }
        $writer.Flush()
        $stream.Position = 0
        $player = [System.Media.SoundPlayer]::new($stream)
        try { $player.PlaySync() } finally { $player.Dispose() }
    } finally { $writer.Dispose() }
}

if ($previewText) {
    Invoke-HeartPreview $previewText
    return
}
Write-Host 'Heart  |  Procedural FP32  |  CPU  |  24 kHz' -ForegroundColor Cyan
Write-Host 'Type a sentence and press Enter. Use /exit to close.'
while ($true) {
    if ([Console]::IsInputRedirected) {
        $line = [Console]::ReadLine()
    } else {
        Write-Host 'Kokoro> ' -NoNewline -ForegroundColor Green
        $line = [Console]::ReadLine()
    }
    if ($null -eq $line -or $line.Trim() -eq '/exit') { break }
    if ([string]::IsNullOrWhiteSpace($line)) { continue }
    try { Invoke-HeartPreview $line } catch { Write-Warning $_.Exception.Message }
}
