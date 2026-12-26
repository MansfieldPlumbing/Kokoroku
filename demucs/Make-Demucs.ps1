<#
.SYNOPSIS
Makes the six-stem Demucs v4 model from its authors' weights, as one safetensors file that Split-Song.ps1 reads.
.DESCRIPTION
Needs PowerShell 7 and nothing else. Without -Weights it downloads the authors' file (55 MB) from Hugging Face and checks it.

Nothing is trained or changed here. The weights are put in the order the arithmetic uses them:
  - Every layer that mixes channels becomes one table, a row for each number that goes in and a column for each that comes out.
    That holds for the convolutions along frequency, along time and over both, the transposed ones, and the attention layers.
  - Whatever never changes is worked out once and stored: the Fourier window and its angles, the position tables,
    the scaled frequency table, and a short polynomial for GELU.

The model is Hybrid Transformer Demucs by Simon Rouard, Francisco Massa and Alexandre Defossez (https://arxiv.org/abs/2211.08553).
Layer sizes and order come from their source: https://github.com/adefossez/demucs, commit 829d218, MIT licence.
The weights are theirs: https://huggingface.co/adefossez/HTDemucs-6s. They are NOT under the licence of this script. The authors write
that the licence of the weights is not clear, and that for this six-stem model it is likely non-commercial. The file made here
is made of those weights, so the same goes for it.
.PARAMETER Weights
The authors' 5c90dfd2.safetensors, if you have it already.
.PARAMETER Out
Where to write the model.
.EXAMPLE
./Make-Demucs.ps1
./Split-Song.ps1 song.wav
#>
#requires -Version 7.4
param(
    [string]$Weights,
    [string]$Out = (Join-Path $PSScriptRoot 'demucs-6s.safetensors')
)
$ErrorActionPreference = 'Stop'
$source = 'https://huggingface.co/adefossez/HTDemucs-6s/resolve/3c5ee475be622df764938de97e4281a7b07ffa58/5c90dfd2.safetensors'
$digest = 'd2a1745f0744721f6b8ca5bf469b67c651ea5ed1b52998cab033b2158609d411'
$expected = '91dc89cbe2dfe1b2de4b1f64e4717d33edfe4a465d71bd2b0a4b76d33a490d67'      # the file this script makes, on any machine

if (-not $Weights) {
    $Weights = Join-Path $PSScriptRoot '5c90dfd2.safetensors'
    if (-not (Test-Path -LiteralPath $Weights)) {
        Write-Host 'Downloading the weights, 55 MB'
        $part = "$Weights.part"
        Invoke-WebRequest -Uri $source -OutFile $part
        Move-Item -LiteralPath $part -Destination $Weights
    }
}
if ((Get-FileHash -LiteralPath $Weights -Algorithm SHA256).Hash -ne $digest) { throw "$Weights is not the authors' six-stem file, or it is damaged." }

# ---- reading ----
$file = [IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $Weights).Path)
$headerSize = [int][BitConverter]::ToUInt64($file, 0)
$header = [Text.Encoding]::UTF8.GetString($file, 8, $headerSize) | ConvertFrom-Json -AsHashtable
$numbers = 8 + $headerSize

# The weights are 16-bit numbers. There are only 65,536 of those, so look their values up.
$valueOf = [float[]]::new(65536)
for ($i = 0; $i -lt 65536; $i++) { $valueOf[$i] = [float][BitConverter]::UInt16BitsToHalf([uint16]$i) }

$unread = [Collections.Generic.HashSet[string]]::new([string[]]@($header.Keys -ne '__metadata__'))
function Read-Weight([string]$name) {
    $entry = $header[$name]
    if (-not $entry -or $entry.dtype -ne 'F16') { throw "$name is missing or is not 16-bit" }
    $null = $unread.Remove($name)
    $from, $to = $entry.data_offsets
    $half = [uint16[]]::new(($to - $from) / 2)
    [Buffer]::BlockCopy($file, $numbers + $from, $half, 0, $to - $from)
    $value = [float[]]::new($half.Length)
    for ($i = 0; $i -lt $half.Length; $i++) { $value[$i] = $valueOf[$half[$i]] }
    return @{ Shape = [int[]]$entry.shape; Value = $value }
}

# ---- what goes into the new file ----
$made = [ordered]@{}
function Add-Table([string]$name, [int[]]$shape, [float[]]$value) {
    $size = 1; foreach ($n in $shape) { $size *= $n }
    if ($size -ne $value.Length) { throw "$name has $($value.Length) numbers, not $size" }
    $made[$name] = @{ Shape = $shape; Value = $value }
}

