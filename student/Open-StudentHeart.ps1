function New-HeartGeneratorInput {
    # SM8550 resident ABI. Neutral biased halfwords, zero Q16 pitch padding,
    # then the noise seed and scale. PackHeart overwrites the valid ticks.
    $buffer = [byte[]]::new(1552128)
    $blank = [uint16[]]::new(491520)
    [Array]::Fill[uint16]($blank,32768)
    [Buffer]::BlockCopy($blank,0,$buffer,0,983040)
    [Buffer]::BlockCopy([int[]]@(1,5417),0,$buffer,986880,8)
    return ,$buffer
}

function Read-StudentVector([byte[]] $Bytes, [type] $Element = [float]) {
    if ($Bytes.Length % 4) { throw 'Partial element' }
    $values = [Array]::CreateInstance($Element, [int]($Bytes.Length / 4))
    [Buffer]::BlockCopy($Bytes, 0, $values, 0, $Bytes.Length)
    return ,$values
}

function Read-StudentProsodyTable([IO.Stream] $Stream, [int] $Width) {
    $reader = [IO.BinaryReader]::new($Stream)
    try {
        if ([Text.Encoding]::ASCII.GetString($reader.ReadBytes(4)) -cne 'FPR1') { throw 'Invalid FPR signature' }
        $count = $reader.ReadInt32()
        if ($count -lt 1 -or $count -gt 200000 -or $reader.ReadInt32() -ne $Width) { throw 'Invalid FPR dimensions' }
        $lookup = [Collections.Generic.Dictionary[string,int]]::new([StringComparer]::Ordinal)
        $weights = [float[]]::new(($count + 1) * $Width)
        $support = [int[]]::new($count + 1)
        for ($row = 0; $row -le $count; $row++) {
            if ($row) {
                $length = $reader.ReadInt32()
                if ($length -lt 1 -or $length -gt 512) { throw 'Invalid FPR key' }
                $lookup.Add([Text.Encoding]::UTF8.GetString($reader.ReadBytes($length)), $row)
            }
            for ($c = 0; $c -lt $Width; $c++) {
                $value = $reader.ReadSingle()
                if (![float]::IsFinite($value)) { throw 'Invalid FPR value' }
                $weights[$row * $Width + $c] = $value
            }
            if ($row) { $support[$row] = $reader.ReadInt32() }
        }
        if ($reader.BaseStream.Position -ne $reader.BaseStream.Length) { throw 'Trailing FPR bytes' }
        [pscustomobject]@{ Lookup = $lookup; Weights = $weights; Support = $support }
    } finally { $reader.Dispose() }
}

