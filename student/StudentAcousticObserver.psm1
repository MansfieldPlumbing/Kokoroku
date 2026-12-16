#requires -Version 7.7
using namespace System.Linq.Expressions

enum StudentAcousticClass {
    Silence = 0
    VowelNasal = 1
    FricativeSibilant = 2
    FricativeNonSibilant = 3
    StopRelease = 4
    Uncertain = 5
}

class StudentAcousticObserverConfig {
    [double] $WindowSeconds = 0.025
    [double] $HopSeconds = 0.0125
    [int] $FftSize = 1024
    [double] $MinF0Hz = 65.0
    [double] $MaxF0Hz = 400.0
    [double] $SilenceDbfsThreshold = -56.0
    [double] $MinSpeechRelativeDb = -36.0
    [double] $VoicingPeriodicityThreshold = 0.62
    [double] $SibilantHighBandThreshold = 0.50
    [double] $SibilantBandRatioThreshold = 0.52
    [double] $SibilantMinRelativeDb = -18.0
    [double] $SibilantCentroidMinHz = 4500.0
    [double] $FricativeMaxPeriodicity = 0.55
    [double] $StopFluxDbThreshold = 10.0
    [double] $StopCrestThreshold = 3.5
}

class StudentAcousticFrame {
    [int] $FrameIndex
    [double] $StartSeconds
    [double] $CenterSeconds
    [double] $EndSeconds
    [float] $Rms
    [float] $Dbfs
    [float] $Peak
    [float] $CrestFactor
    [int] $ZeroCrossings
    [float] $ZcrHz
    [float] $DiffRatio
    [float] $EstimatedF0Hz
    [float] $Periodicity
    [float] $BandLowRatio       # 0 - 1000 Hz
    [float] $BandMidRatio       # 1000 - 4000 Hz
    [float] $BandHighRatio      # 4000 - Nyquist
    [float] $BandSibilantRatio  # 5000 - 10500 Hz
    [float] $BandMidHighRatio   # 2000 - 4500 Hz
    [float] $SpectralCentroidHz
    [float] $SpectralSpreadHz
    [float] $SpectralFlatness
    [float] $LogEnergyFluxDb
    [float] $HighBandFluxDb
    [StudentAcousticClass] $PredictedClass
    [float] $Confidence
    [string] $RejectReason
}

class StudentAcousticEvent {
    [StudentAcousticClass] $Kind
    [int] $StartFrame
    [int] $EndFrame
    [double] $StartSeconds
    [double] $EndSeconds
    [double] $DurationSeconds
    [float] $PeakDbfs
    [float] $MeanDbfs
    [float] $MeanCentroidHz
    [float] $MeanSibilantRatio
    [float] $MeanPeriodicity
    [float] $MaxConfidence
}

class StudentAcousticObservation {
    [string] $SourcePath
    [int] $SampleRate
    [long] $SampleCount
    [double] $DurationSeconds
    [StudentAcousticObserverConfig] $Config
    [float] $SpeechPeakDbfs
    [float] $NoiseFloorDbfs
    [StudentAcousticFrame[]] $Frames
    [StudentAcousticEvent[]] $Events
}

function New-StudentRadix2FftKernel {
    # Compiled in-place radix-2 Cooley-Tukey FFT on (double[] re, double[] im, double[] cosTable, double[] sinTable, int n)
    $re = [Expression]::Parameter([double[]], 're')
    $im = [Expression]::Parameter([double[]], 'im')
    $cosT = [Expression]::Parameter([double[]], 'cosT')
    $sinT = [Expression]::Parameter([double[]], 'sinT')
    $n = [Expression]::Parameter([int], 'n')

    $i = [Expression]::Parameter([int], 'i')
    $j = [Expression]::Parameter([int], 'j')
    $bit = [Expression]::Parameter([int], 'bit')
    $len = [Expression]::Parameter([int], 'len')
    $half = [Expression]::Parameter([int], 'half')
    $step = [Expression]::Parameter([int], 'step')
    $k = [Expression]::Parameter([int], 'k')
    $idx1 = [Expression]::Parameter([int], 'idx1')
    $idx2 = [Expression]::Parameter([int], 'idx2')
    $tw = [Expression]::Parameter([int], 'tw')
    $tr = [Expression]::Parameter([double], 'tr')
    $ti = [Expression]::Parameter([double], 'ti')
    $ur = [Expression]::Parameter([double], 'ur')
    $ui = [Expression]::Parameter([double], 'ui')
    $c = [Expression]::Parameter([double], 'c')
    $s = [Expression]::Parameter([double], 's')

    $brkRev = [Expression]::Label('brkRev')
    $brkBit = [Expression]::Label('brkBit')
    $brkLen = [Expression]::Label('brkLen')
    $brkI = [Expression]::Label('brkI')
    $brkK = [Expression]::Label('brkK')

    $bitLoop = [Expression]::Loop(
        [Expression]::IfThenElse(
            [Expression]::GreaterThan($bit, [Expression]::Constant(0)),
            [Expression]::Block(
                [Expression]::Assign($j, [Expression]::ExclusiveOr($j, $bit)),
                [Expression]::IfThen(
                    [Expression]::NotEqual([Expression]::And($j, $bit), [Expression]::Constant(0)),
                    [Expression]::Break($brkBit)
                ),
                [Expression]::Assign($bit, [Expression]::RightShift($bit, [Expression]::Constant(1)))
            ),
            [Expression]::Break($brkBit)
        ),
        $brkBit
    )

    $revLoop = [Expression]::Loop(
        [Expression]::IfThenElse(
            [Expression]::LessThan($i, $n),
            [Expression]::Block(
                [Expression]::IfThen(
                    [Expression]::LessThan($i, $j),
                    [Expression]::Block(
                        [Expression]::Assign($tr, [Expression]::ArrayAccess($re, $i)),
                        [Expression]::Assign([Expression]::ArrayAccess($re, $i), [Expression]::ArrayAccess($re, $j)),
                        [Expression]::Assign([Expression]::ArrayAccess($re, $j), $tr),
                        [Expression]::Assign($ti, [Expression]::ArrayAccess($im, $i)),
                        [Expression]::Assign([Expression]::ArrayAccess($im, $i), [Expression]::ArrayAccess($im, $j)),
                        [Expression]::Assign([Expression]::ArrayAccess($im, $j), $ti)
                    )
                ),
                [Expression]::Assign($bit, [Expression]::RightShift($n, [Expression]::Constant(1))),
                $bitLoop,
                [Expression]::AddAssign($i, [Expression]::Constant(1))
            ),
            [Expression]::Break($brkRev)
        ),
        $brkRev
    )

    $kLoop = [Expression]::Loop(
        [Expression]::IfThenElse(
            [Expression]::LessThan($k, $half),
            [Expression]::Block(
                [Expression]::Assign($tw, [Expression]::Multiply($k, $step)),
                [Expression]::Assign($c, [Expression]::ArrayIndex($cosT, $tw)),
                [Expression]::Assign($s, [Expression]::ArrayIndex($sinT, $tw)),
                [Expression]::Assign($idx1, [Expression]::Add($i, $k)),
                [Expression]::Assign($idx2, [Expression]::Add($idx1, $half)),
                [Expression]::Assign($ur, [Expression]::ArrayAccess($re, $idx1)),
                [Expression]::Assign($ui, [Expression]::ArrayAccess($im, $idx1)),
                [Expression]::Assign($tr, [Expression]::Subtract(
                    [Expression]::Multiply([Expression]::ArrayAccess($re, $idx2), $c),
                    [Expression]::Multiply([Expression]::ArrayAccess($im, $idx2), $s)
                )),
                [Expression]::Assign($ti, [Expression]::Add(
                    [Expression]::Multiply([Expression]::ArrayAccess($re, $idx2), $s),
                    [Expression]::Multiply([Expression]::ArrayAccess($im, $idx2), $c)
                )),
                [Expression]::Assign([Expression]::ArrayAccess($re, $idx1), [Expression]::Add($ur, $tr)),
                [Expression]::Assign([Expression]::ArrayAccess($im, $idx1), [Expression]::Add($ui, $ti)),
                [Expression]::Assign([Expression]::ArrayAccess($re, $idx2), [Expression]::Subtract($ur, $tr)),
                [Expression]::Assign([Expression]::ArrayAccess($im, $idx2), [Expression]::Subtract($ui, $ti)),
                [Expression]::AddAssign($k, [Expression]::Constant(1))
            ),
            [Expression]::Break($brkK)
        ),
        $brkK
    )

    $iLoop = [Expression]::Loop(
        [Expression]::IfThenElse(
            [Expression]::LessThan($i, $n),
            [Expression]::Block(
                [Expression]::Assign($k, [Expression]::Constant(0)),
                $kLoop,
                [Expression]::AddAssign($i, $len)
            ),
            [Expression]::Break($brkI)
        ),
        $brkI
    )

    $lenLoop = [Expression]::Loop(
        [Expression]::IfThenElse(
            [Expression]::LessThanOrEqual($len, $n),
            [Expression]::Block(
                [Expression]::Assign($half, [Expression]::RightShift($len, [Expression]::Constant(1))),
                [Expression]::Assign($step, [Expression]::Divide($n, $len)),
                [Expression]::Assign($i, [Expression]::Constant(0)),
                $iLoop,
                [Expression]::Assign($len, [Expression]::LeftShift($len, [Expression]::Constant(1)))
            ),
            [Expression]::Break($brkLen)
        ),
        $brkLen
    )

    $body = [Expression]::Block(
        [ParameterExpression[]]@($i, $j, $bit, $len, $half, $step, $k, $idx1, $idx2, $tw, $tr, $ti, $ur, $ui, $c, $s),
        [Expression]::Assign($i, [Expression]::Constant(0)),
        [Expression]::Assign($j, [Expression]::Constant(0)),
        $revLoop,
        [Expression]::Assign($len, [Expression]::Constant(2)),
        $lenLoop
    )

    [Expression]::Lambda([Action[double[], double[], double[], double[], int]], $body, [ParameterExpression[]]@($re, $im, $cosT, $sinT, $n)).Compile()
}