# Convolution or linear layer: [out, in, places] becomes [places x in, out].
function Add-Mix([string]$name, [string]$as = $name) {
    $w = Read-Weight "$name.weight"
    $outs = $w.Shape[0]; $ins = $w.Shape[1]; $places = [int]($w.Value.Length / $outs / $ins)
    [float[]]$from = $w.Value; $to = [float[]]::new($from.Length); $i = 0
    for ($o = 0; $o -lt $outs; $o++) {
        for ($n = 0; $n -lt $ins; $n++) {
            for ($p = 0; $p -lt $places; $p++) { $to[($p * $ins + $n) * $outs + $o] = $from[$i]; $i++ }
        }
    }
    Add-Table "$as.weight" @(($places * $ins), $outs) $to
    Add-Table "$as.bias" @($outs) (Read-Weight "$name.bias").Value
}

# Transposed convolution of length 8 and step 4, with 2 cut off each end. Each place in the result hears two places of the input,
# and which eighths of the kernel it uses repeats every 4 places. So it is four ordinary tables with two input places each:
#   phase 0: this 2, previous 6    phase 1: this 3, previous 7    phase 2: next 0, this 4    phase 3: next 1, this 5
function Add-Spread([string]$name) {
    $w = Read-Weight "$name.weight"
    $ins = $w.Shape[0]; $outs = $w.Shape[1]
    [float[]]$from = $w.Value; $to = [float[]]::new($from.Length); $at = 0
    foreach ($k in 2, 6, 3, 7, 0, 4, 1, 5) {
        for ($n = 0; $n -lt $ins; $n++) {
            for ($o = 0; $o -lt $outs; $o++) { $to[$at] = $from[($n * $outs + $o) * 8 + $k]; $at++ }
        }
    }
    Add-Table "$name.weight" @(4, (2 * $ins), $outs) $to
    Add-Table "$name.bias" @($outs) (Read-Weight "$name.bias").Value
}

function Add-Same([string]$name) { $w = Read-Weight $name; Add-Table $name $w.Shape $w.Value }

# The first column is the query, the other two are key and value. Those two are always read from the same place, so they stay together.
function Add-Attention([string]$name) {
    $w = (Read-Weight "$name.in_proj_weight").Value; $b = (Read-Weight "$name.in_proj_bias").Value; $c = 384
    foreach ($part in @('query', 0, 1), @('key_value', 1, 2)) {
        $outs = $part[2] * $c; $skip = $part[1] * $c; $to = [float[]]::new($outs * $c)
        for ($o = 0; $o -lt $outs; $o++) { $row = ($skip + $o) * $c; for ($n = 0; $n -lt $c; $n++) { $to[$n * $outs + $o] = $w[$row + $n] } }
        Add-Table "$name.$($part[0]).weight" @($c, $outs) $to
        Add-Table "$name.$($part[0]).bias" @($outs) $b[$skip..($skip + $outs - 1)]
    }
    Add-Mix "$name.out_proj"
}

# ---- the layers, in the order they run ----
Write-Host 'Arranging the weights'
function Add-Residual([string]$name) {
    foreach ($i in 0, 1) {
        Add-Mix "$name.dconv.layers.$i.0"; Add-Same "$name.dconv.layers.$i.1.weight"; Add-Same "$name.dconv.layers.$i.1.bias"
        Add-Mix "$name.dconv.layers.$i.3"; Add-Same "$name.dconv.layers.$i.4.weight"; Add-Same "$name.dconv.layers.$i.4.bias"
        Add-Same "$name.dconv.layers.$i.6.scale"
    }
}
foreach ($i in 0..3) { foreach ($side in 'encoder', 'tencoder') { Add-Mix "$side.$i.conv"; Add-Residual "$side.$i"; Add-Mix "$side.$i.rewrite" } }
foreach ($side in 'norm_in', 'norm_in_t') { Add-Same "crosstransformer.$side.weight"; Add-Same "crosstransformer.$side.bias" }
foreach ($i in 0..4) {
    foreach ($side in 'layers', 'layers_t') {
        $name = "crosstransformer.$side.$i"
        Add-Attention "$name.$(if ($i % 2) { 'cross_attn' } else { 'self_attn' })"
        Add-Mix "$name.linear1"; Add-Mix "$name.linear2"
        foreach ($norm in @('norm1', 'norm2', 'norm_out') + @(if ($i % 2) { 'norm3' })) { Add-Same "$name.$norm.weight"; Add-Same "$name.$norm.bias" }
        Add-Same "$name.gamma_1.scale"; Add-Same "$name.gamma_2.scale"
    }
}
foreach ($i in 0..3) { foreach ($side in 'decoder', 'tdecoder') { Add-Mix "$side.$i.rewrite"; Add-Residual "$side.$i"; Add-Spread "$side.$i.conv_tr" } }

