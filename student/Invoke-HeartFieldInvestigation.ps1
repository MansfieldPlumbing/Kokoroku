using module ./SpeakerObservation.psm1
#requires -Version 7.7
param(
    [Parameter(Mandatory)][string] $Root,
    [Parameter(Mandatory)][string] $CandidateAssembly,
    [Parameter(Mandatory)][string] $TrainingEvidence,
    [Parameter(Mandatory)][string] $FreshCorpus,
    [Parameter(Mandatory)][string] $FrozenPlan,
    [Parameter(Mandatory)][string] $HeartPackage,
    [Parameter(Mandatory)][string] $Renderer,
    [Parameter(Mandatory)][string] $InputRepository
)
$ErrorActionPreference='Stop'
$repo=Split-Path $PSScriptRoot -Parent
. "$repo/Kokoroku.ps1"
$freeze='79EDFE0062D2ED32F82D740F3EEF348DA2B31552F61A48BEC4148F23F290FAA9'
if ((Get-FileHash -LiteralPath $FrozenPlan).Hash -cne $freeze) { throw 'Frozen qualification plan differs.' }
if (Test-Path -LiteralPath $Root) { throw 'Choose a fresh result directory.' }
$out=[IO.Directory]::CreateDirectory($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Root)).FullName
$package=Import-PowerShellDataFile "$PSScriptRoot/percepts/Heart.psd1"
$stockRecipe=Read-SpeakerMetadata $FreshCorpus "$FreshCorpus/recipe.ref"
if ((Get-FileHash -LiteralPath $HeartPackage).Hash -cne $package.Release.Outputs['windows/Kokoroku.dll'] -or
    (Get-FileHash -LiteralPath $Renderer).Hash -cne $stockRecipe.Value.RendererSHA256) { throw 'Artifact identity mismatch.' }
Get-FileHash -LiteralPath $FrozenPlan,$CandidateAssembly,$HeartPackage,$Renderer,$PSCommandPath,"$PSScriptRoot/HeartFieldCandidate.ps1" |
    Export-Csv "$out/artifacts.csv"
$candidate=[Reflection.Assembly]::LoadFile((Resolve-Path -LiteralPath $CandidateAssembly).Path).GetType('HeartFieldCandidate',$true)

function Get-FieldError([float[]] $A,[float[]] $B) {
    if ($A.Length -ne $B.Length) { throw 'Field extent mismatch.' }
    $sum=0.0
    for ($i=0;$i -lt $A.Length;$i++) { $d=[double]$A[$i]-$B[$i]; $sum+=$d*$d }
    [Math]::Sqrt($sum/$A.Length)
}
function Save-FieldOperand([string] $Path,[Array] $Values) {
    $bytes=[byte[]]::new([Buffer]::ByteLength($Values))
    [Buffer]::BlockCopy($Values,0,$bytes,0,$bytes.Length)
    [IO.File]::WriteAllBytes($Path,$bytes)
}

# Fixed exploratory inputs. Harbor and the fresh corpus never enter these accumulators.
$train=foreach ($case in 'cup-statement','ship-sheep','red-cup') {
    $path="$TrainingEvidence/$case"
    $data=[ordered]@{}
    foreach ($entry in @{Field='08-stock-controls-student-field-Field'; Target='00-stock-Field'; D='00-stock-D'; F='00-stock-F'; N='00-stock-N'}.GetEnumerator()) {
        $file="$path/$($entry.Value).bin"
        $element=if ($entry.Key -eq 'D') {[int]} else {[float]}
        $data[$entry.Key]=Read-StudentVector ([IO.File]::ReadAllBytes($file)) $element
    }
    $data
}
$widths=@(2,10,14)
$weights=@{}
$fitWatch=[Diagnostics.Stopwatch]::StartNew()
foreach ($width in $widths) {
    $normal=[double[]]::new(512*$width*($width+1))
    foreach ($item in $train) { $candidate::Accumulate($item.Field,$item.Target,$item.D,$item.F,$item.N,$normal,$width) }
    $weights[$width]=$candidate::Solve($normal,$width)
    Save-FieldOperand "$out/width-$width.f32" $weights[$width]
}
$fitWatch.Stop()
"Fit complete before opening evaluation arrays. Milliseconds=$($fitWatch.Elapsed.TotalMilliseconds)"

