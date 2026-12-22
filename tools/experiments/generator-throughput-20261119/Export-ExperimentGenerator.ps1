#requires -Version 7.4
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Checkout,
    [Parameter(Mandatory)][string]$OutputDirectory,
    [switch]$ResidentPayloads,
    [switch]$ProfileTiming,
    [switch]$ValidPcmSpans,
    [switch]$DocumentStream,
    # The section-branch-brigade variant's schedule (its checkout must carry that patch).
    [switch]$Brigade,
    # The section-one-pass-planes variant (its checkout must carry that patch).
    [switch]$OnePass,
    # The section-constant-group variant (its checkout must carry that patch). It also needs folded tables:
    # Convert-KokoroFoldedTables on the fixture's tables.bin, with the folded-tables.json written here.
    [switch]$FoldGroups,
    # The section-tall-blocks variant (its checkout must carry that patch). Needs -OnePass; that patch also carries -Brigade.
    [switch]$TallBlocks,
    # The section-continuous-fill variant (its checkout must carry that patch). It loads PacketIssue.dll from the checkout's
    # root: PSC's IssueForm, IssueOperation, PacketIssue and IssueReplay, compiled by PSC at 50cda93 or later.
    [switch]$ContinuousFill,
    # The section-matrix-thread variant: the hands claim ready tiles and a fifth thread runs HMX (its checkout must carry that
    # patch, which also holds -ContinuousFill, -TallBlocks, -OnePass and -Brigade). Use it with -SpinLimitMs.
    [switch]$MatrixThread,
    # Give up a lockstep wait after this long, instead of never (0).
    [ValidateRange(0,60000)][int]$SpinLimitMs = 0
)
$ErrorActionPreference = 'Stop'
if ($DocumentStream -and (!$ResidentPayloads -or !$ValidPcmSpans)) { throw 'Document stream requires resident payloads and valid PCM spans.' }
if (Test-Path -LiteralPath $OutputDirectory) { throw 'Choose a new emission directory.' }
$destination = (New-Item -ItemType Directory -Path $OutputDirectory).FullName
. (Join-Path $Checkout 'Invoke-HexagonDevelopment.ps1')
. (Join-Path $Checkout 'src/jobs/Kokoro.Generator60x16Run.ps1')
$options = @{
    Frames = 56521
    BatchTiles = 4
    HvxThreads = 4
    AdaInMode = 'Constants'
    Tail = $true
    Front = $true
    Whole = $true
    Source = $true
    Schedule = 'Backward'
    SpanTiles = 120
    SeededNoise = $true
    WeightPlanes = 1
    ResidentSourceChannels = @(128,256)
    AsyncWeights = $true
    HostCoefficients = $true
    VectorPackets = $true
    PowerVotes = @('HvxPower','CoreMax','HmxPower')
}
if ($Brigade) { $options.Brigade = $true }
if ($OnePass) { $options.OnePass = $true }
if ($FoldGroups) { $options.FoldGroups = $true }
if ($TallBlocks) { $options.TallBlocks = $true }
if ($ContinuousFill) { $options.ContinuousFill = $true }
if ($MatrixThread) { $options.MatrixThread = $true }
if ($SpinLimitMs) { $options.SpinLimitMs = $SpinLimitMs }
if ($ValidPcmSpans) { $options.ValidPcmSpans = $true }
if ($DocumentStream) { $options.DocumentStream = $true }
if ($ProfileTiming) { $options.PmuEvents = @(0,0,0,0,0,0,0,0) }
$job = New-KokoroGenerator60x16RunSteps @options
$steps = $job.Steps
if ($ResidentPayloads) {
    . (Join-Path $Checkout 'src/jobs/Kokoro.ResidentPayload.ps1')
    $steps = Add-KokoroResidentPayloadEntry -Steps $steps -Layout $job.Layout -DocumentStream:$DocumentStream
}
$definition = @{
    Steps = $steps
    Symbol = 'kokoro_generator_tail_skel_handle_invoke'
    Soname = 'libkokoro_generator_tail_skel.so'
}
$null = Invoke-HexagonEmission -Kernel Definition -Definition $definition -OutputDirectory $destination
$layout = [pscustomobject]$job.Layout | Select-Object PcmOffset,Tiles,OutputBytes,Samples,InputBytes,@{Name='Speech';Expression={'True'}},@{Name='Runs';Expression={9}}
if ($ResidentPayloads) { $layout | Add-Member -NotePropertyName ResidentPayloads -NotePropertyValue $true }
if ($ValidPcmSpans) { $layout | Add-Member -NotePropertyName ValidPcmOffset -NotePropertyValue $job.Layout.ValidPcmOffset }
if ($DocumentStream) {
    $layout | Add-Member -NotePropertyName DocumentStream -NotePropertyValue $true
    foreach ($key in 'StreamSlotBytes','StreamTablesOffset','StreamPcmOffset') {
        $layout | Add-Member -NotePropertyName $key -NotePropertyValue $job.Layout[$key]
    }
}
$layout | ConvertTo-Json | Set-Content (Join-Path $destination 'runner-layout.json')
if ($FoldGroups) { $job.Layout.FoldedTables | ConvertTo-Json | Set-Content (Join-Path $destination 'folded-tables.json') }
if ($ProfileTiming) {
    $job.Layout.PmuProfile | ConvertTo-Json -Depth 5 | Set-Content (Join-Path $destination 'profile-layout.json')
}
Get-FileHash (Join-Path $destination $definition.Soname)