# ---- what can be worked out ahead ----
Write-Host 'Working out the tables'

# Sines and exponentials come from the operating system and can differ in their last digit from one to the next. These use only
# + - * and /, which are the same everywhere, so that the file comes out the same everywhere.
class Exact {
    static [double] Exp([double]$x) {
        $y = $x / 1024; $sum = 1.0; $term = 1.0
        for ($k = 1; $k -lt 12; $k++) { $term = $term * $y / $k; $sum += $term }
        for ($k = 0; $k -lt 10; $k++) { $sum *= $sum }
        return $sum
    }
    # cosine and sine
    static [double[]] Turn([double]$x) {
        $n = [Math]::Floor($x / 1.5707963267948966 + 0.5)
        $r = ($x - $n * 1.5707963267341256) - $n * 6.077100506506192e-11      # a quarter turn in two parts, so that little is lost
        $q = $r * $r; $c = 1.0; $s = $r; $a = 1.0; $b = $r
        for ($k = 1; $k -lt 10; $k++) { $a = -$a * $q / ((2 * $k - 1) * 2 * $k); $c += $a; $b = -$b * $q / (2 * $k * (2 * $k + 1)); $s += $b }
        switch ([int]($n % 4)) { 0 { return @($c, $s) } 1 { return @((-$s), $c) } 2 { return @((-$c), (-$s)) } }
        return @($s, (-$c))
    }
}
$tau = 6.283185307179586; $ln10000 = 9.210340371976184; $rootTau = [Math]::Sqrt($tau)


# The frequency table is stored at a tenth of its size and added at a fifth of its strength.
$emb = (Read-Weight 'freq_emb.embedding.weight').Value
for ($i = 0; $i -lt $emb.Length; $i++) { $emb[$i] = $emb[$i] * 10 * 0.2 }
Add-Table 'freq_emb' @(512, 48) $emb

# Hann window. Going in, it carries the 1/64 that keeps energy the same (64 is the root of 4096). Coming back, it carries 64/4096 and
# a division by 1.5, because four overlapping squared windows add up to 1.5 everywhere.
$in = [float[]]::new(4096); $back = [float[]]::new(4096); $cos = [float[]]::new(4096); $sin = [float[]]::new(4096)
for ($i = 0; $i -lt 4096; $i++) {
    $c, $s = [Exact]::Turn($tau * $i / 4096); $hann = 0.5 - 0.5 * $c
    $in[$i] = $hann / 64; $back[$i] = $hann / 64 / 1.5
    $cos[$i] = $c; $sin[$i] = $s
}
Add-Table 'fourier.window' @(4096) $in; Add-Table 'fourier.window_back' @(4096) $back
Add-Table 'fourier.cos' @(4096) $cos; Add-Table 'fourier.sin' @(4096) $sin

# Positions for the spectrogram, [8 bands, 336 frames, 384]: the first half tells the frame, the second half the band.
$pos = [float[]]::new(8 * 336 * 384); $angle = [double[][]]::new(336 * 96)
for ($k = 0; $k -lt 96; $k++) { $rate = [Exact]::Exp(-$ln10000 * $k / 96); for ($t = 0; $t -lt 336; $t++) { $angle[$t * 96 + $k] = [Exact]::Turn($t * $rate) } }
for ($f = 0; $f -lt 8; $f++) {
    for ($t = 0; $t -lt 336; $t++) {
        $at = ($f * 336 + $t) * 384
        for ($k = 0; $k -lt 96; $k++) {
            $a = $angle[$t * 96 + $k]; $b = $angle[$f * 96 + $k]
            $pos[$at + 2 * $k] = $a[1]; $pos[$at + 2 * $k + 1] = $a[0]; $pos[$at + 192 + 2 * $k] = $b[1]; $pos[$at + 193 + 2 * $k] = $b[0]
        }
    }
}
Add-Table 'positions' @(8, 336, 384) $pos

# Positions for the waveform, [1344 steps, 384]: cosines, then sines.
$pos = [float[]]::new(1344 * 384)
for ($k = 0; $k -lt 192; $k++) {
    $rate = [Exact]::Exp(-$ln10000 * $k / 191)
    for ($t = 0; $t -lt 1344; $t++) { $c, $s = [Exact]::Turn($t * $rate); $pos[$t * 384 + $k] = $c; $pos[$t * 384 + 192 + $k] = $s }
}
Add-Table 'positions_t' @(1344, 384) $pos