function New-StudentNacKernel {
    # Normalized autocorrelation for lag in double[] x of length len
    $x = [Expression]::Parameter([double[]], 'x')
    $len = [Expression]::Parameter([int], 'len')
    $lag = [Expression]::Parameter([int], 'lag')
    $i = [Expression]::Parameter([int], 'i')
    $limit = [Expression]::Parameter([int], 'limit')
    $a = [Expression]::Parameter([double], 'a')
    $b = [Expression]::Parameter([double], 'b')
    $aa = [Expression]::Parameter([double], 'aa')
    $bb = [Expression]::Parameter([double], 'bb')
    $ab = [Expression]::Parameter([double], 'ab')
    $brk = [Expression]::Label('brk')

    $loop = [Expression]::Loop(
        [Expression]::IfThenElse(
            [Expression]::LessThan($i, $limit),
            [Expression]::Block(
                [Expression]::Assign($a, [Expression]::ArrayIndex($x, $i)),
                [Expression]::Assign($b, [Expression]::ArrayIndex($x, [Expression]::Add($i, $lag))),
                [Expression]::AddAssign($aa, [Expression]::Multiply($a, $a)),
                [Expression]::AddAssign($bb, [Expression]::Multiply($b, $b)),
                [Expression]::AddAssign($ab, [Expression]::Multiply($a, $b)),
                [Expression]::AddAssign($i, [Expression]::Constant(1))
            ),
            [Expression]::Break($brk)
        ),
        $brk
    )

    $sqrtMethod = [Math].GetMethod('Sqrt', [Type[]]@([double]))
    $body = [Expression]::Block(
        [ParameterExpression[]]@($i, $limit, $a, $b, $aa, $bb, $ab),
        [Expression]::Assign($i, [Expression]::Constant(0)),
        [Expression]::Assign($limit, [Expression]::Subtract($len, $lag)),
        [Expression]::Assign($aa, [Expression]::Constant(0.0)),
        [Expression]::Assign($bb, [Expression]::Constant(0.0)),
        [Expression]::Assign($ab, [Expression]::Constant(0.0)),
        $loop,
        [Expression]::Condition(
            [Expression]::GreaterThan([Expression]::Multiply($aa, $bb), [Expression]::Constant(1e-18)),
            [Expression]::Divide($ab, [Expression]::Call($sqrtMethod, [Expression]::Multiply($aa, $bb))),
            [Expression]::Constant(0.0)
        )
    )

    [Expression]::Lambda([Func[double[], int, int, double]], $body, [ParameterExpression[]]@($x, $len, $lag)).Compile()
}

class StudentAcousticFrameBatch {
    [int]     $WinSamples
    [int]     $HopSamples
    [int]     $NFft
    [double]  $BinHz
    [double]  $WindowSeconds
    [int]     $NacStep
    [double]  $NacRate
    [int]     $NacLen
    [int]     $MinLag
    [int]     $MaxLag
    [double]  $MinF0Hz
    [double]  $MaxF0Hz
    [float[]] $Rms
    [float[]] $Dbfs
    [float[]] $Peak
    [float[]] $CrestFactor
    [int[]]   $ZeroCrossings
    [float[]] $ZcrHz
    [float[]] $DiffRatio
    [float[]] $EstimatedF0Hz
    [float[]] $Periodicity
    [float[]] $BandLowRatio
    [float[]] $BandMidRatio
    [float[]] $BandHighRatio
    [float[]] $BandSibilantRatio
    [float[]] $BandMidHighRatio
    [float[]] $SpectralCentroidHz
    [float[]] $SpectralSpreadHz
    [float[]] $SpectralFlatness
    [float[]] $LogEnergyFluxDb
    [float[]] $HighBandFluxDb
    [float]   $SpeechPeakDbfs
    [float]   $NoiseFloorDbfs
}

