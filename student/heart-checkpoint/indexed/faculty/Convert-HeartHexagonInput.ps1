#requires -Version 7.7
# Requires the repository's existing Kokoro.CaptureKernels.psm1, imported by the caller.
# Packs a generator-only, seeded, exact-length job. Does NOT qualify normalization tables,
# weights or native execution. The acoustic style remains a separate coefficient input.
function Convert-HeartHexagonInput {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Prepared,[Parameter(Mandatory)][double[]]$DecoderScales,
        [Parameter(Mandatory)]$Layout,[uint32]$Seed=17,[int]$NoiseScale=5417)
    $d=[int]$Prepared.F0.Length
    if($d -lt 1 -or $Prepared.Field.Length -ne 512L*$d -or $Prepared.Style.Length -ne 128 -or $DecoderScales.Length -ne 512){throw 'Heart generator input extent mismatch'}
    if(!$Layout.SourceNoise.Seeded -or $Layout.Frames -ne 60L*$d+1 -or $Layout.Samples -ne 300L*$d){throw 'An exact-length seeded generator-only layout is required'}
    $xBytes=32768L*[long][math]::Ceiling($d/32.0)
    $f0Bytes=128L*[long][math]::Ceiling(4.0*$d/128.0)
    $noiseOffset=[long]$Layout.SourceNoise.InputOffset
    $inputBytes=[long]$Layout.InputBytes
    if($noiseOffset-$f0Bytes -lt $xBytes -or $noiseOffset+8 -gt $inputBytes -or $noiseOffset%128 -ne 0){throw 'Invalid or overlapping generator input regions'}
    if($xBytes -gt [int]::MaxValue -or $inputBytes -gt [int]::MaxValue){throw 'Input extent exceeds managed byte-array limit'}
    $peak=[double[]]::new(512);$sum=[double[]]::new(512);$sq=[double[]]::new(512)
    (Get-ChannelStatsKernel).Invoke($Prepared.Field,512,$peak,$sum,$sq)
    $risk=[Collections.Generic.List[int]]::new()
    for($c=0;$c -lt 512;$c++){
        $scale=$DecoderScales[$c]
        if(![double]::IsFinite($scale) -or $scale -le 0 -or ![double]::IsFinite($peak[$c])){throw "Invalid scale/field at channel $c"}
        if($peak[$c]/$scale -ge 32767.5){$risk.Add($c)}
    }
    if($risk.Count){throw "Generator input exceeds calibrated range in $($risk.Count) channel(s): $($risk -join ',')"}
    foreach($f in $Prepared.F0){if(![float]::IsFinite($f) -or ([double]$f*65536) -lt [int]::MinValue -or ([double]$f*65536) -gt [int]::MaxValue){throw 'Pitch cannot be represented as signed Q16 Hz'}}
    foreach($v in $Prepared.Style){if(![float]::IsFinite($v)){throw 'Nonfinite acoustic style'}}
    $croutons=[byte[]]::new($xBytes)
    $zero=[uint16[]]::new($xBytes/2);[Array]::Fill($zero,[uint16]0x8000);[Buffer]::BlockCopy($zero,0,$croutons,0,$croutons.Length)
    (Get-QuantizeCroutons16Kernel).Invoke($Prepared.Field,$d,$DecoderScales,$croutons)
    $act=ConvertTo-KokoroGeneratorInput -XCroutons $croutons -Pitch $Prepared.F0 -Ticks $d -InputBytes $inputBytes -NoiseOffset $noiseOffset -Seed $Seed -NoiseScale $NoiseScale
    [pscustomobject]@{PSTypeName='Kokoro.Heart.PackedInput';Activation=[byte[]]$act;Style=[float[]]$Prepared.Style.Clone();Ticks=$d;Samples=300L*$d;Tiles=[int][math]::Ceiling((60.0*$d+1)/32);CroutonBytes=$xBytes;F0Offset=$noiseOffset-$f0Bytes;NoiseOffset=$noiseOffset;CoefficientAdmission=$false}
}
