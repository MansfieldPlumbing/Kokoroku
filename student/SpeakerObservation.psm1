using module ./StudentTeacherObservation.psm1

function Get-SpeakerDigest([byte[]] $Bytes) {
    [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($Bytes))
}

function ConvertTo-SpeakerBytes($Value) {
    return ,([Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $Value -Compress -Depth 24)))
}

function Write-SpeakerAtomic([string] $Path, [byte[]] $Bytes) {
    $temp = "$Path.partial"
    $stream = [IO.File]::Open($temp, [IO.FileMode]::Create, [IO.FileAccess]::Write, [IO.FileShare]::None)
    try {
        $stream.Write($Bytes)
        $stream.Flush($true)
    } finally { $stream.Dispose() }
    [IO.File]::Move($temp, $Path)
}

function Publish-SpeakerMetadata([string] $Root, [string] $Index, $Value) {
    $bytes = ConvertTo-SpeakerBytes $Value
    $hash = Get-SpeakerDigest $bytes
    $path = Join-Path $Root "metadata/$hash.json"
    if (![IO.File]::Exists($path)) { Write-SpeakerAtomic $path $bytes }
    if ((Get-FileHash -LiteralPath $path).Hash -cne $hash) { throw "Corrupt metadata $hash." }
    Write-SpeakerAtomic $Index ([Text.Encoding]::ASCII.GetBytes($hash))
    $hash
}

function Read-SpeakerMetadata([string] $Root, [string] $Index) {
    $hash = [IO.File]::ReadAllText($Index)
    if ($hash -cnotmatch '^[0-9A-F]{64}$') { throw "Invalid metadata pointer $Index." }
    $bytes = [IO.File]::ReadAllBytes((Join-Path $Root "metadata/$hash.json"))
    if ((Get-SpeakerDigest $bytes) -cne $hash) { throw "Corrupt metadata $hash." }
    [pscustomobject]@{ SHA256 = $hash; Value = [Text.Encoding]::UTF8.GetString($bytes) | ConvertFrom-Json -AsHashtable }
}

function Add-SpeakerTensor([string] $Root, $State, [string] $Stage, [string] $Axes, [int] $Extent, [Array] $Values, [bool] $Retain = $true) {
    $code = switch ($Values.GetType()) {
        ([float[]]) { 1 }
        ([double[]]) { 2 }
        ([int[]]) { 3 }
        default { throw "Unsupported CLR array for $Stage." }
    }
    if ($Extent -le 0 -or !$Values.Length -or $Values.Length % $Extent) { throw "Invalid geometry for $Stage." }
    $length = [Buffer]::ByteLength($Values)
    if ($Values.Length -gt 16000000 -or $length -gt 64MB) { throw "Tensor byte or element limit exceeded for $Stage." }
    $bytes = [byte[]]::new($length)
    [Buffer]::BlockCopy($Values, 0, $bytes, 0, $bytes.Length)
    $hash = Get-SpeakerDigest $bytes
    $entry = [ordered]@{ Stage=$Stage; Axes=$Axes; Extent=$Extent; Count=$Values.Length; TypeCode=$code; SHA256=$hash; Retained=$Retain }
    if (!$State.Tensors.TryAdd($Stage, $entry)) { throw "Duplicate stock stage $Stage." }
    if (!$Retain) { return }
    $State.Raw += $bytes.Length
    $path = Join-Path $Root "stock-activation-buffers/$hash.gz"
    if ([IO.File]::Exists($path)) {
        if ($State.Verified.Add($hash)) { $null = Read-SpeakerTensor $Root $entry }
        return
    }
    $temp = "$path.partial"
    $stream = [IO.File]::Open($temp, [IO.FileMode]::Create, [IO.FileAccess]::Write, [IO.FileShare]::None)
    try {
        $zip = [IO.Compression.GZipStream]::new($stream, [IO.Compression.CompressionLevel]::Fastest, $true)
        try { $zip.Write($bytes) } finally { $zip.Dispose() }
        $stream.Flush($true)
    } finally { $stream.Dispose() }
    $length = [IO.FileInfo]::new($temp).Length
    if ($State.Stored + $length -gt $State.Cap) { throw 'Speaker evidence store reached its byte cap.' }
    [IO.File]::Move($temp, $path)
    $State.Stored += $length
    $null = $State.Verified.Add($hash)
}

function Read-SpeakerTensor([string] $Root, $Tensor) {
    if ($Tensor.SHA256 -cnotmatch '^[0-9A-F]{64}$' -or $Tensor.Extent -lt 1 -or
        $Tensor.Count -lt 1 -or $Tensor.Count -gt 16000000 -or $Tensor.Count % $Tensor.Extent -or $Tensor.TypeCode -notin 1,2,3) {
        throw "Invalid stock tensor descriptor $($Tensor.Stage)."
    }
    if (!$Tensor.Retained) { throw "Stage $($Tensor.Stage) has a digest only." }
    $activation = [StudentStockActivation]@{
        Stage=$Tensor.Stage; Axes=$Tensor.Axes; Extent=$Tensor.Extent; Count=$Tensor.Count
        TypeCode=$Tensor.TypeCode; Checksum=$Tensor.SHA256
        Path=(Join-Path $Root "stock-activation-buffers/$($Tensor.SHA256).gz")
    }
    return ,($activation.Read())
}

function Open-SpeakerObservation([string] $Root, [string] $Id) {
    if ($Id -cnotmatch '^[0-9A-F]{64}$') { throw 'Invalid observation ID.' }
    $item = Read-SpeakerMetadata $Root (Join-Path $Root "records/$Id.ref")
    $record = $item.Value
    if ($record.Schema -cne 'Kokoroku.SpeakerObservation/1' -or
        (Get-SpeakerDigest (ConvertTo-SpeakerBytes $record.Request)) -cne $Id) {
        throw "Observation identity mismatch $Id."
    }
    $stages = [Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    foreach ($tensor in $record.Tensors) { $stages.Add($tensor.Stage, $tensor) }
    [pscustomobject]@{ Id=$Id; SHA256=$item.SHA256; Request=$record.Request; Tensors=$stages }
}

Export-ModuleMember -Function Get-SpeakerDigest, ConvertTo-SpeakerBytes, Publish-SpeakerMetadata, Read-SpeakerMetadata, Add-SpeakerTensor, Read-SpeakerTensor, Open-SpeakerObservation
