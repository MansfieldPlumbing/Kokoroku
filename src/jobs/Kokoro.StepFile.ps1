# The steps of a build in a file, for the process that merges three of them. A step is a table of numbers, words, switches, lists of
# numbers and words, and tables of numbers. Whole numbers come back as Int32 where they fit, and as Int64 in lists and tables.
function ConvertTo-KokoroWhole($Value) {
    if ($Value -isnot [ValueType] -or $Value -is [bool] -or $Value -is [char] -or [long]$Value -ne $Value) { throw "A step holds a $($Value.GetType()), not a whole number." }; [long]$Value
}
function Write-KokoroSteps {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)]$Steps)
    $to = [IO.BinaryWriter]::new([IO.BufferedStream]::new([IO.File]::Create($Path), 1MB), [Text.UTF8Encoding]::new($false))
    try {
        $to.Write([int]0x4B535431); $to.Write([int]$Steps.Count)
        foreach ($step in $Steps) {
            $to.Write([int]$step.Count)
            foreach ($key in $step.Keys) {
                $v = $step[$key]; $to.Write([string]$key)
                # Numbers first: they are most of it. A cast that changes the value would be a broken build.
                if ($v -is [int] -or $v -is [long]) { $to.Write([byte]5); $to.Write([long]$v) }
                elseif ($null -eq $v) { $to.Write([byte]0) }
                elseif ($v -is [string]) { $to.Write([byte]1); $to.Write([string]$v) }
                elseif ($v -is [bool] -or $v -is [switch]) { $to.Write([byte]2); $to.Write([bool]$v) }
                elseif ($v -is [Collections.IDictionary]) { $to.Write([byte]3); $to.Write([int]$v.Count); foreach ($q in $v.Keys) { $to.Write([string]$q); $n = $v[$q]; if ($n -isnot [int] -and $n -isnot [long]) { $n = ConvertTo-KokoroWhole $n }; $to.Write([long]$n) } }
                elseif ($v -is [Collections.IEnumerable]) { $all = @($v); $to.Write([byte]4); $to.Write([int]$all.Count); foreach ($q in $all) { if ($q -is [string]) { $to.Write([byte]1); $to.Write([string]$q) } else { $to.Write([byte]5); if ($q -isnot [int] -and $q -isnot [long]) { $q = ConvertTo-KokoroWhole $q }; $to.Write([long]$q) } } }
                else { $to.Write([byte]5); $to.Write((ConvertTo-KokoroWhole $v)) }
            }
        }
    } finally { $to.Dispose() }
}
function Read-KokoroSteps {
    param([Parameter(Mandatory)][string]$Path)
    $from = [IO.BinaryReader]::new([IO.BufferedStream]::new([IO.File]::OpenRead($Path), 1MB), [Text.UTF8Encoding]::new($false)); $steps = [Collections.Generic.List[hashtable]]::new()
    try {
        if ($from.ReadInt32() -ne 0x4B535431) { throw "$Path holds no steps." }
        for ($left = $from.ReadInt32(); $left -gt 0; $left--) {
            $step = @{}
            for ($keys = $from.ReadInt32(); $keys -gt 0; $keys--) {
                $key = $from.ReadString()
                switch ($from.ReadByte()) {
                    0 { $step[$key] = $null }
                    1 { $step[$key] = $from.ReadString() }
                    2 { $step[$key] = $from.ReadBoolean() }
                    3 { $table = @{}; for ($n = $from.ReadInt32(); $n -gt 0; $n--) { $name = $from.ReadString(); $table[$name] = $from.ReadInt64() }; $step[$key] = $table }
                    4 { $list = [object[]]::new($from.ReadInt32()); for ($i = 0; $i -lt $list.Length; $i++) { $list[$i] = $from.ReadByte() -eq 1 ? $from.ReadString() : $from.ReadInt64() }; $step[$key] = $list }
                    5 { $n = $from.ReadInt64(); $step[$key] = $n -ge [int]::MinValue -and $n -le [int]::MaxValue ? [int]$n : $n }
                    default { throw "$Path is damaged." }
                }
            }
            $steps.Add($step)
        }
    } finally { $from.Dispose() }
    , $steps
}