function New-StudentFrameBatchKernel {
    $samples    = [Expression]::Parameter([float[]], 'samples')
    $frameCount = [Expression]::Parameter([int], 'frameCount')
    $hann       = [Expression]::Parameter([double[]], 'hann')
    $cosT       = [Expression]::Parameter([double[]], 'cosT')
    $sinT       = [Expression]::Parameter([double[]], 'sinT')
    $fftFn      = [Expression]::Parameter([Action[double[], double[], double[], double[], int]], 'fftFn')
    $nacFn      = [Expression]::Parameter([Func[double[], int, int, double]], 'nacFn')
    $batch      = [Expression]::Parameter([StudentAcousticFrameBatch], 'batch')

    $winSamples = [Expression]::Property($batch, 'WinSamples')
    $hopSamples = [Expression]::Property($batch, 'HopSamples')
    $nFft       = [Expression]::Property($batch, 'NFft')
    $binHz      = [Expression]::Property($batch, 'BinHz')
    $winSec     = [Expression]::Property($batch, 'WindowSeconds')
    $nacStep    = [Expression]::Property($batch, 'NacStep')
    $nacRate    = [Expression]::Property($batch, 'NacRate')
    $nacLen     = [Expression]::Property($batch, 'NacLen')
    $minLag     = [Expression]::Property($batch, 'MinLag')
    $maxLag     = [Expression]::Property($batch, 'MaxLag')
    $minF0Hz    = [Expression]::Property($batch, 'MinF0Hz')
    $maxF0Hz    = [Expression]::Property($batch, 'MaxF0Hz')

    # Local variables
    $f = [Expression]::Variable([int], 'f')
    $i = [Expression]::Variable([int], 'i')
    $b = [Expression]::Variable([int], 'b')
    $k = [Expression]::Variable([int], 'k')
    $j = [Expression]::Variable([int], 'j')
    $lag = [Expression]::Variable([int], 'lag')
    $start = [Expression]::Variable([int], 'start')
    $bins = [Expression]::Variable([int], 'bins')
    $zc = [Expression]::Variable([int], 'zc')
    $chosen = [Expression]::Variable([int], 'chosen')
    $specBins = [Expression]::Variable([int], 'specBins')

    $re = [Expression]::Variable([double[]], 're')
    $im = [Expression]::Variable([double[]], 'im')
    $nacBuf = [Expression]::Variable([double[]], 'nacBuf')
    $corr = [Expression]::Variable([double[]], 'corr')

    $mean = [Expression]::Variable([double], 'mean')
    $sumSq = [Expression]::Variable([double], 'sumSq')
    $peak = [Expression]::Variable([double], 'peak')
    $diffSq = [Expression]::Variable([double], 'diffSq')
    $prev = [Expression]::Variable([double], 'prev')
    $raw = [Expression]::Variable([double], 'raw')
    $av = [Expression]::Variable([double], 'av')
    $d = [Expression]::Variable([double], 'd')
    $rms = [Expression]::Variable([double], 'rms')
    $dbfs = [Expression]::Variable([double], 'dbfs')
    $crest = [Expression]::Variable([double], 'crest')
    $diffRatio = [Expression]::Variable([double], 'diffRatio')
    $zcrHz = [Expression]::Variable([double], 'zcrHz')
    $totalPow = [Expression]::Variable([double], 'totalPow')
    $lowPow = [Expression]::Variable([double], 'lowPow')
    $midPow = [Expression]::Variable([double], 'midPow')
    $highPow = [Expression]::Variable([double], 'highPow')
    $sibPow = [Expression]::Variable([double], 'sibPow')
    $midHighPow = [Expression]::Variable([double], 'midHighPow')
    $centNum = [Expression]::Variable([double], 'centNum')
    $logSum = [Expression]::Variable([double], 'logSum')
    $p = [Expression]::Variable([double], 'p')
    $freq = [Expression]::Variable([double], 'freq')
    $centroid = [Expression]::Variable([double], 'centroid')
    $spreadVar = [Expression]::Variable([double], 'spreadVar')
    $df = [Expression]::Variable([double], 'df')
    $spread = [Expression]::Variable([double], 'spread')
    $arithMean = [Expression]::Variable([double], 'arithMean')
    $geomMean = [Expression]::Variable([double], 'geomMean')
    $flatness = [Expression]::Variable([double], 'flatness')
    $high2kDb = [Expression]::Variable([double], 'high2kDb')
    $fluxDb = [Expression]::Variable([double], 'fluxDb')
    $highFluxDb = [Expression]::Variable([double], 'highFluxDb')
    $prevLogRms = [Expression]::Variable([double], 'prevLogRms')
    $prevHighDb = [Expression]::Variable([double], 'prevHighDb')
    $speechPeakDb = [Expression]::Variable([double], 'speechPeakDb')
    $noiseFloorDb = [Expression]::Variable([double], 'noiseFloorDb')
    $estF0 = [Expression]::Variable([double], 'estF0')
    $periodicity = [Expression]::Variable([double], 'periodicity')
    $nMean = [Expression]::Variable([double], 'nMean')
    $v = [Expression]::Variable([double], 'v')
    $peakCorr = [Expression]::Variable([double], 'peakCorr')
    $ca = [Expression]::Variable([double], 'ca')
    $cb = [Expression]::Variable([double], 'cb')
    $cc = [Expression]::Variable([double], 'cc')
    $den = [Expression]::Variable([double], 'den')
    $off = [Expression]::Variable([double], 'off')
    $hz = [Expression]::Variable([double], 'hz')

    $mAbs   = [Math].GetMethod('Abs', [Type[]]@([double]))
    $mSqrt  = [Math].GetMethod('Sqrt', [Type[]]@([double]))
    $mLog10 = [Math].GetMethod('Log10', [Type[]]@([double]))
    $mLog   = [Math].GetMethod('Log', [Type[]]@([double]))
    $mExp   = [Math].GetMethod('Exp', [Type[]]@([double]))
    $mMax   = [Math].GetMethod('Max', [Type[]]@([double], [double]))
    $mMin   = [Math].GetMethod('Min', [Type[]]@([double], [double]))
    $mClear = [Array].GetMethod('Clear', [Type[]]@([Array], [int], [int]))

    function C($val) { [Expression]::Constant($val) }
    function ForRange($var, $lo, $hiExpr, $stmts) {
        $brk = [Expression]::Label()
        [Expression]::Block(
            [Expression]::Assign($var, $lo),
            [Expression]::Loop(
                [Expression]::IfThenElse(
                    [Expression]::LessThan($var, $hiExpr),
                    [Expression]::Block(@($stmts) + @([Expression]::PostIncrementAssign($var))),
                    [Expression]::Break($brk)
                ),
                $brk
            )
        )
    }

    $meanLoop = ForRange $i (C 0) $winSamples @(
        [Expression]::AddAssign($mean, [Expression]::Convert([Expression]::ArrayIndex($samples, [Expression]::Add($start, $i)), [double]))
    )

    $winLoop = ForRange $i (C 0) $winSamples @(
        [Expression]::Assign($raw, [Expression]::Convert([Expression]::ArrayIndex($samples, [Expression]::Add($start, $i)), [double])),
        [Expression]::AddAssign($sumSq, [Expression]::Multiply($raw, $raw)),
        [Expression]::Assign($av, [Expression]::Call($mAbs, $raw)),
        [Expression]::IfThen([Expression]::GreaterThan($av, $peak), [Expression]::Assign($peak, $av)),
        [Expression]::IfThen([Expression]::GreaterThan($i, (C 0)), [Expression]::Block(
            [Expression]::IfThen(
                [Expression]::OrElse(
                    [Expression]::AndAlso([Expression]::GreaterThanOrEqual($raw, (C 0.0)), [Expression]::LessThan($prev, (C 0.0))),
                    [Expression]::AndAlso([Expression]::LessThan($raw, (C 0.0)), [Expression]::GreaterThanOrEqual($prev, (C 0.0)))
                ),
                [Expression]::PostIncrementAssign($zc)
            ),
            [Expression]::Assign($d, [Expression]::Subtract($raw, $prev)),
            [Expression]::AddAssign($diffSq, [Expression]::Multiply($d, $d))
        )),
        [Expression]::Assign($prev, $raw),
        [Expression]::Assign([Expression]::ArrayAccess($re, $i), [Expression]::Multiply([Expression]::Subtract($raw, $mean), [Expression]::ArrayIndex($hann, $i)))
    )

    $specLoop = ForRange $b (C 1) $bins @(
        [Expression]::Assign($p, [Expression]::Add(
            [Expression]::Multiply([Expression]::ArrayIndex($re, $b), [Expression]::ArrayIndex($re, $b)),
            [Expression]::Multiply([Expression]::ArrayIndex($im, $b), [Expression]::ArrayIndex($im, $b))
        )),
        [Expression]::Assign($freq, [Expression]::Multiply([Expression]::Convert($b, [double]), $binHz)),
        [Expression]::AddAssign($totalPow, $p),
        [Expression]::AddAssign($centNum, [Expression]::Multiply($freq, $p)),
        [Expression]::AddAssign($logSum, [Expression]::Call($mLog, [Expression]::Call($mMax, $p, (C 1e-24)))),
        [Expression]::PostIncrementAssign($specBins),
        [Expression]::IfThenElse(
            [Expression]::LessThan($freq, (C 1000.0)),
            [Expression]::AddAssign($lowPow, $p),
            [Expression]::IfThenElse(
                [Expression]::LessThan($freq, (C 4000.0)),
                [Expression]::AddAssign($midPow, $p),
                [Expression]::AddAssign($highPow, $p)
            )
        ),
        [Expression]::IfThen(
            [Expression]::AndAlso([Expression]::GreaterThanOrEqual($freq, (C 5000.0)), [Expression]::LessThanOrEqual($freq, (C 10500.0))),
            [Expression]::AddAssign($sibPow, $p)
        ),
        [Expression]::IfThen(
            [Expression]::AndAlso([Expression]::GreaterThanOrEqual($freq, (C 2000.0)), [Expression]::LessThanOrEqual($freq, (C 4500.0))),
            [Expression]::AddAssign($midHighPow, $p)
        )
    )

    $spreadLoop = ForRange $b (C 1) $bins @(
        [Expression]::Assign($p, [Expression]::Add(
            [Expression]::Multiply([Expression]::ArrayIndex($re, $b), [Expression]::ArrayIndex($re, $b)),
            [Expression]::Multiply([Expression]::ArrayIndex($im, $b), [Expression]::ArrayIndex($im, $b))
        )),
        [Expression]::Assign($df, [Expression]::Subtract([Expression]::Multiply([Expression]::Convert($b, [double]), $binHz), $centroid)),
        [Expression]::AddAssign($spreadVar, [Expression]::Multiply([Expression]::Multiply($df, $df), $p))
    )

    $decimInner = ForRange $j (C 0) $nacStep @(
        [Expression]::AddAssign($v, [Expression]::Convert([Expression]::ArrayIndex($samples, [Expression]::Add([Expression]::Add($start, [Expression]::Multiply($k, $nacStep)), $j)), [double]))
    )
    $decimLoop = ForRange $k (C 0) $nacLen @(
        [Expression]::Assign($v, (C 0.0)),
        $decimInner,
        [Expression]::Assign([Expression]::ArrayAccess($nacBuf, $k), [Expression]::Divide($v, [Expression]::Convert($nacStep, [double]))),
        [Expression]::AddAssign($nMean, [Expression]::ArrayIndex($nacBuf, $k))
    )
    $subMeanLoop = ForRange $k (C 0) $nacLen @(
        [Expression]::SubtractAssign([Expression]::ArrayAccess($nacBuf, $k), $nMean)
    )
    $lagLoop = ForRange $lag ([Expression]::Subtract($minLag, (C 1))) ([Expression]::Add($maxLag, (C 2))) @(
        [Expression]::Assign([Expression]::ArrayAccess($corr, $lag), [Expression]::Invoke($nacFn, $nacBuf, $nacLen, $lag)),
        [Expression]::IfThen(
            [Expression]::AndAlso(
                [Expression]::AndAlso([Expression]::GreaterThanOrEqual($lag, $minLag), [Expression]::LessThanOrEqual($lag, $maxLag)),
                [Expression]::GreaterThan([Expression]::ArrayIndex($corr, $lag), $peakCorr)
            ),
            [Expression]::Assign($peakCorr, [Expression]::ArrayIndex($corr, $lag))
        )
    )
    $brkChoose = [Expression]::Label()
    $chooseLoop = [Expression]::Block(
        [Expression]::Assign($lag, $minLag),
        [Expression]::Loop(
            [Expression]::IfThenElse(
                [Expression]::LessThanOrEqual($lag, $maxLag),
                [Expression]::Block(
                    [Expression]::IfThen(
                        [Expression]::AndAlso(
                            [Expression]::GreaterThanOrEqual([Expression]::ArrayIndex($corr, $lag), [Expression]::Multiply((C 0.9), $peakCorr)),
                            [Expression]::AndAlso(
                                [Expression]::GreaterThanOrEqual([Expression]::ArrayIndex($corr, $lag), [Expression]::ArrayIndex($corr, [Expression]::Subtract($lag, (C 1)))),
                                [Expression]::GreaterThanOrEqual([Expression]::ArrayIndex($corr, $lag), [Expression]::ArrayIndex($corr, [Expression]::Add($lag, (C 1))))
                            )
                        ),
                        [Expression]::Block([Expression]::Assign($chosen, $lag), [Expression]::Break($brkChoose))
                    ),
                    [Expression]::PostIncrementAssign($lag)
                ),
                [Expression]::Break($brkChoose)
            ),
            $brkChoose
        )
    )

    $nacBlock = [Expression]::IfThen(
        [Expression]::AndAlso([Expression]::GreaterThanOrEqual($rms, (C 0.002)), [Expression]::GreaterThan($maxLag, $minLag)),
        [Expression]::Block(
            [Expression]::Assign($nMean, (C 0.0)),
            $decimLoop,
            [Expression]::Assign($nMean, [Expression]::Divide($nMean, [Expression]::Convert($nacLen, [double]))),
            $subMeanLoop,
            [Expression]::Assign($peakCorr, (C (-1.0))),
            $lagLoop,
            [Expression]::IfThen([Expression]::GreaterThan($peakCorr, (C 0.0)), [Expression]::Block(
                [Expression]::Assign($periodicity, $peakCorr),
                [Expression]::Assign($chosen, (C 0)),
                $chooseLoop,
                [Expression]::IfThen([Expression]::GreaterThan($chosen, (C 0)), [Expression]::Block(
                    [Expression]::Assign($ca, [Expression]::ArrayIndex($corr, [Expression]::Subtract($chosen, (C 1)))),
                    [Expression]::Assign($cb, [Expression]::ArrayIndex($corr, $chosen)),
                    [Expression]::Assign($cc, [Expression]::ArrayIndex($corr, [Expression]::Add($chosen, (C 1)))),
                    [Expression]::Assign($den, [Expression]::Add([Expression]::Subtract($ca, [Expression]::Multiply((C 2.0), $cb)), $cc)),
                    [Expression]::Assign($off, [Expression]::Condition(
                        [Expression]::GreaterThan([Expression]::Call($mAbs, $den), (C 1e-12)),
                        [Expression]::Call($mMax, (C (-0.5)), [Expression]::Call($mMin, (C 0.5), [Expression]::Divide([Expression]::Multiply((C 0.5), [Expression]::Subtract($ca, $cc)), $den))),
                        (C 0.0)
                    )),
                    [Expression]::Assign($hz, [Expression]::Divide($nacRate, [Expression]::Add([Expression]::Convert($chosen, [double]), $off))),
                    [Expression]::IfThen(
                        [Expression]::AndAlso([Expression]::GreaterThanOrEqual($hz, $minF0Hz), [Expression]::LessThanOrEqual($hz, $maxF0Hz)),
                        [Expression]::Assign($estF0, $hz)
                    )
                ))
            ))
        )
    )

    function SetOut($prop, $valExpr, $type) {
        [Expression]::Assign([Expression]::ArrayAccess([Expression]::Property($batch, $prop), $f), [Expression]::Convert($valExpr, $type))
    }

    $frameLoop = ForRange $f (C 0) $frameCount @(
        [Expression]::Assign($start, [Expression]::Multiply($f, $hopSamples)),
        [Expression]::Assign($sumSq, (C 0.0)),
        [Expression]::Assign($peak, (C 0.0)),
        [Expression]::Assign($zc, (C 0)),
        [Expression]::Assign($diffSq, (C 0.0)),
        [Expression]::Assign($mean, (C 0.0)),
        $meanLoop,
        [Expression]::Assign($mean, [Expression]::Divide($mean, [Expression]::Convert($winSamples, [double]))),
        [Expression]::Call($mClear, [Expression]::Convert($re, [Array]), (C 0), $nFft),
        [Expression]::Call($mClear, [Expression]::Convert($im, [Array]), (C 0), $nFft),
        [Expression]::Assign($prev, (C 0.0)),
        $winLoop,
        [Expression]::Assign($rms, [Expression]::Call($mSqrt, [Expression]::Divide($sumSq, [Expression]::Convert($winSamples, [double])))),
        [Expression]::Assign($dbfs, [Expression]::Condition(
            [Expression]::GreaterThan($rms, (C 1e-12)),
            [Expression]::Multiply((C 20.0), [Expression]::Call($mLog10, $rms)),
            (C (-120.0))
        )),
        [Expression]::IfThen([Expression]::GreaterThan($dbfs, $speechPeakDb), [Expression]::Assign($speechPeakDb, $dbfs)),
        [Expression]::IfThen([Expression]::LessThan($dbfs, $noiseFloorDb), [Expression]::Assign($noiseFloorDb, $dbfs)),
        [Expression]::Assign($crest, [Expression]::Condition([Expression]::GreaterThan($rms, (C 1e-12)), [Expression]::Divide($peak, $rms), (C 0.0))),
        [Expression]::Assign($diffRatio, [Expression]::Condition([Expression]::GreaterThan($sumSq, (C 1e-18)), [Expression]::Divide($diffSq, $sumSq), (C 0.0))),
        [Expression]::Assign($zcrHz, [Expression]::Divide([Expression]::Divide([Expression]::Convert($zc, [double]), (C 2.0)), $winSec)),

        [Expression]::Invoke($fftFn, $re, $im, $cosT, $sinT, $nFft),
        [Expression]::Assign($totalPow, (C 0.0)),
        [Expression]::Assign($lowPow, (C 0.0)),
        [Expression]::Assign($midPow, (C 0.0)),
        [Expression]::Assign($highPow, (C 0.0)),
        [Expression]::Assign($sibPow, (C 0.0)),
        [Expression]::Assign($midHighPow, (C 0.0)),
        [Expression]::Assign($centNum, (C 0.0)),
        [Expression]::Assign($logSum, (C 0.0)),
        [Expression]::Assign($specBins, (C 0)),
        $specLoop,
        [Expression]::Assign($centroid, [Expression]::Condition([Expression]::GreaterThan($totalPow, (C 1e-24)), [Expression]::Divide($centNum, $totalPow), (C 0.0))),
        [Expression]::Assign($spreadVar, (C 0.0)),
        [Expression]::IfThen([Expression]::GreaterThan($totalPow, (C 1e-24)), [Expression]::Block(
            $spreadLoop,
            [Expression]::Assign($spreadVar, [Expression]::Divide($spreadVar, $totalPow))
        )),
        [Expression]::Assign($spread, [Expression]::Call($mSqrt, $spreadVar)),
        [Expression]::Assign($arithMean, [Expression]::Condition([Expression]::GreaterThan($specBins, (C 0)), [Expression]::Divide($totalPow, [Expression]::Convert($specBins, [double])), (C 1e-24))),
        [Expression]::Assign($geomMean, [Expression]::Condition([Expression]::GreaterThan($specBins, (C 0)), [Expression]::Call($mExp, [Expression]::Divide($logSum, [Expression]::Convert($specBins, [double]))), (C 1e-24))),
        [Expression]::Assign($flatness, [Expression]::Condition([Expression]::GreaterThan($arithMean, (C 1e-24)), [Expression]::Call($mMin, (C 1.0), [Expression]::Divide($geomMean, $arithMean)), (C 0.0))),

        [Expression]::Assign($high2kDb, [Expression]::Multiply((C 10.0), [Expression]::Call($mLog10, [Expression]::Call($mMax, [Expression]::Add($highPow, $midHighPow), (C 1e-24))))),
        [Expression]::Assign($fluxDb, [Expression]::Condition([Expression]::Equal($f, (C 0)), (C 0.0), [Expression]::Subtract($dbfs, $prevLogRms))),
        [Expression]::Assign($highFluxDb, [Expression]::Condition([Expression]::Equal($f, (C 0)), (C 0.0), [Expression]::Subtract($high2kDb, $prevHighDb))),
        [Expression]::Assign($prevLogRms, $dbfs),
        [Expression]::Assign($prevHighDb, $high2kDb),

        [Expression]::Assign($estF0, (C 0.0)),
        [Expression]::Assign($periodicity, (C 0.0)),
        $nacBlock,

        (SetOut 'Rms' $rms ([float])),
        (SetOut 'Dbfs' $dbfs ([float])),
        (SetOut 'Peak' $peak ([float])),
        (SetOut 'CrestFactor' $crest ([float])),
        (SetOut 'ZeroCrossings' $zc ([int])),
        (SetOut 'ZcrHz' $zcrHz ([float])),
        (SetOut 'DiffRatio' $diffRatio ([float])),
        (SetOut 'EstimatedF0Hz' $estF0 ([float])),
        (SetOut 'Periodicity' $periodicity ([float])),
        [Expression]::IfThen([Expression]::GreaterThan($totalPow, (C 1e-24)), [Expression]::Block(
            (SetOut 'BandLowRatio' ([Expression]::Divide($lowPow, $totalPow)) ([float])),
            (SetOut 'BandMidRatio' ([Expression]::Divide($midPow, $totalPow)) ([float])),
            (SetOut 'BandHighRatio' ([Expression]::Divide($highPow, $totalPow)) ([float])),
            (SetOut 'BandSibilantRatio' ([Expression]::Divide($sibPow, $totalPow)) ([float])),
            (SetOut 'BandMidHighRatio' ([Expression]::Divide($midHighPow, $totalPow)) ([float]))
        )),
        (SetOut 'SpectralCentroidHz' $centroid ([float])),
        (SetOut 'SpectralSpreadHz' $spread ([float])),
        (SetOut 'SpectralFlatness' $flatness ([float])),
        (SetOut 'LogEnergyFluxDb' $fluxDb ([float])),
        (SetOut 'HighBandFluxDb' $highFluxDb ([float]))
    )

    $body = [Expression]::Block(
        [ParameterExpression[]]@(
            $f, $i, $b, $k, $j, $lag, $start, $bins, $zc, $chosen, $specBins,
            $re, $im, $nacBuf, $corr,
            $mean, $sumSq, $peak, $diffSq, $prev, $raw, $av, $d, $rms, $dbfs, $crest, $diffRatio, $zcrHz,
            $totalPow, $lowPow, $midPow, $highPow, $sibPow, $midHighPow, $centNum, $logSum, $p, $freq,
            $centroid, $spreadVar, $df, $spread, $arithMean, $geomMean, $flatness,
            $high2kDb, $fluxDb, $highFluxDb, $prevLogRms, $prevHighDb, $speechPeakDb, $noiseFloorDb,
            $estF0, $periodicity, $nMean, $v, $peakCorr, $ca, $cb, $cc, $den, $off, $hz
        ),
        [Expression]::Assign($bins, [Expression]::Add([Expression]::RightShift($nFft, (C 1)), (C 1))),
        [Expression]::Assign($re, [Expression]::NewArrayBounds([double], $nFft)),
        [Expression]::Assign($im, [Expression]::NewArrayBounds([double], $nFft)),
        [Expression]::Assign($nacBuf, [Expression]::NewArrayBounds([double], $nacLen)),
        [Expression]::Assign($corr, [Expression]::NewArrayBounds([double], [Expression]::Add($maxLag, (C 2)))),
        [Expression]::Assign($prevLogRms, (C (-120.0))),
        [Expression]::Assign($prevHighDb, (C (-120.0))),
        [Expression]::Assign($speechPeakDb, (C (-120.0))),
        [Expression]::Assign($noiseFloorDb, (C 0.0)),
        $frameLoop,
        [Expression]::Assign([Expression]::Property($batch, 'SpeechPeakDbfs'), [Expression]::Convert($speechPeakDb, [float])),
        [Expression]::Assign([Expression]::Property($batch, 'NoiseFloorDbfs'), [Expression]::Convert($noiseFloorDb, [float])),
        [Expression]::Empty()
    )

    $delegateType = [System.Linq.Expressions.Expression]::GetActionType(@(
        [float[]], [int], [double[]], [double[]], [double[]],
        [Action[double[], double[], double[], double[], int]], [Func[double[], int, int, double]], [StudentAcousticFrameBatch]
    ))
    [Expression]::Lambda($delegateType, $body, [ParameterExpression[]]@(
        $samples, $frameCount, $hann, $cosT, $sinT, $fftFn, $nacFn, $batch
    )).Compile()
}