# Decode resource labels once. Group zero is the all-missing fallback.
function New-StudentIndex($Context, $Duration, $Motion) {
    $labels = [Collections.Generic.HashSet[string]]::new($Context.Keys, [StringComparer]::Ordinal)
    $labels.UnionWith($Duration.Lookup.Keys)
    foreach ($name in $Motion.Lookup.Keys) {
        $slash = $name.IndexOf('/')
        if ($slash -ge 0) { $null = $labels.Add($name.Substring($slash + 1)) }
    }
    $slots = @{bias=1; position=2; end=3; start=4; logextent=5}
    $offsets = @{-4=6; -3=8; -2=10; -1=12; 1=14; 2=16; 3=18; 4=20}
    $byId = [Collections.Generic.Dictionary[int,string]]::new()
    foreach ($name in $labels) {
        $parts = $name.Split(':')
        $a = $b = 0
        switch -CaseSensitive ($parts[0]) {
            'center' { $slot = 0; $b = 1 + [int]$parts[1] }
            'offset' { $slot = $offsets[[int]$parts[1]]; $b = 1 + [int]$parts[2] }
            'pair' {
                $slot = $offsets[[int]$parts[1]]
                if ($null -ne $slot) { $slot++ }
                $a = 1 + [int]$parts[2]
                $b = 1 + [int]$parts[3]
            }
            'triple' {
                $slot = 23 + [int]$parts[1]
                $a = 1 + [int]$parts[2]
                $b = 1 + [int]$parts[3]
            }
            default { $slot = $slots[$name] }
        }
        if ($null -eq $slot -or $slot -lt 0 -or $slot -gt 278 -or
            $a -lt 0 -or $a -gt 256 -or $b -lt 0 -or $b -gt 256) { throw "Invalid coordinate $name" }
        $byId.Add($slot * 66049 + $a * 257 + $b, $name)
    }
    [int[]] $keys = $byId.Keys
    [Array]::Sort($keys)
    $bindings = [int[]]::new(5 * ($keys.Length + 1))
    [Array]::Fill[int]($bindings, -1)
    $motionRows = $Motion.Lookup
    $durationRows = $Duration.Lookup
    $i = 5
    foreach ($id in $keys) {
        $name = $byId[$id]
        if ($Context.ContainsKey($name)) { $bindings[$i] = $Context[$name] }
        if ($durationRows.ContainsKey($name)) { $bindings[$i+1] = $durationRows[$name] }
        if ($motionRows.ContainsKey("token/$name")) { $bindings[$i+2] = $motionRows["token/$name"] }
        if ($name -cmatch '^(center:|pair:-?1:|triple:)') {
            if ($motionRows.ContainsKey("phase/$name")) { $bindings[$i+3] = $motionRows["phase/$name"] }
            if ($motionRows.ContainsKey("phase2/$name")) { $bindings[$i+4] = $motionRows["phase2/$name"] }
        }
        $i += 5
    }
    $fixed = [int[]]::new(8 + 256 * 16)
    [Array]::Fill[int]($fixed, -1)
    $i = 0
    foreach ($name in 'bias','phase','phase2','logdur','position','starttick','endtick','parity') {
        if ($motionRows.ContainsKey($name)) { $fixed[$i] = $motionRows[$name] }
        $i++
    }
    $prefixes = 'lag:-16','lag:-8','lag:-4','lag:-2','lag:-1','lag:0','lag:1','lag:2','lag:4','lag:8','lag:16',
        'dur:-1','dur:0','dur:1','elapsed','remaining'
    for ($center = 0; $center -lt 256; $center++) {
        foreach ($prefix in $prefixes) {
            $name = "${prefix}:$center"
            if ($motionRows.ContainsKey($name)) { $fixed[$i] = $motionRows[$name] }
            $i++
        }
    }
    [pscustomobject]@{ Keys = $keys; Bindings = $bindings; Fixed = $fixed }
}

function Open-HeartStream([Reflection.Assembly] $Package, [string] $Name) {
    $stream = $Package.GetManifestResourceStream($Name)
    if ($stream) { return $stream }
    $stream = $Package.GetManifestResourceStream("$Name.br")
    if (!$stream) { throw "Missing resource $Name" }
    $decoder = [IO.Compression.BrotliStream]::new($stream, [IO.Compression.CompressionMode]::Decompress)
    $plain = [IO.MemoryStream]::new()
    try { $decoder.CopyTo($plain) } finally { $decoder.Dispose() }
    $plain.Position = 0
    return $plain
}

