#requires -Version 7.7
using namespace System.Reflection
using namespace System.Reflection.Metadata
using namespace System.Reflection.Metadata.Ecma335
using namespace System.Reflection.PortableExecutable
using namespace System.Security.Cryptography

param(
    [Parameter(Mandatory)][string] $Baseline,
    [string] $CheckpointPath,
    [switch] $FrontendOnly,
    [Parameter(Mandatory)][string] $StudentAssembly,
    [Parameter(Mandatory)][string] $OutputDirectory,
    [string] $CalibrationPath,
    # Adds the timing candidate (HeartTiming.psd1) to the package. Without it the package is the shipping one.
    [string] $TimingAssembly,
    # Adds the pronunciation candidate (HeartReadings.psd1). Independent of the timing candidate.
    [switch] $PronunciationCandidate,
    # Adds the baseline voice's field kernel. The voice also needs the timing and pronunciation candidates.
    [string] $FieldAssembly,
    [switch] $Compress
)
$ErrorActionPreference = 'Stop'
$manifestPath = Join-Path $PSScriptRoot 'Heart.psd1'
$manifest = Import-PowerShellDataFile -LiteralPath $manifestPath
$text = [IO.File]::ReadAllText($manifestPath).ReplaceLineEndings("`n")
# Preserve the pre-release-metadata content ID for the already qualified packages.
$text = $text -creplace '(?ms)^    # BEGIN RELEASE METADATA \(excluded from the existing package content ID\)\n.*?^    # END RELEASE METADATA\n', ''

$studentBytes = [IO.File]::ReadAllBytes((Resolve-Path $StudentAssembly).Path)
$studentHash = [Convert]::ToHexString([SHA256]::HashData($studentBytes))
$variant = ''
if ($FrontendOnly) { $variant = 'FrontendOnly' }
elseif (!$CheckpointPath) { throw 'CPU packaging requires a checkpoint.' }
if ($CalibrationPath) {
    $calibration = [IO.File]::ReadAllBytes((Resolve-Path $CalibrationPath).Path)
    if ($calibration.Length -ne 1024) { throw 'Expected 256 FP32 calibration knots' }
    $variant += [Convert]::ToHexString([SHA256]::HashData($calibration))
}
if ($TimingAssembly) {
    $timingText = [IO.File]::ReadAllText("$PSScriptRoot/HeartTiming.psd1").ReplaceLineEndings("`n")
    $timingManifest = Import-PowerShellDataFile -LiteralPath "$PSScriptRoot/HeartTiming.psd1"
    $timingKernel = [IO.File]::ReadAllBytes((Resolve-Path $TimingAssembly).Path)
    $variant += $timingText + [Convert]::ToHexString([SHA256]::HashData($timingKernel))
}
if ($PronunciationCandidate) {
    $readings = [IO.File]::ReadAllBytes("$PSScriptRoot/pronunciation/readings.tsv")
    if ([Convert]::ToHexString([SHA256]::HashData($readings)) -cne (Import-PowerShellDataFile -LiteralPath "$PSScriptRoot/HeartReadings.psd1").SHA256) { throw 'SHA-256 mismatch for HeartReadings' }
    $variant += 'HeartReadings' + [Convert]::ToHexString([SHA256]::HashData($readings))
}
if ($FieldAssembly) {
    if (!$TimingAssembly -or !$PronunciationCandidate) { throw 'The baseline voice needs the timing and pronunciation candidates.' }
    $fieldKernel = [IO.File]::ReadAllBytes((Resolve-Path $FieldAssembly).Path)
    $variant += 'StudentFieldSplit' + [Convert]::ToHexString([SHA256]::HashData($fieldKernel))
}
if ($Compress) { $variant += 'BrotliOptimal' }
$manifestBytes = [Text.Encoding]::UTF8.GetBytes($text + $studentHash + $variant)
$identity = [BlobContentId]::FromHash([SHA256]::HashData($manifestBytes))
$name = 'Kokoroku'
$metadata = [MetadataBuilder]::new()
$resources = [BlobBuilder]::new()
$nilString = [StringHandle]::new()
$nilGuid = [GuidHandle]::new()
$nilEntity = [EntityHandle]::new()
$null = $metadata.AddModule(0, $metadata.GetOrAddString("$name.dll"), $metadata.GetOrAddGuid($identity.Guid), $nilGuid, $nilGuid)
$null = $metadata.AddAssembly($metadata.GetOrAddString($name), [Version]'1.0.0.0', $nilString,
    [BlobHandle]::new(), [AssemblyFlags]0, [AssemblyHashAlgorithm]::Sha256)
