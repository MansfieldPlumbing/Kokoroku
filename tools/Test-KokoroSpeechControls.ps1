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
    $student = $fields.Obj[0]
    if ($student.N -cne 'Student') { throw 'Missing Student controls' }
    $arrays = $student.MS.Obj
    if (($arrays[0].N,$arrays[1].N,$arrays[2].N -join ',') -cne 'Durations,F0,N') { throw 'Unexpected control order' }
    Test-Performance $fields.S.InnerText $arrays[0].LST.I32 $arrays[1].LST.Sg $arrays[2].LST.Sg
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