$pkg=[Reflection.Assembly]::LoadFile((Resolve-Path -LiteralPath $HeartPackage).Path)
$kernel=[Reflection.Assembly]::Load((Read-HeartResource $pkg 'StudentProsody.dll')).GetType('StudentAcousticField',$true)
$model=Open-StudentHeart $pkg
if ($model.Calibration) { throw 'Expected uncalibrated Student.' }
$front=Open-StudentPronunciation $pkg
$stock=New-Module -ArgumentList "$repo/tools/Invoke-KokoroPrecomputedDecoder.ps1",$InputRepository,$Renderer,"$repo/build/heart-field-probe" -ScriptBlock {
    param($stockEntry,$inputs,$worker,$stockOutput)
    . $stockEntry -Mode Library -InputRepository $inputs -CompiledAssembly $worker -OutputDirectory $stockOutput -Threads 4 -Seed 17
}
& $stock {
    foreach ($p in $checkpoint.Tensors.Values) {
        if ($p.Name.StartsWith('decoder.module.',[StringComparison]::Ordinal) -and
            !$p.Name.StartsWith('decoder.module.generator.',[StringComparison]::Ordinal)) {
            [pscustomobject]@{Name=$p.Name; Elements=$p.Count; Bytes=$p.Count*$p.ItemBytes}
        }
    }
} | Export-Csv "$out/decoder-storage.csv"

function Get-ProbeContext([int[]] $Ids) {
    $count=$Ids.Length; $idx=$model.Index
    $rows=[int[]]::new(23*$count); $dr=[int[]]::new(23*$count); $mr=[int[]]::new(8+85*$count)
    $values=[double[]]::new(23*$count); $factors=[float[]]::new(23*$count)
    if ($kernel::Resolve($Ids,$idx.Keys,$idx.Bindings,$idx.Fixed,$model.Duration.Support,$rows,$dr,$mr,$values,$factors,[int[]]::new($count)) -lt 0) { throw 'Unsupported Student context.' }
    return ,($kernel::Encode($rows,$factors,$model.Coefficients))
}

