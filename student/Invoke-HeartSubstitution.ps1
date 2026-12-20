using module ./SpeakerObservation.psm1
#requires -Version 7.7
param(
    [Parameter(Mandatory)][string] $Corpus,
    [Parameter(Mandatory)][string] $Destination,
    [Parameter(Mandatory)][string] $HeartPackage,
    [Parameter(Mandatory)][string] $Renderer,
    [Parameter(Mandatory)][string] $InputRepository,
    [string[]] $Cases = @('cup-statement','ship-sheep','red-cup','harbor'),
    [ValidateSet('00-stock','01-student','02-stock-duration','03-stock-F0-regrid','04-stock-N-regrid',
        '05-stock-curves-regrid','06-stock-excitation-regrid','07-stock-decoder-student-controls','08-stock-controls-student-field')]
    [string[]] $Arms
)
$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path $PSScriptRoot -Parent
. "$repoRoot/Kokoroku.ps1"
$manifest = Import-PowerShellDataFile "$PSScriptRoot/percepts/Heart.psd1"
$recipe = Read-SpeakerMetadata $Corpus "$Corpus/recipe.ref"
foreach ($pin in @(@($HeartPackage,$manifest.Release.Outputs['windows/Kokoroku.dll']),@($Renderer,$recipe.Value.RendererSHA256))) {
    if ((Get-FileHash -LiteralPath $pin[0]).Hash -cne $pin[1]) { throw "Artifact identity mismatch $($pin[0])." }
}
if (Test-Path -LiteralPath $Destination) { throw 'Choose a new evidence directory.' }
$dest = [IO.Directory]::CreateDirectory($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Destination)).FullName
$pins = Get-FileHash -LiteralPath $HeartPackage,$Renderer,$PSCommandPath,"$repoRoot/Kokoroku.ps1","$repoRoot/tools/Invoke-KokoroPrecomputedDecoder.ps1"
$pins | Export-Csv "$dest/provenance.csv"
$pkg = [Reflection.Assembly]::LoadFile((Resolve-Path -LiteralPath $HeartPackage).Path)
$kernel = [Reflection.Assembly]::Load((Read-HeartResource $pkg 'StudentProsody.dll')).GetType('StudentAcousticField',$true)
$model = Open-StudentHeart $pkg
if ($model.Calibration) { throw 'This comparison requires uncalibrated Student.' }
$front = Open-StudentPronunciation $pkg

function Move-HeartCurve([float[]] $Curve, [int[]] $SourceClock, [int[]] $TargetClock) {
    if ($TargetClock.Length -ne $SourceClock.Length) { throw 'Clock token extent mismatch.' }
    $target = [float[]]::new(2*($TargetClock | Measure-Object -Sum).Sum)
    $s = $t = 0
    for ($i=0; $i -lt $SourceClock.Length; $i++) {
        $a = 2*$SourceClock[$i]; $b = 2*$TargetClock[$i]
        if ($a -lt 2 -or $b -lt 2) { throw 'Invalid duration.' }
        for ($j=0; $j -lt $b; $j++) {
            $at = $j*($a-1)/[double]($b-1)
            $left = [int][Math]::Floor($at)
            $right = [Math]::Min($left+1,$a-1)
            $target[$t+$j] = [float]($Curve[$s+$left]+($at-$left)*([double]$Curve[$s+$right]-$Curve[$s+$left]))
        }
        $s += $a; $t += $b
    }
    if ($s -ne $Curve.Length) { throw 'Source curve extent mismatch.' }
    return ,$target
}

function Get-HeartError([float[]] $A,[float[]] $B) {
    if ($A.Length -ne $B.Length) { return }
    $sum = 0.0
    for ($i=0;$i -lt $A.Length;$i++) { $delta=[double]$A[$i]-$B[$i]; $sum+=$delta*$delta }
    [Math]::Sqrt($sum/$A.Length)
}