$null = $metadata.AddTypeDefinition([TypeAttributes]::NotPublic, $nilString, $metadata.GetOrAddString('<Module>'),
    $nilEntity, [MetadataTokens]::FieldDefinitionHandle(1), [MetadataTokens]::MethodDefinitionHandle(1))

function Add-PerceptResource([string] $ResourceName, [byte[]] $Bytes) {
    if ($Compress -and $Bytes.Length -ge 4096 -and $ResourceName -cnotin 'StudentProsody.dll', 'StudentTiming.dll', 'StudentFieldSplit.dll') {
        $memory = [IO.MemoryStream]::new()
        $encoder = [IO.Compression.BrotliStream]::new($memory, [IO.Compression.CompressionLevel]::Optimal, $true)
        try { $encoder.Write($Bytes, 0, $Bytes.Length) } finally { $encoder.Dispose() }
        if ($memory.Length -lt $Bytes.Length) {
            $ResourceName += '.br'
            $Bytes = $memory.ToArray()
        }
        $memory.Dispose()
    }
    $resources.Align(8)
    $null = $metadata.AddManifestResource([ManifestResourceAttributes]::Public,
        $metadata.GetOrAddString($ResourceName), $nilEntity, [uint32]$resources.Count)
    $resources.WriteInt32($Bytes.Length)
    $resources.WriteBytes($Bytes)
}

Add-PerceptResource 'StudentProsody.dll' $studentBytes
if ($CalibrationPath) { Add-PerceptResource 'HeartCalibration.f32' $calibration }
if ($PronunciationCandidate) { Add-PerceptResource 'HeartReadings.tsv' $readings }
if ($FieldAssembly) { Add-PerceptResource 'StudentFieldSplit.dll' $fieldKernel }
if ($TimingAssembly) {
    Add-PerceptResource 'StudentTiming.dll' $timingKernel
    foreach ($table in $timingManifest.Tables) {
        $bytes = [IO.File]::ReadAllBytes("$PSScriptRoot/$($table.Path)")
        if ([Convert]::ToHexString([SHA256]::HashData($bytes)) -cne $table.SHA256) { throw "SHA-256 mismatch for $($table.Name)" }
        Add-PerceptResource $table.Name $bytes
    }
}
$prior = Join-Path $Baseline 'Native-Prosody/prior'
$indexed = Join-Path $prior 'indexed/Kokoroku-Heart-Indexed'
$files = [ordered]@{
    'Phonemizer.dll' = "$indexed/Phonemizer.dll"
    'HeartStyle.bin' = "$indexed/faculty/HeartStyle.bin"
    'PhonicsStatistics.txt' = "$indexed/faculty/PhonicsStatistics.txt"
    'config.json' = "$prior/config.json"
    'Kokoro.OfflineRender.dll' = "$prior/renderer/Kokoro.OfflineRender.dll"
}
if ($FrontendOnly) { $files.Remove('Kokoro.OfflineRender.dll') }
foreach ($key in $files.Keys) {
    $bytes = [IO.File]::ReadAllBytes((Resolve-Path $files[$key]).Path)
    if ([Convert]::ToHexString([SHA256]::HashData($bytes)) -cne $manifest.Assets[$key]) { throw "Unexpected $key" }
    Add-PerceptResource $key $bytes
}

