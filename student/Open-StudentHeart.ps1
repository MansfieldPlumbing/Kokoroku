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

function Open-StudentHeart([Reflection.Assembly] $Package) {
    $reader = [IO.BinaryReader]::new($Package.GetManifestResourceStream('Context'))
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

    $reader = [IO.BinaryReader]::new($Package.GetManifestResourceStream('Field'))
    try {
        $reader.BaseStream.Position = 16
        $mean = Read-StudentVector $reader.ReadBytes(10304)
        $scale = Read-StudentVector $reader.ReadBytes(10304)
        $bias = Read-StudentVector $reader.ReadBytes(2048)
        $indices = Read-StudentVector $reader.ReadBytes(262144) ([int])
        $weights = Read-StudentVector $reader.ReadBytes(262144)
    } finally { $reader.Dispose() }
    [pscustomobject]@{
        Context = $lookup
        Coefficients = $coefficients
        Mean = $mean
        Scale = $scale
        Bias = $bias
        Indices = $indices
        Weights = $weights
        Duration = Read-StudentProsodyTable ($Package.GetManifestResourceStream('Duration')) 1
        Motion = Read-StudentProsodyTable ($Package.GetManifestResourceStream('Motion')) 2
    }
}

function Read-HeartResource([Reflection.Assembly] $Package, [string] $Name) {
    $stream = $Package.GetManifestResourceStream($Name)
    if (!$stream) { throw "Missing resource $Name" }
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

function ConvertTo-StudentHeartInput([type] $Kernel, $Model, $Frontend, [string] $Sentence) {
    $pronunciation = $Frontend.Pronounce.Invoke($Sentence)
    $phones = [string]$pronunciation.KokoroPhones
    if (!$pronunciation.Complete -or !$phones -or $phones.Length -gt 510) { throw 'FAIL_PHONEMIZER' }
    $tokens = [int[]]::new($phones.Length + 2)
    for ($i = 0; $i -lt $phones.Length; $i++) {
        $symbol = [string]$phones[$i]
        if (!$Frontend.Vocab.Contains($symbol)) { throw "FAIL_UNKNOWN_TOKEN $symbol" }
        $tokens[$i + 1] = $Frontend.Vocab[$symbol]
    }
    $result = Invoke-StudentHeart $Kernel $Model $tokens
    $style = [float[]]::new(128)
    [Array]::Copy($Frontend.Styles, 128 * ($phones.Length - 1), $style, 0, 128)
    $result | Add-Member -NotePropertyName Style -NotePropertyValue $style
    return $result
}

function Invoke-StudentHeart([type] $Kernel, $Model, [int[]] $Tokens) {
    if ($Tokens.Length -lt 2 -or $Tokens.Length -gt 512 -or $Tokens[0] -ne 0 -or $Tokens[-1] -ne 0) {
        throw 'Invalid padded tokens'
    }
    $rows = [Collections.Generic.List[int]]::new()
    $durationRows = [Collections.Generic.List[int]]::new()
    $motionRows = [Collections.Generic.List[int]]::new()
    $factors = [Collections.Generic.List[double]]::new()
    $motion = $Model.Motion.Lookup
    $duration = $Model.Duration.Lookup
    $unsupported = [Collections.Generic.List[int]]::new()
    function Add-MotionRow([string] $Key) {
        $motionRows.Add($motion.ContainsKey($Key) ? $motion[$Key] : -1)
    }
    function Add-StudentCoordinate([string] $Key, [double] $Factor) {
        $rows.Add($Model.Context.ContainsKey($Key) ? $Model.Context[$Key] : -1)
        $durationRows.Add($duration.ContainsKey($Key) ? $duration[$Key] : -1)
        $factors.Add($Factor)
        Add-MotionRow "token/$Key"
        if ($Key -cmatch '^(center:|pair:-?1:|triple:)') {
            Add-MotionRow "phase/$Key"
            Add-MotionRow "phase2/$Key"
        } else {
            $motionRows.Add(-1)
            $motionRows.Add(-1)
        }
    }
    foreach ($key in 'bias','phase','phase2','logdur','position','starttick','endtick','parity') {
        Add-MotionRow $key
    }
    $count = $tokens.Length
    for ($i = 0; $i -lt $count; $i++) {
        $center = $tokens[$i]
        Add-StudentCoordinate "center:$center" 2
        Add-StudentCoordinate bias 1
        Add-StudentCoordinate position ($i / ($count - 1))
        Add-StudentCoordinate end (1.0 / ($count - $i))
        Add-StudentCoordinate start (1.0 / ($i + 1))
        Add-StudentCoordinate logextent ([Math]::Log(1.0 + $count) / 5)
        foreach ($offset in -4,-3,-2,-1,1,2,3,4) {
            $position = $i + $offset
            $other = $position -ge 0 -and $position -lt $count ? $tokens[$position] : -1
            $factor = 1.0 / [Math]::Sqrt([Math]::Abs($offset))
            Add-StudentCoordinate "offset:${offset}:$other" $factor
            Add-StudentCoordinate "pair:${offset}:${center}:$other" $factor
        }
        $left = $i -gt 0 ? $tokens[$i - 1] : -1
        $right = $i + 1 -lt $count ? $tokens[$i + 1] : -1
        Add-StudentCoordinate "triple:${left}:${center}:$right" 1
        $centerRow = $durationRows[$i * 23]
        if ($centerRow -lt 0 -or $Model.Duration.Support[$centerRow] -lt 3) {
            throw "FAIL_INSUFFICIENT_DATA at token $i (center $center)"
        }
        $tripleRow = $durationRows[$i * 23 + 22]
        if ($tripleRow -lt 0 -or $Model.Duration.Support[$tripleRow] -lt 3) { $unsupported.Add($i) }
        foreach ($lag in -16,-8,-4,-2,-1,0,1,2,4,8,16) { Add-MotionRow "lag:${lag}:$center" }
        foreach ($lag in -1,0,1) { Add-MotionRow "dur:${lag}:$center" }
        Add-MotionRow "elapsed:$center"
        Add-MotionRow "remaining:$center"
    }
    $values = $factors.ToArray()
    $durations = $Kernel::Duration($durationRows.ToArray(), $values, $Model.Duration.Weights)
    $curves = $Kernel::Motion($durations, $values, $motionRows.ToArray(), $Model.Motion.Weights)
    $ticks = [int]($curves.Length / 2)
    $pitch = [float[]]::new($ticks)
    $noise = [float[]]::new($ticks)
    [Array]::Copy($curves, 0, $pitch, 0, $ticks)
    [Array]::Copy($curves, $ticks, $noise, 0, $ticks)
    $context = $Kernel::Encode($rows.ToArray(), [float[]]$values, $Model.Coefficients)
    $field = $Kernel::Predict($Tokens, $durations, $context, $pitch, $noise, $Model.Mean, $Model.Scale,
        $Model.Bias, $Model.Indices, $Model.Weights)
    [pscustomobject]@{
        Durations = $durations
        F0 = $pitch
        N = $noise
        Field = $field
        Status = $unsupported.Count ? 'PROVISIONAL_CONTEXT_BACKOFF' : 'PROVISIONAL_SUPPORTED'
        Unsupported = $unsupported.ToArray()
    }
}
