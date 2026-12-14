#requires -Version 7.4
# Host/phone pack compatibility. Optional archived Student controls are read as
# inert XML scalars only. This test never activates Student or loads a renderer.
param([string[]]$Evidence = @())
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'Kokoro.ProsodyBank.psm1')

function Test-Performance([string]$Phones,[int[]]$Durations,[float[]]$F0,[float[]]$N) {
    $controls = Get-KokoroSpeechArguments $Phones $Phones $Durations $F0 $N
    $wire = @{Prosody='Prepared';SuppliedPhonemes=$Phones;Controls=$controls} | ConvertTo-Json -Depth 3
    $pack = $wire | ConvertFrom-Json -AsHashtable
    Assert-KokoroControlArrays $pack.Controls
    $actual = Get-KokoroSpeechArguments $Phones $pack.SuppliedPhonemes $pack.Controls.SuppliedDurations $pack.Controls.SuppliedF0 $pack.Controls.SuppliedN
    foreach ($key in $controls.Keys) {
        $source = $controls[$key]; $target = $actual[$key]
        if ($source.GetType() -ne $target.GetType() -or $source.Length -ne $target.Length) { throw "$key shape changed" }
        for ($i=0; $i -lt [Buffer]::ByteLength($source); $i++) {
            if ([Buffer]::GetByte($source,$i) -ne [Buffer]::GetByte($target,$i)) { throw "$key byte $i changed" }
        }
    }
    "Matched $($Durations.Length) tokens, $($F0.Length) ticks"
}

Test-Performance 'æ' @(1,2,1) @(0,0,201.125,202.5,203.1,204,0,0) @(0,1,2,3,4,3,2,1)
foreach ($path in $Evidence) {
    $doc = [xml](Get-Content -LiteralPath $path -Raw)
    $fields = $doc.Objs.Obj.MS
    $student = $fields.SelectSingleNode("*[@N='Student']").MS
    $phones = $fields.SelectSingleNode("*[@N='Phonemes']").InnerText
    Test-Performance $phones ($student.SelectSingleNode("*[@N='Durations']").LST.I32) ($student.SelectSingleNode("*[@N='F0']").LST.Sg) ($student.SelectSingleNode("*[@N='N']").LST.Sg)
}
foreach ($case in 'pronunciation','duration','pitch length','N length','pitch finite','N finite','overflow') {
    $phones='a'; $d=@(1,1,1); $pitch=[float[]]::new(6); $n=[float[]]::new(6)
    switch ($case) {
        'pronunciation' { $phones='A' }
        'duration' { $d=@(0,1,2) }
        'pitch length' { $pitch=[float[]]::new(5) }
        'N length' { $n=[float[]]::new(5) }
        'pitch finite' { $pitch[3]=[float]::NaN }
        'N finite' { $n[1]=[float]::PositiveInfinity }
        'overflow' { $d=@([int]::MaxValue,1,3) }
    }
    try { $null=Get-KokoroSpeechArguments 'a' $phones $d $pitch $n }
    catch { "Rejected $case"; continue }
    throw "Accepted $case"
}

Assert-KokoroPreparedAudio 7244 7244 6 $true ([double]::PositiveInfinity) 0
Assert-KokoroPreparedAudio 7244 7244 6 $false 57.47 55
foreach ($case in 'truncated WAV','wrong duration','missing tolerance','low SNR','undefined SNR') {
    $bytes=7244; $ticks=6; $limit=55; $snr=57.47
    switch ($case) {
        'truncated WAV' { $bytes=7240 }
        'wrong duration' { $ticks=5 }
        'missing tolerance' { $limit=0 }
        'low SNR' { $snr=54.99 }
        'undefined SNR' { $snr=[double]::NaN }
    }
    try { Assert-KokoroPreparedAudio 7244 $bytes $ticks $false $snr $limit }
    catch { "Rejected $case"; continue }
    throw "Accepted $case"
}

foreach ($case in 'fraction','boolean','string','scalar','null pitch','missing N','nested') {
    $data = '{"SuppliedDurations":[1,1,1],"SuppliedF0":[0,0,1,1,0,0],"SuppliedN":[0,0,1,1,0,0]}' | ConvertFrom-Json -AsHashtable
    switch ($case) {
        'fraction' { $data.SuppliedDurations[0]=1.4 }
        'boolean' { $data.SuppliedDurations[0]=$true }
        'string' { $data.SuppliedDurations[0]='1' }
        'scalar' { $data.SuppliedDurations=3 }
        'null pitch' { $data.SuppliedF0[0]=$null }
        'missing N' { $data.Remove('SuppliedN') }
        'nested' { $data.SuppliedN[0]=@(1,2) }
    }
    try { Assert-KokoroControlArrays $data }
    catch { "Rejected $case"; continue }
    throw "Accepted $case"
}
$rows = @(@{Run=0;Ticks=6;PcmSHA256='AB'*32},@{Run=1;Ticks=6;PcmSHA256='AB'*32})
Assert-KokoroSpeechRuns $rows 2 6
foreach ($case in 'missing run','duplicate run','wrong ticks','changed PCM','invalid digest') {
    $pair = @($rows[0].Clone(),$rows[1].Clone())
    switch ($case) {
        'missing run' { $pair=@($pair[0]) }
        'duplicate run' { $pair[1].Run=0 }
        'wrong ticks' { $pair[1].Ticks=8 }
        'changed PCM' { $pair[1].PcmSHA256='CD'*32 }
        'invalid digest' { $pair[0].PcmSHA256=$pair[1].PcmSHA256='ZZ'*32 }
    }
    try { Assert-KokoroSpeechRuns $pair 2 6 }
    catch { "Rejected $case"; continue }
    throw "Accepted $case"
}
