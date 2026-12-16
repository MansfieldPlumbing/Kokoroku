#requires -Version 7.7
<#
.SYNOPSIS
    Evaluates contextual duration weighting, shrinkage, and residual composition
    against disjoint pinned Kokoro teacher captures (no word-specific rules).
#>
param(
    [Parameter(Mandatory)][string] $IndexedRoot,
    [Parameter(Mandatory)][string] $CompiledAssembly,
    [Parameter(Mandatory)][string] $InputRepository,
    [string] $OutputCsv = (Join-Path $PSScriptRoot 'duration-confidence-receipt.csv'),
    [string] $WorkDir = (Join-Path $PSScriptRoot '../../build/duration-confidence')
)
$ErrorActionPreference = 'Stop'
[void][IO.Directory]::CreateDirectory($WorkDir)

. (Join-Path $PSScriptRoot '../../tools/Invoke-KokoroPrecomputedDecoder.ps1') `
    -Mode Library `
    -InputRepository $InputRepository `
    -OutputDirectory (Join-Path $WorkDir '_lib') `
    -CompiledAssembly $CompiledAssembly `
    -Seed 17
. (Join-Path $IndexedRoot 'faculty/Open-FastHeartFrontend.ps1') -heartRoot $IndexedRoot
. (Join-Path $IndexedRoot 'faculty/Prosody.ps1')

$heldOutTexts = @(
    'Time.', 'Times.', 'Need.', 'Needs.', 'See the ship.', 'Fee for four.', 'Keep it up.', 'More and more.',
    'I can see the moon.', 'Bring the warm pan.', 'She came home.', 'She has five cats.',
    'Please pass the keys.', 'The bus stops soon.', 'Take a deep breath.', 'Four dark cars.',
    'We need more time.'
)

$captures = foreach ($text in $heldOutTexts) {
    $res = $heartPronounce.Invoke($text)
    if (-not $res.Complete -or -not $res.KokoroPhones) { throw "OOV: $text" }
    $phones = [string]$res.KokoroPhones
    $sp = Invoke-OfflineSpeech -Phonemes $phones -Voice 'af_heart' -Speed 1.0
    [pscustomobject]@{
        Text = $text
        Phones = $phones
        Row = [ScoreRow]::new(('^' + $phones + '$'), $null, $null, $null)
        TeacherDurations = [int[]]$sp.Durations
    }
}

function Predict-DurationWithPolicy {
    param(
        $Model,
        [string[]]$Keys,
        [double]$LrDen,
        [double]$LrFactor,
        [double]$TDen,
        [int]$TMinN,
        [bool]$UseLR,
        [bool]$UseT,
        [bool]$UseB,
        [double]$BDen
    )
    $base = $Model.Base; $res = $Model.Residual
    $a = $base[$Keys[0]]
    $v = $a[0] / $a[17]
    if ($UseLR) {
        foreach ($slot in 1, 2) {
            if ($base.ContainsKey($Keys[$slot])) {
                $b = $base[$Keys[$slot]]
                $w = $LrFactor * $b[17] / ($b[17] + $LrDen)
                $v += $w * ($b[0] / $b[17] - $a[0] / $a[17])
            }
        }
    }
    if ($UseT -and $base.ContainsKey($Keys[3])) {
        $b = $base[$Keys[3]]
        if ($b[17] -ge $TMinN) {
            $w = $b[17] / ($b[17] + $TDen)
            $v = (1.0 - $w) * $v + $w * ($b[0] / $b[17])
        }
    }
    if ($UseB -and $res.ContainsKey($Keys[5])) {
        $b = $res[$Keys[5]]
        $v += $b[0] / ($b[17] + $BDen)
    }
    return [int][Math]::Max(1, [Math]::Round($v))
}

$policies = @(
    @{ Name='Baseline_LR2_T5n3_B10';       LrDen=2.0;  LrFactor=0.9; TDen=5.0;  TMinN=3;   UseLR=$true;  UseT=$true;  UseB=$true;  BDen=10.0 }
    @{ Name='Stronger_LR8_T15n8_B10';      LrDen=8.0;  LrFactor=0.9; TDen=15.0; TMinN=8;   UseLR=$true;  UseT=$true;  UseB=$true;  BDen=10.0 }
    @{ Name='Conservative_LR12_T20n10_B10';LrDen=12.0; LrFactor=0.9; TDen=20.0; TMinN=10;  UseLR=$true;  UseT=$true;  UseB=$true;  BDen=10.0 }
    @{ Name='NoTrigram_LR8_B10';           LrDen=8.0;  LrFactor=0.9; TDen=1.0;  TMinN=999; UseLR=$true;  UseT=$false; UseB=$true;  BDen=10.0 }
    @{ Name='UnigramPlusB10';              LrDen=1.0;  LrFactor=0.0; TDen=1.0;  TMinN=999; UseLR=$false; UseT=$false; UseB=$true;  BDen=10.0 }
    @{ Name='UnigramOnly';                 LrDen=1.0;  LrFactor=0.0; TDen=1.0;  TMinN=999; UseLR=$false; UseT=$false; UseB=$false; BDen=10.0 }
)

$results = foreach ($pol in $policies) {
    $sse = 0.0; $mae = 0.0; $cnt = 0; $gt3Err = 0
    $wmtD = ''; $wmtR = ''; $wmtM = ''
    foreach ($cap in $captures) {
        $n = $cap.TeacherDurations.Length
        for ($i = 1; $i -lt $n - 1; $i++) { # exclude ^ and $ pad tokens
            $pred = Predict-DurationWithPolicy -Model $heartScoreBank.Model -Keys $cap.Row.Keys[$i] `
                -LrDen $pol.LrDen -LrFactor $pol.LrFactor -TDen $pol.TDen -TMinN $pol.TMinN `
                -UseLR $pol.UseLR -UseT $pol.UseT -UseB $pol.UseB -BDen $pol.BDen
            $err = $pred - $cap.TeacherDurations[$i]
            $sse += $err * $err
            $mae += [Math]::Abs($err)
            if ([Math]::Abs($err) -ge 3) { $gt3Err++ }
            $cnt++
            if ($cap.Text -ceq 'We need more time.') {
                if ($i -eq 7)  { $wmtD = $pred }
                if ($i -eq 12) { $wmtR = $pred }
                if ($i -eq 17) { $wmtM = $pred }
            }
        }
    }
    [pscustomobject]@{
        Policy = $pol.Name
        Tokens = $cnt
        RmseUnits = [Math]::Round([Math]::Sqrt($sse / $cnt), 3)
        MaeUnits = [Math]::Round($mae / $cnt, 3)
        OutliersGe3Units = $gt3Err
        Need_d = $wmtD
        More_r = $wmtR
        Time_m = $wmtM
    }
}

$results | Export-Csv -LiteralPath $OutputCsv
$results | Format-Table -AutoSize