if (!$FrontendOnly) {
# Store only generator tensors. Each resource begins with rank and dimensions as little-endian Int32.
$checkpointFile = (Resolve-Path $CheckpointPath).Path
if ((Get-FileHash $checkpointFile).Hash -cne $manifest.Generator.SHA256) { throw 'Checkpoint mismatch' }
$module = Import-Module "$PSScriptRoot/../../src/runspace/Torch.Checkpoint.psm1" -PassThru
$reader = $module.Invoke({ [pscustomobject]@{ Read = $read; Bytes = $bytes } })[0]
$checkpoint = & $reader.Read $checkpointFile
$elements = 0
$tensors = 0
foreach ($tensor in $checkpoint.Tensors.Values) {
    if (!$tensor.Name.StartsWith($manifest.Generator.Prefix, [StringComparison]::Ordinal)) { continue }
    if ($tensor.DType -cne 'float32') { throw "Unexpected type for $($tensor.Name)" }
    $stride = 1L
    for ($axis = $tensor.Shape.Length - 1; $axis -ge 0; $axis--) {
        if ($tensor.Stride[$axis] -ne $stride) { throw "Noncontiguous tensor $($tensor.Name)" }
        $stride *= $tensor.Shape[$axis]
    }
    $data = & $reader.Bytes $checkpoint $tensor.Name
    if ($data.Length -ne 4 * $stride) { throw "Tensor extent mismatch for $($tensor.Name)" }
    $header = [int[]](@($tensor.Shape.Length) + $tensor.Shape)
    $offset = $header.Length * 4
    $payload = [byte[]]::new($offset + $data.Length)
    [Buffer]::BlockCopy($header, 0, $payload, 0, $offset)
    [Buffer]::BlockCopy($data, 0, $payload, $offset, $data.Length)
    Add-PerceptResource $tensor.Name $payload
    $elements += $stride
    $tensors++
}
if ($tensors -ne $manifest.Generator.Tensors -or $elements -ne $manifest.Generator.Elements) {
    throw 'Incomplete generator'
}
}
foreach ($table in $manifest.Tables) {
    $bytes = [IO.File]::ReadAllBytes((Resolve-Path -LiteralPath (Join-Path $Baseline $table.Path)).Path)
    if ([Convert]::ToHexString([SHA256]::HashData($bytes)) -cne $table.SHA256) {
        throw "SHA-256 mismatch for $($table.Name)"
    }
    if ([Text.Encoding]::ASCII.GetString($bytes, 0, 4) -cne $table.Format) { throw "Invalid format for $($table.Name)" }
    for ($i = 0; $i -lt $table.Shape.Count; $i++) {
        if ([BitConverter]::ToInt32($bytes, 4 + 4 * $i) -ne $table.Shape[$i]) { throw "Invalid shape for $($table.Name)" }
    }
    Add-PerceptResource $table.Name $bytes
}

# The manifest pins every payload. Its content ID also fixes the PE timestamp.
$builder = [ManagedPEBuilder]::new([PEHeaderBuilder]::CreateLibraryHeader(), [MetadataRootBuilder]::new($metadata),
    [BlobBuilder]::new(), $null, $resources, $null, $null, 0, [MethodDefinitionHandle]::new(), [CorFlags]::ILOnly,
    [Func[Collections.Generic.IEnumerable[Blob],BlobContentId]]{ $identity })
$image = [BlobBuilder]::new()
$null = $builder.Serialize($image)
$directory = [IO.Directory]::CreateDirectory($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory))
$destination = Join-Path $directory.FullName "$name.dll"
$temporary = Join-Path $directory.FullName ([IO.Path]::GetRandomFileName())
try {
    [IO.File]::WriteAllBytes($temporary, $image.ToArray())
    [IO.File]::Move($temporary, $destination)
    Get-FileHash -LiteralPath $destination -Algorithm SHA256
} finally {
    [IO.File]::Delete($temporary)
}