$script:FftKernel = New-StudentRadix2FftKernel
$script:NacKernel = New-StudentNacKernel
$script:FrameBatchKernel = New-StudentFrameBatchKernel

function Read-StudentPcmWave {
    param([Parameter(Mandatory)][string] $Path)
    $resolved = (Resolve-Path -LiteralPath $Path).Path
    $r = [IO.BinaryReader]::new([IO.File]::OpenRead($resolved))
    try {
        if ([Text.Encoding]::ASCII.GetString($r.ReadBytes(4)) -cne 'RIFF') { throw "Expected RIFF WAV: $resolved" }
        $null = $r.ReadUInt32()
        if ([Text.Encoding]::ASCII.GetString($r.ReadBytes(4)) -cne 'WAVE') { throw "Expected WAVE header: $resolved" }
        [int]$fmt = 0; [int]$channels = 0; [int]$sampleRate = 0; [int]$bits = 0; [byte[]]$data = $null
        while ($r.BaseStream.Position + 8 -le $r.BaseStream.Length) {
            $kind = [Text.Encoding]::ASCII.GetString($r.ReadBytes(4))
            [long]$size = $r.ReadUInt32()
            [long]$end = $r.BaseStream.Position + $size
            if ($end -gt $r.BaseStream.Length -or $size -gt [int]::MaxValue) { throw "Invalid WAV chunk in $resolved" }
            if ($kind -ceq 'fmt ') {
                if ($size -lt 16) { throw "Short fmt chunk in $resolved" }
                $fmt = $r.ReadUInt16()
                $channels = $r.ReadUInt16()
                $sampleRate = $r.ReadInt32()
                $null = $r.ReadInt32()
                $null = $r.ReadUInt16()
                $bits = $r.ReadUInt16()
            } elseif ($kind -ceq 'data') {
                $data = $r.ReadBytes([int]$size)
            }
            $r.BaseStream.Position = $end + ($size % 2)
        }
        if ($channels -lt 1 -or $sampleRate -lt 8000 -or $sampleRate -gt 96000 -or $null -eq $data) {
            throw "Unsupported WAV format in $resolved (channels=$channels, rate=$sampleRate)"
        }
        [float[]]$pcm = $null
        if ($fmt -eq 1 -and $bits -eq 16 -and ($data.Length % (2 * $channels)) -eq 0) {
            $frames = [int]($data.Length / (2 * $channels))
            $pcm = [float[]]::new($frames)
            if ($channels -eq 1) {
                for ($i = 0; $i -lt $frames; $i++) {
                    $pcm[$i] = [float]([BitConverter]::ToInt16($data, 2 * $i) / 32768.0)
                }
            } else {
                for ($i = 0; $i -lt $frames; $i++) {
                    $acc = 0.0
                    for ($c = 0; $c -lt $channels; $c++) {
                        $acc += [BitConverter]::ToInt16($data, 2 * ($i * $channels + $c)) / 32768.0
                    }
                    $pcm[$i] = [float]($acc / $channels)
                }
            }
        } elseif ($fmt -eq 3 -and $bits -eq 32 -and ($data.Length % (4 * $channels)) -eq 0) {
            $frames = [int]($data.Length / (4 * $channels))
            $pcm = [float[]]::new($frames)
            if ($channels -eq 1) {
                [Buffer]::BlockCopy($data, 0, $pcm, 0, $data.Length)
            } else {
                for ($i = 0; $i -lt $frames; $i++) {
                    $acc = 0.0
                    for ($c = 0; $c -lt $channels; $c++) {
                        $acc += [BitConverter]::ToSingle($data, 4 * ($i * $channels + $c))
                    }
                    $pcm[$i] = [float]($acc / $channels)
                }
            }
        } else {
            throw "Unsupported WAV encoding (fmt=$fmt, bits=$bits) in $resolved"
        }
        foreach ($v in $pcm) {
            if (-not [float]::IsFinite($v)) { throw "Nonfinite sample in $resolved" }
        }
        return [pscustomobject]@{
            Path = $resolved
            SampleRate = $sampleRate
            Samples = $pcm
        }
    } finally { $r.Dispose() }
}