# GELU is x times the share of a bell curve that lies below x. With a = |x|, that is
#   gelu(x) = max(x, 0) - a * tail(a),   tail(a) = exp(-a*a/2) * smooth(a)
# and smooth is a gentle curve. It is fitted here in u = 1/(1 + a/3), which runs from 1 down to 0, with Chebyshev points, so that no
# table of someone else's constants is needed.
function Get-Smooth([double]$a) {
    if ($a -gt 3) {      # continued fraction for the far tail
        $c = $a; for ($k = 200; $k -ge 1; $k--) { $c = $a + $k / $c }
        return 1 / $c / $rootTau
    }
    $sum = $a; $term = $a     # below 3, one half minus the area from 0 to a, as a series
    for ($k = 1; $k -lt 80; $k++) { $term *= $a * $a / (2 * $k + 1); $sum += $term }
    return 0.5 * [Exact]::Exp($a * $a / 2) - $sum / $rootTau
}
$order = 13; $c = [double[]]::new($order); $sample = [double[]]::new(64)
for ($j = 0; $j -lt 64; $j++) { $u = 0.5 + 0.5 * [Exact]::Turn($tau * ($j + 0.5) / 128)[0]; $sample[$j] = Get-Smooth (3 / $u - 3) }
for ($k = 0; $k -lt $order; $k++) {
    $sum = 0.0; for ($j = 0; $j -lt 64; $j++) { $sum += $sample[$j] * [Exact]::Turn($tau * $k * ($j + 0.5) / 128)[0] }
    $c[$k] = $sum * $(if ($k) { 2 } else { 1 }) / 64
}
# from Chebyshev polynomials in v = 2u - 1 to plain powers of v
$power = [double[]]::new($order); $older = [double[]]::new($order); $old = [double[]]::new($order); $older[0] = 1; $old[1] = 1
for ($k = 0; $k -lt $order; $k++) {
    $now = if ($k -eq 0) { $older } elseif ($k -eq 1) { $old } else {
        $next = [double[]]::new($order)
        for ($i = 0; $i -lt $order; $i++) { $next[$i] = $(if ($i) { 2 * $old[$i - 1] } else { 0 }) - $older[$i] }
        $older = $old; $old = $next; $next
    }
    for ($i = 0; $i -lt $order; $i++) { $power[$i] += $c[$k] * $now[$i] }
}
Add-Table 'gelu' @($order) ([float[]]$power)

if ($unread.Count) { throw "These weights were not used: $($unread -join ', ')" }

# ---- writing ----
$about = [ordered]@{
    model = 'Hybrid Transformer Demucs, six stems (htdemucs_6s)'
    stems = 'drums, bass, other, vocals, guitar, piano'
    authors = 'Simon Rouard, Francisco Massa, Alexandre Defossez (Meta)'
    weights = $source; weights_sha256 = $digest
    design = 'https://github.com/adefossez/demucs commit 829d21890023800713e5dd231c67e43ecc06069b'
    terms = 'The weights are not covered by an open licence. The authors say the six-stem weights are likely non-commercial.'
}
$index = [ordered]@{ '__metadata__' = $about }; $at = 0L
foreach ($name in $made.Keys) {
    $size = 4L * $made[$name].Value.Length
    $index[$name] = [ordered]@{ dtype = 'F32'; shape = $made[$name].Shape; data_offsets = @($at, ($at + $size)) }; $at += $size
}
$text = [Text.Encoding]::UTF8.GetBytes(($index | ConvertTo-Json -Depth 5 -Compress))
$space = (8 - $text.Length % 8) % 8
$path = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out)
$stream = [IO.File]::Create($path)
try {
    $stream.Write([BitConverter]::GetBytes([ulong]($text.Length + $space)), 0, 8)
    $stream.Write($text, 0, $text.Length)
    for ($i = 0; $i -lt $space; $i++) { $stream.WriteByte(32) }
    foreach ($entry in $made.Values) {
        $raw = [byte[]]::new(4 * $entry.Value.Length); [Buffer]::BlockCopy($entry.Value, 0, $raw, 0, $raw.Length)
        $stream.Write($raw, 0, $raw.Length)
    }
} finally { $stream.Dispose() }
Write-Host "$path, $($made.Count) tables, $([Math]::Round((Get-Item -LiteralPath $path).Length / 1MB)) MB"
$got = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()
if ($got -ne $expected) { throw "The file is not the one this script should make.`n  expected $expected`n  got      $got" }
Write-Host "SHA-256 $got, as expected"