function Open-StudentHeart([Reflection.Assembly] $Package) {
    $reader = [IO.BinaryReader]::new((Open-HeartStream $Package 'Context'))
    try {
        $reader.BaseStream.Position = 12
        $lookup = [Collections.Generic.Dictionary[string,int]]::new([StringComparer]::Ordinal)
        $coefficients = [float[]]::new(7605 * 1024)
        for ($row = 0; $row -le 7604; $row++) {
            if ($row) {
                $key = [Text.Encoding]::UTF8.GetString($reader.ReadBytes($reader.ReadInt32()))
                $lookup.Add($key, $row)
            }
            [Buffer]::BlockCopy($reader.ReadBytes(4096), 0, $coefficients, $row * 4096, 4096)
        }
    } finally { $reader.Dispose() }

    $reader = [IO.BinaryReader]::new((Open-HeartStream $Package 'Field'))
    try {
        $reader.BaseStream.Position = 16
        $mean = Read-StudentVector $reader.ReadBytes(10304)
        $scale = Read-StudentVector $reader.ReadBytes(10304)
        $bias = Read-StudentVector $reader.ReadBytes(2048)
        $indices = Read-StudentVector $reader.ReadBytes(262144) ([int])
        $weights = Read-StudentVector $reader.ReadBytes(262144)
    } finally { $reader.Dispose() }
    $duration = Read-StudentProsodyTable (Open-HeartStream $Package 'Duration') 1
    $motion = Read-StudentProsodyTable (Open-HeartStream $Package 'Motion') 2
    $calibration = $null
    if ($Package.GetManifestResourceNames() -ccontains 'HeartCalibration.f32') {
        $calibration = Read-StudentVector (Read-HeartResource $Package 'HeartCalibration.f32')
    }
    [pscustomobject]@{
        Calibration = $calibration
        Context = $lookup
        Coefficients = $coefficients
        Mean = $mean
        Scale = $scale
        Bias = $bias
        Indices = $indices
        Weights = $weights
        Duration = $duration
        Motion = $motion
        Index = New-StudentIndex $lookup $duration $motion
    }
}

function Read-HeartResource([Reflection.Assembly] $Package, [string] $Name) {
    $stream = Open-HeartStream $Package $Name
    try {
        $bytes = [byte[]]::new($stream.Length)
        $stream.ReadExactly($bytes, 0, $bytes.Length)
        return ,$bytes
    } finally { $stream.Dispose() }
}

function Open-StudentPronunciation([Reflection.Assembly] $Package) {
    $assembly = [Reflection.Assembly]::Load((Read-HeartResource $Package 'Phonemizer.dll'))
    $phonics = $assembly.GetType('CorePhonics', $true)
    $flags = [Reflection.BindingFlags]'Public,NonPublic,Static'
    if (!$phonics.GetField('Loaded', $flags).GetValue($null)) {
        $statistics = [Text.Encoding]::UTF8.GetString((Read-HeartResource $Package 'PhonicsStatistics.txt')).TrimStart([char]0xFEFF)
        $null = $phonics.GetMethod('LoadStatistics').Invoke($null, [object[]]@($statistics))
        if (!$phonics.GetField('Loaded', $flags).GetValue($null)) { throw 'Phonics statistics unavailable' }
    }
    [pscustomobject]@{
        Pronounce = $assembly.GetType('CoreDriver', $true).GetMethod('Run').CreateDelegate([Func[string,object]])
        Vocab = ([Text.Encoding]::UTF8.GetString((Read-HeartResource $Package 'config.json')) | ConvertFrom-Json -AsHashtable).vocab
        Styles = Read-StudentVector (Read-HeartResource $Package 'HeartStyle.bin')
    }
}

function ConvertTo-StudentHeartInput([type] $Kernel, $Model, $Frontend, [string] $Sentence, [long[]] $Timing) {
    if ($null -ne $Timing) { $stamp = [Diagnostics.Stopwatch]::GetTimestamp() }
    $pronunciation = $Frontend.Pronounce.Invoke($Sentence)
    if ($null -ne $Timing) { $Timing[0] += [Diagnostics.Stopwatch]::GetTimestamp() - $stamp }
    $phones = [string]$pronunciation.KokoroPhones
    if (!$pronunciation.Complete -or !$phones -or $phones.Length -gt 510) { throw 'FAIL_PHONEMIZER' }
    $tokens = [int[]]::new($phones.Length + 2)
    for ($i = 0; $i -lt $phones.Length; $i++) {
        $symbol = [string]$phones[$i]
        if (!$Frontend.Vocab.Contains($symbol)) { throw "FAIL_UNKNOWN_TOKEN $symbol" }
        $tokens[$i + 1] = $Frontend.Vocab[$symbol]
    }
    $result = Invoke-StudentHeart $Kernel $Model $tokens $Timing
    $style = [float[]]::new(128)
    [Array]::Copy($Frontend.Styles, 128 * ($phones.Length - 1), $style, 0, 128)
    $result | Add-Member -NotePropertyName Style -NotePropertyValue $style
    return $result
}