function Invoke-StudentAcousticClassification {
    param(
        [Parameter(Mandatory)][StudentAcousticFrame[]] $Frames,
        [Parameter(Mandatory)][StudentAcousticObserverConfig] $Config,
        [Parameter(Mandatory)][float] $SpeechPeakDbfs
    )
    $silenceFloor = [Math]::Max($Config.SilenceDbfsThreshold, $SpeechPeakDbfs + $Config.MinSpeechRelativeDb)
    $events = [Collections.Generic.List[StudentAcousticEvent]]::new()
    $curKind = [StudentAcousticClass]::Silence
    $curStart = -1

    for ($f = 0; $f -lt $Frames.Length; $f++) {
        $fr = $Frames[$f]
        $cls = [StudentAcousticClass]::Uncertain
        $conf = 0.0
        $reject = ''

        if ($fr.Dbfs -lt $silenceFloor) {
            $cls = [StudentAcousticClass]::Silence
            $margin = ($silenceFloor - $fr.Dbfs) / 18.0
            $conf = [float][Math]::Min(1.0, [Math]::Max(0.5, 0.5 + 0.5 * $margin))
            $reject = 'BelowAbsoluteOrRelativeFloor'
        } else {
            # Voiced sonorant (vowel / nasal / approximant)
            $isVoiced = ($fr.Periodicity -ge $Config.VoicingPeriodicityThreshold) -and ($fr.BandLowRatio + $fr.BandMidRatio -ge 0.55)
            # Stop release / transient burst: sharp upward energy jump + high crest or strong high-band jump
            $isStopBurst = ($fr.LogEnergyFluxDb -ge $Config.StopFluxDbThreshold) -and
                           ($fr.Periodicity -lt $Config.VoicingPeriodicityThreshold) -and
                           ($fr.CrestFactor -ge $Config.StopCrestThreshold -or $fr.HighBandFluxDb -ge ($Config.StopFluxDbThreshold + 2.0))
            # Sibilant fricative (S, Z, SH): concentrated 5-10.5 kHz energy, high centroid, strong relative level, aperiodic (or voiced Z)
            $isSibilant = ($fr.BandHighRatio -ge $Config.SibilantHighBandThreshold) -and
                          ($fr.BandSibilantRatio -ge $Config.SibilantBandRatioThreshold) -and
                          ($fr.SpectralCentroidHz -ge $Config.SibilantCentroidMinHz) -and
                          ($fr.Dbfs -ge ($SpeechPeakDbfs + $Config.SibilantMinRelativeDb)) -and
                          ($fr.Periodicity -lt $Config.FricativeMaxPeriodicity -or ($fr.BandSibilantRatio -ge 0.55 -and $fr.BandLowRatio -lt 0.30))
            # Non-sibilant fricative (F, TH, H): aperiodic, broad/flat spectrum, lower centroid or weaker sibilant concentration
            $isNonSibilantFric = (-not $isSibilant) -and
                                 ($fr.Periodicity -lt $Config.FricativeMaxPeriodicity) -and
                                 ($fr.SpectralFlatness -ge 0.12 -or $fr.BandHighRatio -ge 0.20)

            if ($isStopBurst) {
                $cls = [StudentAcousticClass]::StopRelease
                $conf = [float][Math]::Min(1.0, 0.5 + ($fr.LogEnergyFluxDb - $Config.StopFluxDbThreshold) / 20.0)
            } elseif ($isSibilant) {
                $cls = [StudentAcousticClass]::FricativeSibilant
                $cHigh = [Math]::Min(1.0, ($fr.BandHighRatio - $Config.SibilantHighBandThreshold) / 0.35 + 0.5)
                $cCent = [Math]::Min(1.0, ($fr.SpectralCentroidHz - $Config.SibilantCentroidMinHz) / 3000.0 + 0.5)
                $conf = [float][Math]::Min(1.0, 0.5 * ($cHigh + $cCent))
            } elseif ($isVoiced) {
                $cls = [StudentAcousticClass]::VowelNasal
                $conf = [float][Math]::Min(1.0, ($fr.Periodicity - $Config.VoicingPeriodicityThreshold) / (1.0 - $Config.VoicingPeriodicityThreshold) * 0.5 + 0.5)
            } elseif ($isNonSibilantFric) {
                $cls = [StudentAcousticClass]::FricativeNonSibilant
                $conf = [float][Math]::Min(1.0, 0.45 + 0.4 * $fr.SpectralFlatness)
            } else {
                $cls = [StudentAcousticClass]::Uncertain
                $conf = [float]0.35
                $reject = 'AmbiguousAcousticFeatures'
            }
        }

        $fr.PredictedClass = $cls
        $fr.Confidence = $conf
        $fr.RejectReason = $reject

        if ($cls -ne $curKind) {
            if ($curStart -ge 0 -and $curKind -ne [StudentAcousticClass]::Silence -and $curKind -ne [StudentAcousticClass]::Uncertain) {
                $events.Add((New-StudentAcousticEvent -Frames $Frames -StartFrame $curStart -EndFrame ($f - 1) -Kind $curKind))
            }
            $curKind = $cls
            $curStart = $f
        }
    }
    if ($curStart -ge 0 -and $curKind -ne [StudentAcousticClass]::Silence -and $curKind -ne [StudentAcousticClass]::Uncertain) {
        $events.Add((New-StudentAcousticEvent -Frames $Frames -StartFrame $curStart -EndFrame ($Frames.Length - 1) -Kind $curKind))
    }
    return $events.ToArray()
}