$stock = New-Module -ArgumentList "$repoRoot/tools/Invoke-KokoroPrecomputedDecoder.ps1",$InputRepository,$Renderer,"$repoRoot/build/heart-substitution" -ScriptBlock {
    param($stockEntry,$inputs,$worker,$stockOutput)
    . $stockEntry -Mode Library -InputRepository $inputs -CompiledAssembly $worker -OutputDirectory $stockOutput -Threads 4 -Seed 17
}
$natural = @{}
foreach ($pointer in Get-ChildItem -LiteralPath "$Corpus/records" -Filter '*.ref' -File) {
    $record = Open-SpeakerObservation $Corpus $pointer.BaseName
    if ($record.Request.Kind -cne 'Natural' -or $record.Request.ProsodyVoice -cne 'af_heart') { continue }
    $inputFile = "$Corpus/metadata/$($record.Request.InputSHA256).json"
    if ((Get-FileHash -LiteralPath $inputFile).Hash -cne $record.Request.InputSHA256) { throw 'Input hash mismatch.' }
    $inputInfo = Get-Content -LiteralPath $inputFile -Raw | ConvertFrom-Json
    $natural.Add($inputInfo.Case,@{Input=$inputInfo; Record=$record})
}
$metrics = [Collections.Generic.List[object]]::new()
foreach ($case in $Cases) {
    $source = $natural[$case]
    $inputInfo = $source.Input
    $record = $source.Record
    $tensors = $record.Tensors
    $dir = [IO.Directory]::CreateDirectory("$dest/$case").FullName
    $student = ConvertTo-StudentHeartInput $kernel $model $front $inputInfo.NormalizedText
    $pron = $front.Pronounce.Invoke($inputInfo.NormalizedText)
    if ($pron.KokoroPhones -cne $inputInfo.Phonemes) { throw 'Phoneme mismatch.' }
    $ids = Read-SpeakerTensor $Corpus $tensors['albert.token_ids']
    $sd = Read-SpeakerTensor $Corpus $tensors['clock.duration']
    $sf = Read-SpeakerTensor $Corpus $tensors['predictor.module.F0_proj']
    $sn = Read-SpeakerTensor $Corpus $tensors['predictor.module.N_proj']
    $field = Read-SpeakerTensor $Corpus $tensors['decoder.generator_input']
    $style = Read-SpeakerTensor $Corpus $tensors['speech.style']
    if (![Linq.Enumerable]::SequenceEqual[float]($style,$student.Style)) { throw 'Style mismatch.' }
    $index=$model.Index; $n=$ids.Length
    $rows=[int[]]::new(23*$n); $durationRows=[int[]]::new(23*$n); $motionRows=[int[]]::new(8+85*$n)
    $values=[double[]]::new(23*$n); $factors=[float[]]::new(23*$n)
    if ($kernel::Resolve($ids,$index.Keys,$index.Bindings,$index.Fixed,$model.Duration.Support,$rows,$durationRows,
        $motionRows,$values,$factors,[int[]]::new($n)) -lt 0) { throw 'Unsupported Student context.' }
    $context=$kernel::Encode($rows,$factors,$model.Coefficients)
    $stockClockMotion=$kernel::Motion($sd,$values,$motionRows,$model.Motion.Weights)
    $tick=$sf.Length
    $df=[float[]]$stockClockMotion[0..($tick-1)]; $dn=[float[]]$stockClockMotion[$tick..(2*$tick-1)]
    $rf=Move-HeartCurve $sf $sd $student.Durations
    $rn=Move-HeartCurve $sn $sd $student.Durations
    $variants=@(
        @{Name='00-stock'; D=$sd; F=$sf; N=$sn; Field=$field}
        @{Name='01-student'; D=$student.Durations; F=$student.F0; N=$student.N; Field=$student.Field}
        @{Name='02-stock-duration'; D=$sd; F=$df; N=$dn}
        @{Name='03-stock-F0-regrid'; D=$student.Durations; F=$rf; N=$student.N}
        @{Name='04-stock-N-regrid'; D=$student.Durations; F=$student.F0; N=$rn}
        @{Name='05-stock-curves-regrid'; D=$student.Durations; F=$rf; N=$rn}
        @{Name='06-stock-excitation-regrid'; D=$student.Durations; F=$student.F0; N=$student.N; E=$rf; Field=$student.Field}
        @{Name='07-stock-decoder-student-controls'; D=$student.Durations; F=$student.F0; N=$student.N; Decode=$true}
        @{Name='08-stock-controls-student-field'; D=$sd; F=$sf; N=$sn}
    )
    foreach ($arm in $variants) {
        if ($Arms.Count -and $arm.Name -notin $Arms) { continue }
        if ($arm.F.Length -ne $arm.N.Length -or $arm.F.Length -ne 2*($arm.D | Measure-Object -Sum).Sum) { throw 'Incompatible clock.' }
        if (!$arm.Field -and !$arm.Decode) {
            $arm.Field=$kernel::Predict($ids,$arm.D,$context,$arm.F,$arm.N,$model.Mean,$model.Scale,$model.Bias,$model.Indices,$model.Weights)
        }
        if (!$arm.E) { $arm.E=$arm.F }
        $render = & $stock {
            param($arm,$phones,$style,$dir)
            if ($arm['Decode']) {
                $r=Invoke-OfflineSpeech -Phonemes $phones -SkipGenerator -SuppliedDurations $arm.D -SuppliedF0 $arm.F -SuppliedN $arm.N
                $arm.Field=$r.Features
            }
            if ($arm.Field.Length -ne 512*$arm.F.Length -or $arm.E.Length -ne $arm.F.Length) { throw 'Incompatible generator operands.' }
            $draw=New-OfflineDraws ($arm.E.Length*300)
            $pcm=Invoke-OfflineGenerator $arm.Field $style $arm.E $draw.Uniform $draw.Harmonic $draw.Extra
            $prefix="$dir/$($arm.Name)"
            $stageHashes=[ordered]@{}
            foreach ($key in 'D','F','N','E','Field') {
                Write-OfflineArray "$prefix-$key.bin" $arm[$key]
                $stageHashes[$key]=(Get-FileHash -LiteralPath "$prefix-$key.bin").Hash
            }
            foreach ($key in 'Uniform','Harmonic','Extra') {
                $bytes=[byte[]]::new([Buffer]::ByteLength($draw.$key))
                [Buffer]::BlockCopy($draw.$key,0,$bytes,0,$bytes.Length)
                $stageHashes[$key]=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes))
            }
            Write-OfflineWave "$prefix.wav" $pcm
            $bytes=[byte[]]::new([Buffer]::ByteLength($pcm))
            [Buffer]::BlockCopy($pcm,0,$bytes,0,$bytes.Length)
            [pscustomobject]@{ PcmSHA256=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)); Operands=$stageHashes }
        } $arm $inputInfo.Phonemes $style $dir
        if ($arm.Name -eq '00-stock') {
            if ($render.PcmSHA256 -cne $tensors['generator.waveform'].SHA256) { throw 'Stock replay differs from retained PCM.' }
            foreach ($drawName in 'Uniform','Harmonic','Extra') {
                if ($render.Operands[$drawName] -cne $tensors["generator.source.$($drawName.ToLowerInvariant())_draw"].SHA256) {
                    throw "Stock replay differs from retained $drawName draws."
                }
            }
        }
        $metrics.Add([pscustomobject]@{Case=$case; Arm=$arm.Name; Text=$inputInfo.NormalizedText; Phones=$inputInfo.Phonemes;
            Unsupported=$student.Unsupported.Count; Observation=$record.Id; RecordSHA256=$record.SHA256; StyleSHA256=$tensors['speech.style'].SHA256;
            Ticks=$arm.F.Length; StockTicks=$tick; F0ErrorOnStudentClock=if ([object]::ReferenceEquals($arm.D,$student.Durations)) {Get-HeartError $arm.F $rf};
            FieldErrorOnStockClock=if ([object]::ReferenceEquals($arm.D,$sd)) {Get-HeartError $arm.Field $field};
            PcmSHA256=$render.PcmSHA256; Operands=$render.Operands})
        "$case $($arm.Name)"
        $metrics | ConvertTo-Json -Depth 8 | Set-Content "$dest/observations.json"
    }
}
foreach ($pin in $pins) {
    if ((Get-FileHash -LiteralPath $pin.Path).Hash -cne $pin.Hash) { throw "Source changed during capture $($pin.Path)." }
}
Remove-Module $stock