function Get-ProbeText([float[]] $Context, [int] $Count) {
    $text=[float[]]::new(512*$Count)
    for ($i=0;$i -lt $Count;$i++) { for ($c=0;$c -lt 512;$c++) { $text[$c*$Count+$i]=$Context[$i*1024+$c] } }
    return ,$text
}
$lookup=@{}
foreach ($pointer in Get-ChildItem -LiteralPath "$FreshCorpus/records" -Filter '*.ref' -File) {
    $r=Open-SpeakerObservation $FreshCorpus $pointer.BaseName
    if ($r.Request.Kind -cne 'Natural' -or $r.Request.ProsodyVoice -cne 'af_heart') { continue }
    $path="$FreshCorpus/metadata/$($r.Request.InputSHA256).json"
    if ((Get-FileHash -LiteralPath $path).Hash -cne $r.Request.InputSHA256) { throw 'Input identity mismatch.' }
    $inputInfo=Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
    $lookup.Add($inputInfo.Case,@{Input=$inputInfo;Record=$r})
}
$metrics=[Collections.Generic.List[object]]::new()
$scopes=[Collections.Generic.List[object]]::new()
foreach ($plan in Import-Csv -LiteralPath $FrozenPlan) {
    $data=$lookup[$plan.Case]
    $case=$plan.Case
    $inputInfo=$data.Input
    $record=$data.Record
    if ($inputInfo.OriginalText -cne $plan.Text) { throw 'Frozen text differs from observation.' }
    $t=$record.Tensors
    $dir=[IO.Directory]::CreateDirectory("$out/$case").FullName
    $student=ConvertTo-StudentHeartInput $kernel $model $front $inputInfo.NormalizedText
    if ($front.Pronounce.Invoke($inputInfo.NormalizedText).KokoroPhones -cne $inputInfo.Phonemes) { throw 'Phonemes drifted.' }
    $ids=Read-SpeakerTensor $FreshCorpus $t['albert.token_ids']
    $sd=Read-SpeakerTensor $FreshCorpus $t['clock.duration']
    $sf=Read-SpeakerTensor $FreshCorpus $t['predictor.module.F0_proj']
    $sn=Read-SpeakerTensor $FreshCorpus $t['predictor.module.N_proj']
    $target=Read-SpeakerTensor $FreshCorpus $t['decoder.generator_input']
    $textState=Read-SpeakerTensor $FreshCorpus $t['context.text_encoder']
    $aligned=Read-SpeakerTensor $FreshCorpus $t['text_encoder.aligned']
    $style=Read-SpeakerTensor $FreshCorpus $t['speech.style']
    if (![Linq.Enumerable]::SequenceEqual[float]($style,$student.Style)) { throw 'Style drifted.' }
    $context=Get-ProbeContext $ids
    $studentText=Get-ProbeText $context $ids.Length
    $decoder=& $stock {
        param($aligned,$sd,$sf,$sn,$style,$studentText,$textState,$student,$case)
        $live=Invoke-OfflineDecoder $aligned $sf $sn $style -TokenDurations $sd
        $approxAlign=$align.Invoke($studentText,$sd)
        $watch=[Diagnostics.Stopwatch]::StartNew()
        $approx=Invoke-OfflineDecoder $approxAlign $sf $sn $style -TokenDurations $sd
        $ms=$watch.Elapsed.TotalMilliseconds
        $ownAlign=$align.Invoke($textState,$student.Durations)
        $own=Invoke-OfflineDecoder $ownAlign $student.F0 $student.N $style -TokenDurations $student.Durations
        $watch.Restart()
        $approxOwn=Invoke-OfflineDecoder ($align.Invoke($studentText,$student.Durations)) $student.F0 $student.N $style -TokenDurations $student.Durations
        $ownMs=$watch.Elapsed.TotalMilliseconds
        $scope=$null
        if ($case -ceq 'garden') {
            $levels=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
            foreach ($site in $live.Levels) { $levels.Add($site.Name,$site) }
            $control=Invoke-OfflineDecoder $aligned $sf $sn $style -TokenDurations $sd -LevelMode Supplied -SuppliedLevels $levels
            if (![Linq.Enumerable]::SequenceEqual[float]($live.Features,$control.Features)) { throw 'Frozen levels failed baseline replay.' }
            $test=[float[]]$aligned.Clone(); $frames=$sf.Length/2
            for ($c=0;$c -lt 128;$c++) { $test[$c*$frames+8]+=[float]0.1 }
            $global=Invoke-OfflineDecoder $test $sf $sn $style -TokenDurations $sd
            $local=Invoke-OfflineDecoder $test $sf $sn $style -TokenDurations $sd -LevelMode Supplied -SuppliedLevels $levels
            $scope=@{Global=$global.Features;Local=$local.Features}
        }
        [pscustomobject]@{Live=$live.Features; Approx=$approx.Features; ApproxMs=$ms; Own=$own.Features;
            ApproxOwn=$approxOwn.Features; OwnMs=$ownMs; Scope=$scope}
    } $aligned $sd $sf $sn $style $studentText $textState $student $case
    if (![Linq.Enumerable]::SequenceEqual[float]($target,$decoder.Live)) { throw 'Stock decoder did not reproduce retained field.' }
    if ($decoder.Scope) {
        foreach ($kind in 'Global','Local') {
            $diff=$decoder.Scope[$kind]; $total=0; $tail=0; $tailEnergy=0.0; $first=$sf.Length; $last=-1
            for ($c=0;$c -lt 512;$c++) { for ($j=0;$j -lt $sf.Length;$j++) {
                $at=$c*$sf.Length+$j; $delta=[double]$diff[$at]-$target[$at]
                if ($delta -ne 0) {
                    $total++; $first=[Math]::Min($first,$j); $last=[Math]::Max($last,$j)
                    if ($j -ge 80) { $tail++; $tailEnergy+=$delta*$delta }
                }
            }}
            Save-FieldOperand "$dir/perturb-$kind.f32" $diff
            $scopes.Add([pscustomobject]@{Case=$case; Mode=$kind; FirstTick=$first; LastTick=$last; Changed=$total;
                TailChanged=$tail; TailRMSE=[Math]::Sqrt($tailEnergy/(512*($sf.Length-80)))})
        }
        $scopes | Export-Csv "$out/scope.csv"
    }
    $baseline=$kernel::Predict($ids,$sd,$context,$sf,$sn,$model.Mean,$model.Scale,$model.Bias,$model.Indices,$model.Weights)
    # Retain matched residual coordinates rather than reducing the acoustic field itself.
    $edges=[bool[]]::new($sf.Length); $at=0
    foreach ($d in $sd) { $edges[$at]=$true; $edges[$at+2*$d-1]=$true; $at+=2*$d }
    $paired=0.0; $within=0.0; $border=0.0; $inside=0.0; $borderCount=0; $insideCount=0
    for ($c=0;$c -lt 512;$c++) {
        for ($j=0;$j -lt $sf.Length;$j+=2) {
            $a=$c*$sf.Length+$j
            $r0=[double]$target[$a]-$baseline[$a]; $r1=[double]$target[$a+1]-$baseline[$a+1]
            $paired+=0.5*($r0+$r1)*($r0+$r1); $within+=0.5*($r0-$r1)*($r0-$r1)
            for ($k=0;$k -lt 2;$k++) {
                $residual=if ($k) {$r1} else {$r0}
                if ($edges[$j+$k]) {$border+=$residual*$residual;$borderCount++}
                else {$inside+=$residual*$residual;$insideCount++}
            }
        }
    }
    [pscustomobject]@{Case=$case; WithinPairEnergyFraction=$within/($paired+$within);
        TokenEdgeRMSE=[Math]::Sqrt($border/$borderCount); InteriorRMSE=[Math]::Sqrt($inside/$insideCount)
    } | Export-Csv "$out/coordinates.csv" -Append

    foreach ($clock in 'stock','student') {
        $watch=[Diagnostics.Stopwatch]::new()
        $d=$sd; $f=$sf; $n=$sn; $base=$baseline; $ref=$target
        if ($clock -ceq 'student') { $d=$student.Durations; $f=$student.F0; $n=$student.N; $base=$student.Field; $ref=$decoder.Own }
        foreach ($operand in @{D=$d;F0=$f;N=$n;Style=$style}.GetEnumerator()) {
            Save-FieldOperand "$dir/$clock-$($operand.Key).bin" $operand.Value
        }
        $arms=[ordered]@{reference=$ref; baseline=$base}
        if ($clock -ceq 'stock') { $arms['decoder-student-text']=$decoder.Approx }
        else { $arms['decoder-student-text']=$decoder.ApproxOwn }
        $timing=@{}
        foreach ($width in $widths) {
            $w=$weights[$width]
            # First call warms the compiled method. The second call is timed.
            $null=$candidate::Apply($base,$d,$f,$n,$w,$width)
            $watch.Restart()
            $arms["width-$width"]=$candidate::Apply($base,$d,$f,$n,$w,$width)
            $timing["width-$width"]=$watch.Elapsed.TotalMilliseconds
        }
        foreach ($key in $arms.Keys) {
            $field=$arms[$key]
            Save-FieldOperand "$dir/$clock-$key.f32" $field
            $wave=$null; $generatorMs=$null; $fullMs=$null
            if ($key -cin 'reference','baseline','width-14','decoder-student-text') {
                $requestTimer=$null; $renderField=$field; $renderF0=$f
                if ($clock -ceq 'student' -and $key -cne 'reference') {
                    $requestTimer=[Diagnostics.Stopwatch]::StartNew()
                    $request=ConvertTo-StudentHeartInput $kernel $model $front $inputInfo.NormalizedText
                    $renderField=$request.Field; $renderF0=$request.F0
                    if ($key -ceq 'width-14') {
                        $renderField=$candidate::Apply($renderField,$request.Durations,$request.F0,$request.N,$weights[14],14)
                    } elseif ($key -ceq 'decoder-student-text') {
                        $requestText=Get-ProbeText (Get-ProbeContext $ids) $ids.Length
                        $renderField=& $stock {
                            param($text,$request,$style)
                            $result=Invoke-OfflineDecoder ($align.Invoke($text,$request.Durations)) $request.F0 $request.N $style -TokenDurations $request.Durations
                            return ,$result.Features
                        } $requestText $request $style
                    }
                }
                $wave=& $stock {
                    param($field,$style,$f,$path,$requestTimer)
                    $timer=[Diagnostics.Stopwatch]::StartNew()
                    $draw=New-OfflineDraws ($f.Length*300)
                    $pcm=Invoke-OfflineGenerator $field $style $f $draw.Uniform $draw.Harmonic $draw.Extra
                    if ($requestTimer) { $requestTimer.Stop() }
                    $genMs=$timer.Elapsed.TotalMilliseconds
                    Write-OfflineWave $path $pcm
                    [pscustomobject]@{Milliseconds=$genMs; Samples=$pcm.Length}
                } $renderField $style $renderF0 "$dir/$clock-$key.wav" $requestTimer
                $generatorMs=$wave.Milliseconds
                if ($requestTimer) {
                    $fullMs=$requestTimer.Elapsed.TotalMilliseconds
                    if (![Linq.Enumerable]::SequenceEqual[float]($renderField,$field) -or
                        ![Linq.Enumerable]::SequenceEqual[float]($renderF0,$f)) { throw 'End-to-end replay changed the numerical inputs.' }
                }
            }
            if ($clock -ceq 'stock' -and $key -ceq 'reference') {
                $raw=[IO.File]::ReadAllBytes("$dir/$clock-$key.wav")
                $pcmBytes=[byte[]]::new($raw.Length-44)
                [Buffer]::BlockCopy($raw,44,$pcmBytes,0,$pcmBytes.Length)
                if ((Get-SpeakerDigest $pcmBytes) -cne $t['generator.waveform'].SHA256) { throw 'Stock waveform identity mismatch.' }
            }
            $metrics.Add([pscustomobject]@{Case=$case; Clock=$clock; Arm=$key; Ticks=$f.Length;
                Record=$record.Id; FieldRMSE=(Get-FieldError $field $ref);
                CandidateMs=$timing[$key]; StockDecoderMs=if ($key -ceq 'decoder-student-text') {
                    if ($clock -ceq 'stock') {$decoder.ApproxMs} else {$decoder.OwnMs}
                };
                GeneratorMs=$generatorMs; TextToPcmMs=$fullMs})
        }
        $metrics | Export-Csv "$out/metrics.csv"
        "$case $clock complete"
    }
}
Remove-Module $stock