function New-StudentAcousticEvent {
    param(
        [StudentAcousticFrame[]] $Frames,
        [int] $StartFrame,
        [int] $EndFrame,
        [StudentAcousticClass] $Kind
    )
    $count = $EndFrame - $StartFrame + 1
    $peakDb = [float]-120.0
    $sumDb = 0.0; $sumCent = 0.0; $sumSib = 0.0; $sumPer = 0.0; $maxConf = [float]0.0
    for ($i = $StartFrame; $i -le $EndFrame; $i++) {
        $fr = $Frames[$i]
        if ($fr.Dbfs -gt $peakDb) { $peakDb = $fr.Dbfs }
        $sumDb += $fr.Dbfs
        $sumCent += $fr.SpectralCentroidHz
        $sumSib += $fr.BandSibilantRatio
        $sumPer += $fr.Periodicity
        if ($fr.Confidence -gt $maxConf) { $maxConf = $fr.Confidence }
    }
    $ev = [StudentAcousticEvent]::new()
    $ev.Kind = $Kind
    $ev.StartFrame = $StartFrame
    $ev.EndFrame = $EndFrame
    $ev.StartSeconds = $Frames[$StartFrame].StartSeconds
    $ev.EndSeconds = $Frames[$EndFrame].EndSeconds
    $ev.DurationSeconds = $ev.EndSeconds - $ev.StartSeconds
    $ev.PeakDbfs = $peakDb
    $ev.MeanDbfs = [float]($sumDb / $count)
    $ev.MeanCentroidHz = [float]($sumCent / $count)
    $ev.MeanSibilantRatio = [float]($sumSib / $count)
    $ev.MeanPeriodicity = [float]($sumPer / $count)
    $ev.MaxConfidence = $maxConf
    return $ev
}

