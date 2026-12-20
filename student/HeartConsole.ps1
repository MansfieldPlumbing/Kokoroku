#requires -Version 7.7
param(
    [string] $Text,
    [switch] $NoPlayback,
    [switch] $PreviewProcess,
    [string] $VoicePack
)
$ErrorActionPreference = 'Stop'
if (!$PreviewProcess) {
    # Keep the renderer's module state, types and loaded assemblies in a dedicated process.
    $arguments = @('-NoProfile', '-File', $PSCommandPath, '-PreviewProcess')
    if ($NoPlayback) { $arguments += '-NoPlayback' }
    if ($Text) { $arguments += @('-Text', $Text) }
    if ($VoicePack) { $arguments += @('-VoicePack', $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($VoicePack)) }
    & (Join-Path $PSHOME 'pwsh.exe') @arguments
    if ($LASTEXITCODE) { throw "Heart preview exited with code $LASTEXITCODE" }
    return
}
# PREVIEW_DECLARATIONS
$externalVoiceNotice = 'External acoustic style active. Pronunciation, timing, pitch, signed N, and the acoustic field use the Heart Student.'
$voiceStyle = $null
if ($VoicePack) {
    $voiceStyle = Read-KokoroVoicePack $VoicePack
    Write-Warning $externalVoiceNotice
}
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

# PREVIEW_OPERATION

if ($previewText) {
    Invoke-HeartPreview $previewText $voiceStyle
    return
}
Write-Host 'Heart  |  Procedural FP32  |  CPU  |  24 kHz' -ForegroundColor Cyan
Write-Host 'Type a sentence and press Enter. Use /exit to close.'
Write-Host 'Use /voice <path> for external acoustic style and /voice to restore Heart.'
while ($true) {
    if ([Console]::IsInputRedirected) {
        $line = [Console]::ReadLine()
    } else {
        Write-Host 'Kokoro> ' -NoNewline -ForegroundColor Green
        $line = [Console]::ReadLine()
    }
    if ($null -eq $line -or $line.Trim() -eq '/exit') { break }
    if ([string]::IsNullOrWhiteSpace($line)) { continue }
    try {
        $command = $line.Trim()
        if ($command -eq '/voice') {
            $voiceStyle = $null
            Write-Host 'Heart voice active.'
            continue
        }
        if ($command.StartsWith('/voice ', [StringComparison]::OrdinalIgnoreCase)) {
            $voiceStyle = Read-KokoroVoicePack ($command.Substring(7).Trim())
            Write-Warning $externalVoiceNotice
            continue
        }
        Invoke-HeartPreview $line $voiceStyle
    } catch { Write-Warning $_.Exception.Message }
}