function Invoke-StudentHeart([type] $Kernel, $Model, [int[]] $Tokens, [long[]] $Timing) {
    if ($Tokens.Length -lt 2 -or $Tokens.Length -gt 512 -or $Tokens[0] -ne 0 -or $Tokens[-1] -ne 0) {
        throw 'Invalid padded tokens'
    }
    $count = $Tokens.Length
    $rows = [int[]]::new(23 * $count)
    $durationRows = [int[]]::new(23 * $count)
    $motionRows = [int[]]::new(8 + 85 * $count)
    $values = [double[]]::new(23 * $count)
    $factors = [float[]]::new(23 * $count)
    $unsupported = [int[]]::new($count)
    $index = $Model.Index
    if ($null -ne $Timing) { $stamp = [Diagnostics.Stopwatch]::GetTimestamp() }
    $weak = $Kernel::Resolve($Tokens, $index.Keys, $index.Bindings, $index.Fixed, $Model.Duration.Support,
        $rows, $durationRows, $motionRows, $values, $factors, $unsupported)
    if ($null -ne $Timing) { $Timing[1] += [Diagnostics.Stopwatch]::GetTimestamp() - $stamp }
    if ($weak -lt 0) {
        $i = -1 - $weak
        throw "FAIL_INSUFFICIENT_DATA at token $i (center $($Tokens[$i]))"
    }
    [Array]::Resize[int]([ref]$unsupported, $weak)
    if ($null -ne $Timing) { $stamp = [Diagnostics.Stopwatch]::GetTimestamp() }
    $durations = $Kernel::Duration($durationRows, $values, $Model.Duration.Weights)
    $curves = $Kernel::Motion($durations, $values, $motionRows, $Model.Motion.Weights)
    if ($null -ne $Timing) { $Timing[2] += [Diagnostics.Stopwatch]::GetTimestamp() - $stamp }
    if ($null -ne $Model.Calibration) { $Kernel::Calibrate($curves, $Model.Calibration) }

    $ticks = [int]($curves.Length / 2)
    $pitch = [float[]]::new($ticks)
    $noise = [float[]]::new($ticks)
    [Array]::Copy($curves, 0, $pitch, 0, $ticks)
    [Array]::Copy($curves, $ticks, $noise, 0, $ticks)
    if ($null -ne $Timing) { $stamp = [Diagnostics.Stopwatch]::GetTimestamp() }
    $context = $Kernel::Encode($rows, $factors, $Model.Coefficients)
    if ($null -ne $Timing) {
        $Timing[3] += [Diagnostics.Stopwatch]::GetTimestamp() - $stamp
        $stamp = [Diagnostics.Stopwatch]::GetTimestamp()
    }
    $field = $Kernel::Predict($Tokens, $durations, $context, $pitch, $noise, $Model.Mean, $Model.Scale,
        $Model.Bias, $Model.Indices, $Model.Weights)
    if ($null -ne $Timing) { $Timing[4] += [Diagnostics.Stopwatch]::GetTimestamp() - $stamp }
    [pscustomobject]@{
        Durations = $durations
        F0 = $pitch
        N = $noise
        Field = $field
        Status = $unsupported.Count ? 'PROVISIONAL_CONTEXT_BACKOFF' : 'PROVISIONAL_SUPPORTED'
        Unsupported = $unsupported
    }
}