function Measure-StudentAcousticWave {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][float[]] $Samples,
        [Parameter(Mandatory)][int] $SampleRate,
        [string] $SourcePath = '',
        [StudentAcousticObserverConfig] $Config = [StudentAcousticObserverConfig]::new()
    )
    if ($SampleRate -lt 16000) {
        throw "Native rate >= 16000 Hz required to preserve high-frequency frication evidence (got $SampleRate Hz)."
    }
    $winSamples = [int][Math]::Round($Config.WindowSeconds * $SampleRate)
    $hopSamples = [int][Math]::Round($Config.HopSeconds * $SampleRate)
    $nFft = $Config.FftSize
    while ($nFft -lt $winSamples) { $nFft *= 2 }
    if ($winSamples -lt 64 -or $hopSamples -lt 16) {
        throw "Invalid window/hop geometry: win=$winSamples, hop=$hopSamples"
    }
    $bins = ($nFft / 2) + 1
    $binHz = [double]$SampleRate / $nFft

    # Precompute Hann window and FFT twiddle tables
    $hann = [double[]]::new($winSamples)
    for ($i = 0; $i -lt $winSamples; $i++) {
        $hann[$i] = 0.5 * (1.0 - [Math]::Cos(2.0 * [Math]::PI * $i / ($winSamples - 1)))
    }
    $cosT = [double[]]::new($nFft / 2)
    $sinT = [double[]]::new($nFft / 2)
    for ($i = 0; $i -lt $nFft / 2; $i++) {
        $angle = -2.0 * [Math]::PI * $i / $nFft
        $cosT[$i] = [Math]::Cos($angle)
        $sinT[$i] = [Math]::Sin($angle)
    }

    # Pitch NAC geometry (decimate by integer factor to ~8-12 kHz for stable autocorrelation)
    $nacStep = [Math]::Max(1, [int][Math]::Floor($SampleRate / 8000.0))
    $nacRate = $SampleRate / [double]$nacStep
    $nacLen = [int][Math]::Floor($winSamples / $nacStep)
    $minLag = [Math]::Max(2, [int][Math]::Floor($nacRate / $Config.MaxF0Hz))
    $maxLag = [Math]::Min($nacLen - 3, [int][Math]::Ceiling($nacRate / $Config.MinF0Hz))

    $frameCount = if ($Samples.Length -ge $winSamples) {
        1 + [int][Math]::Floor(($Samples.Length - $winSamples) / $hopSamples)
    } else { 0 }
    $frames = [StudentAcousticFrame[]]::new($frameCount)

    $batch = [StudentAcousticFrameBatch]@{
        WinSamples = $winSamples
        HopSamples = $hopSamples
        NFft = $nFft
        BinHz = $binHz
        WindowSeconds = $Config.WindowSeconds
        NacStep = $nacStep
        NacRate = $nacRate
        NacLen = $nacLen
        MinLag = $minLag
        MaxLag = $maxLag
        MinF0Hz = $Config.MinF0Hz
        MaxF0Hz = $Config.MaxF0Hz
        Rms = [float[]]::new($frameCount)
        Dbfs = [float[]]::new($frameCount)
        Peak = [float[]]::new($frameCount)
        CrestFactor = [float[]]::new($frameCount)
        ZeroCrossings = [int[]]::new($frameCount)
        ZcrHz = [float[]]::new($frameCount)
        DiffRatio = [float[]]::new($frameCount)
        EstimatedF0Hz = [float[]]::new($frameCount)
        Periodicity = [float[]]::new($frameCount)
        BandLowRatio = [float[]]::new($frameCount)
        BandMidRatio = [float[]]::new($frameCount)
        BandHighRatio = [float[]]::new($frameCount)
        BandSibilantRatio = [float[]]::new($frameCount)
        BandMidHighRatio = [float[]]::new($frameCount)
        SpectralCentroidHz = [float[]]::new($frameCount)
        SpectralSpreadHz = [float[]]::new($frameCount)
        SpectralFlatness = [float[]]::new($frameCount)
        LogEnergyFluxDb = [float[]]::new($frameCount)
        HighBandFluxDb = [float[]]::new($frameCount)
    }

    if ($frameCount -gt 0) {
        $script:FrameBatchKernel.Invoke(
            $Samples, $frameCount, $hann, $cosT, $sinT, $script:FftKernel, $script:NacKernel, $batch
        )
    }
    $speechPeakDb = $batch.SpeechPeakDbfs
    $noiseFloorDb = $batch.NoiseFloorDbfs

    for ($f = 0; $f -lt $frameCount; $f++) {
        $start = $f * $hopSamples
        $fr = [StudentAcousticFrame]::new()
        $fr.FrameIndex = $f
        $fr.StartSeconds = $start / [double]$SampleRate
        $fr.EndSeconds = ($start + $winSamples) / [double]$SampleRate
        $fr.CenterSeconds = ($fr.StartSeconds + $fr.EndSeconds) * 0.5
        $fr.Rms = $batch.Rms[$f]
        $fr.Dbfs = $batch.Dbfs[$f]
        $fr.Peak = $batch.Peak[$f]
        $fr.CrestFactor = $batch.CrestFactor[$f]
        $fr.ZeroCrossings = $batch.ZeroCrossings[$f]
        $fr.ZcrHz = $batch.ZcrHz[$f]
        $fr.DiffRatio = $batch.DiffRatio[$f]
        $fr.EstimatedF0Hz = $batch.EstimatedF0Hz[$f]
        $fr.Periodicity = $batch.Periodicity[$f]
        $fr.BandLowRatio = $batch.BandLowRatio[$f]
        $fr.BandMidRatio = $batch.BandMidRatio[$f]
        $fr.BandHighRatio = $batch.BandHighRatio[$f]
        $fr.BandSibilantRatio = $batch.BandSibilantRatio[$f]
        $fr.BandMidHighRatio = $batch.BandMidHighRatio[$f]
        $fr.SpectralCentroidHz = $batch.SpectralCentroidHz[$f]
        $fr.SpectralSpreadHz = $batch.SpectralSpreadHz[$f]
        $fr.SpectralFlatness = $batch.SpectralFlatness[$f]
        $fr.LogEnergyFluxDb = $batch.LogEnergyFluxDb[$f]
        $fr.HighBandFluxDb = $batch.HighBandFluxDb[$f]
        $frames[$f] = $fr
    }

    $events = Invoke-StudentAcousticClassification -Frames $frames -Config $Config -SpeechPeakDbfs ([float]$speechPeakDb)

    $obs = [StudentAcousticObservation]::new()
    $obs.SourcePath = $SourcePath
    $obs.SampleRate = $SampleRate
    $obs.SampleCount = $Samples.Length
    $obs.DurationSeconds = $Samples.Length / [double]$SampleRate
    $obs.Config = $Config
    $obs.SpeechPeakDbfs = [float]$speechPeakDb
    $obs.NoiseFloorDbfs = [float]$noiseFloorDb
    $obs.Frames = $frames
    $obs.Events = $events
    return $obs
}

function Measure-StudentAcousticWaveReference {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][float[]] $Samples,
        [Parameter(Mandatory)][int] $SampleRate,
        [string] $SourcePath = '',
        [StudentAcousticObserverConfig] $Config = [StudentAcousticObserverConfig]::new()
    )
    if ($SampleRate -lt 16000) {
        throw "Native rate >= 16000 Hz required to preserve high-frequency frication evidence (got $SampleRate Hz)."
    }
    $winSamples = [int][Math]::Round($Config.WindowSeconds * $SampleRate)
    $hopSamples = [int][Math]::Round($Config.HopSeconds * $SampleRate)
    $nFft = $Config.FftSize
    while ($nFft -lt $winSamples) { $nFft *= 2 }
    if ($winSamples -lt 64 -or $hopSamples -lt 16) {
        throw "Invalid window/hop geometry: win=$winSamples, hop=$hopSamples"
    }
    $bins = ($nFft / 2) + 1
    $binHz = [double]$SampleRate / $nFft

    $hann = [double[]]::new($winSamples)
    for ($i = 0; $i -lt $winSamples; $i++) { $hann[$i] = 0.5 * (1.0 - [Math]::Cos(2.0 * [Math]::PI * $i / ($winSamples - 1))) }
    $cosT = [double[]]::new($nFft / 2); $sinT = [double[]]::new($nFft / 2)
    for ($i = 0; $i -lt $nFft / 2; $i++) { $a = -2.0 * [Math]::PI * $i / $nFft; $cosT[$i] = [Math]::Cos($a); $sinT[$i] = [Math]::Sin($a) }

    $nacStep = [Math]::Max(1, [int][Math]::Floor($SampleRate / 8000.0))
    $nacRate = $SampleRate / [double]$nacStep
    $nacLen = [int][Math]::Floor($winSamples / $nacStep)
    $minLag = [Math]::Max(2, [int][Math]::Floor($nacRate / $Config.MaxF0Hz))
    $maxLag = [Math]::Min($nacLen - 3, [int][Math]::Ceiling($nacRate / $Config.MinF0Hz))

    $frameCount = if ($Samples.Length -ge $winSamples) { 1 + [int][Math]::Floor(($Samples.Length - $winSamples) / $hopSamples) } else { 0 }
    $frames = [StudentAcousticFrame[]]::new($frameCount)
    $re = [double[]]::new($nFft); $im = [double[]]::new($nFft)
    $nacBuf = [double[]]::new($nacLen); $corr = [double[]]::new($maxLag + 2)
    $prevLogRms = -120.0; $prevHighDb = -120.0; $speechPeakDb = -120.0; $noiseFloorDb = 0.0

    for ($f = 0; $f -lt $frameCount; $f++) {
        $start = $f * $hopSamples
        $sumSq = 0.0; $peak = 0.0; $zc = 0; $diffSq = 0.0; $mean = 0.0
        for ($i = 0; $i -lt $winSamples; $i++) { $mean += [double]$Samples[$start + $i] }
        $mean /= $winSamples
        [Array]::Clear($re, 0, $nFft); [Array]::Clear($im, 0, $nFft)
        $prev = 0.0
        for ($i = 0; $i -lt $winSamples; $i++) {
            $raw = [double]$Samples[$start + $i]
            $sumSq += $raw * $raw
            $av = [Math]::Abs($raw)
            if ($av -gt $peak) { $peak = $av }
            if ($i -gt 0) {
                if (($raw -ge 0.0 -and $prev -lt 0.0) -or ($raw -lt 0.0 -and $prev -ge 0.0)) { $zc++ }
                $d = $raw - $prev; $diffSq += $d * $d
            }
            $prev = $raw
            $re[$i] = ($raw - $mean) * $hann[$i]
        }
        $rms = [Math]::Sqrt($sumSq / $winSamples)
        $dbfs = if ($rms -gt 1e-12) { 20.0 * [Math]::Log10($rms) } else { -120.0 }
        if ($dbfs -gt $speechPeakDb) { $speechPeakDb = $dbfs }
        if ($dbfs -lt $noiseFloorDb) { $noiseFloorDb = $dbfs }
        $crest = if ($rms -gt 1e-12) { $peak / $rms } else { 0.0 }
        $diffRatio = if ($sumSq -gt 1e-18) { $diffSq / $sumSq } else { 0.0 }
        $zcrHz = ($zc / 2.0) / $Config.WindowSeconds

        $script:FftKernel.Invoke($re, $im, $cosT, $sinT, $nFft)
        $totalPow = 0.0; $lowPow = 0.0; $midPow = 0.0; $highPow = 0.0; $sibPow = 0.0; $midHighPow = 0.0
        $centNum = 0.0; $logSum = 0.0; $specBins = 0
        for ($b = 1; $b -lt $bins; $b++) {
            $p = $re[$b] * $re[$b] + $im[$b] * $im[$b]
            $freq = $b * $binHz; $totalPow += $p; $centNum += $freq * $p
            $logSum += [Math]::Log([Math]::Max($p, 1e-24)); $specBins++
            if ($freq -lt 1000.0) { $lowPow += $p } elseif ($freq -lt 4000.0) { $midPow += $p } else { $highPow += $p }
            if ($freq -ge 5000.0 -and $freq -le 10500.0) { $sibPow += $p }
            if ($freq -ge 2000.0 -and $freq -le 4500.0) { $midHighPow += $p }
        }
        $centroid = if ($totalPow -gt 1e-24) { $centNum / $totalPow } else { 0.0 }
        $spreadVar = 0.0
        if ($totalPow -gt 1e-24) {
            for ($b = 1; $b -lt $bins; $b++) { $p = $re[$b] * $re[$b] + $im[$b] * $im[$b]; $df = ($b * $binHz) - $centroid; $spreadVar += $df * $df * $p }
            $spreadVar /= $totalPow
        }
        $spread = [Math]::Sqrt($spreadVar)
        $arithMean = if ($specBins -gt 0) { $totalPow / $specBins } else { 1e-24 }
        $geomMean = if ($specBins -gt 0) { [Math]::Exp($logSum / $specBins) } else { 1e-24 }
        $flatness = if ($arithMean -gt 1e-24) { [Math]::Min(1.0, $geomMean / $arithMean) } else { 0.0 }
        $high2kDb = 10.0 * [Math]::Log10([Math]::Max($highPow + $midHighPow, 1e-24))
        $fluxDb = if ($f -eq 0) { 0.0 } else { $dbfs - $prevLogRms }
        $highFluxDb = if ($f -eq 0) { 0.0 } else { $high2kDb - $prevHighDb }
        $prevLogRms = $dbfs; $prevHighDb = $high2kDb

        $estF0 = 0.0; $periodicity = 0.0
        if ($rms -ge 0.002 -and $maxLag -gt $minLag) {
            $nMean = 0.0
            for ($k = 0; $k -lt $nacLen; $k++) {
                $v = 0.0; $base = $start + $k * $nacStep
                for ($j = 0; $j -lt $nacStep; $j++) { $v += [double]$Samples[$base + $j] }
                $nacBuf[$k] = $v / $nacStep; $nMean += $nacBuf[$k]
            }
            $nMean /= $nacLen
            for ($k = 0; $k -lt $nacLen; $k++) { $nacBuf[$k] -= $nMean }
            $peakCorr = -1.0
            for ($lag = $minLag - 1; $lag -le $maxLag + 1; $lag++) {
                $corr[$lag] = $script:NacKernel.Invoke($nacBuf, $nacLen, $lag)
                if ($lag -ge $minLag -and $lag -le $maxLag -and $corr[$lag] -gt $peakCorr) { $peakCorr = $corr[$lag] }
            }
            if ($peakCorr -gt 0.0) {
                $periodicity = $peakCorr; $chosen = 0
                for ($lag = $minLag; $lag -le $maxLag; $lag++) {
                    if ($corr[$lag] -ge 0.9 * $peakCorr -and $corr[$lag] -ge $corr[$lag - 1] -and $corr[$lag] -ge $corr[$lag + 1]) { $chosen = $lag; break }
                }
                if ($chosen -gt 0) {
                    $a = $corr[$chosen - 1]; $b = $corr[$chosen]; $c = $corr[$chosen + 1]; $den = $a - 2.0 * $b + $c
                    $off = if ([Math]::Abs($den) -gt 1e-12) { [Math]::Max(-0.5, [Math]::Min(0.5, 0.5 * ($a - $c) / $den)) } else { 0.0 }
                    $hz = $nacRate / ($chosen + $off)
                    if ($hz -ge $Config.MinF0Hz -and $hz -le $Config.MaxF0Hz) { $estF0 = $hz }
                }
            }
        }
        $fr = [StudentAcousticFrame]::new()
        $fr.FrameIndex = $f; $fr.StartSeconds = $start / [double]$SampleRate; $fr.EndSeconds = ($start + $winSamples) / [double]$SampleRate
        $fr.CenterSeconds = ($fr.StartSeconds + $fr.EndSeconds) * 0.5
        $fr.Rms = [float]$rms; $fr.Dbfs = [float]$dbfs; $fr.Peak = [float]$peak; $fr.CrestFactor = [float]$crest
        $fr.ZeroCrossings = $zc; $fr.ZcrHz = [float]$zcrHz; $fr.DiffRatio = [float]$diffRatio
        $fr.EstimatedF0Hz = [float]$estF0; $fr.Periodicity = [float]$periodicity
        if ($totalPow -gt 1e-24) {
            $fr.BandLowRatio = [float]($lowPow / $totalPow); $fr.BandMidRatio = [float]($midPow / $totalPow)
            $fr.BandHighRatio = [float]($highPow / $totalPow); $fr.BandSibilantRatio = [float]($sibPow / $totalPow)
            $fr.BandMidHighRatio = [float]($midHighPow / $totalPow)
        }
        $fr.SpectralCentroidHz = [float]$centroid; $fr.SpectralSpreadHz = [float]$spread
        $fr.SpectralFlatness = [float]$flatness; $fr.LogEnergyFluxDb = [float]$fluxDb; $fr.HighBandFluxDb = [float]$highFluxDb
        $frames[$f] = $fr
    }
    $events = Invoke-StudentAcousticClassification -Frames $frames -Config $Config -SpeechPeakDbfs ([float]$speechPeakDb)
    $obs = [StudentAcousticObservation]::new()
    $obs.SourcePath = $SourcePath; $obs.SampleRate = $SampleRate; $obs.SampleCount = $Samples.Length
    $obs.DurationSeconds = $Samples.Length / [double]$SampleRate; $obs.Config = $Config
    $obs.SpeechPeakDbfs = [float]$speechPeakDb; $obs.NoiseFloorDbfs = [float]$noiseFloorDb
    $obs.Frames = $frames; $obs.Events = $events
    return $obs
}

function Open-StudentAcousticWaveObservation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string] $Path,
        [StudentAcousticObserverConfig] $Config = [StudentAcousticObserverConfig]::new()
    )
    $wav = Read-StudentPcmWave -Path $Path
    return Measure-StudentAcousticWave -Samples $wav.Samples -SampleRate $wav.SampleRate -SourcePath $wav.Path -Config $Config
}

Export-ModuleMember -Function Measure-StudentAcousticWave, Measure-StudentAcousticWaveReference, Open-StudentAcousticWaveObservation, Read-StudentPcmWave, Invoke-StudentAcousticClassification
