#requires -Version 7.7
<#
.SYNOPSIS
A voice for Chatterbox Turbo from a recording, on a PC's processor, and voice files in the form of Chatterbox's own conds.pt.
.DESCRIPTION
The arithmetic is in VoiceStages.ps1, which PSC compiles once for each version of it. Any clean recording of one speaker that is
longer than 5 seconds works the same way; 10 to 20 seconds are best. The text model hears the first 15 seconds, the mel stage the
first 10, and the speaker's 256 numbers come from all of it. It must be a wave file; its sample rate and channels don't matter.
.EXAMPLE
. ./chatterbox/Chatterbox.Voice.ps1
$maker = Open-ChatterboxVoiceMaker $PWD ./ve.safetensors ./s3gen_meanflow.safetensors
$voice = New-ChatterboxVoice $maker ./recording.wav
Save-ChatterboxVoice $voice ./somebody.pt
.EXAMPLE
$voice = Read-ChatterboxVoice ./somebody.pt     # or Chatterbox's own conds.pt
$said = Invoke-ChatterboxTokens $tokens $voice $text
$mel = Invoke-ChatterboxMel $stage $voice $said
#>
param()
. "$PSScriptRoot/Chatterbox.Speech.ps1"

function Import-ChatterboxVoiceStages([string] $Root) {
    Import-ChatterboxStages $Root; if ('ChatterboxEar' -as [type]) { return }
    . "$Root/src/hexagon/Kokoro.Psc.ps1"; $under = ([type] 'ChatterboxMath').Assembly.Location; $source = "$Root/chatterbox/VoiceStages.ps1"; $psc = Get-KokoroPsc $Root
    $folder = "$(Split-Path $under)/voice-$((Get-FileHash -LiteralPath $source).Hash.Substring(0, 16))"
    if (![IO.File]::Exists("$folder/VoiceStages.dll")) {
        $making = "$folder.$PID"; $null = [IO.Directory]::CreateDirectory($making)
        $said = & (Get-Process -Id $PID).Path -NoProfile -Command { param($psc, $source, $dll, $under) $null = [Reflection.Assembly]::LoadFrom($under); & $psc -Mode Compile -SourcePath $source -OutputPath $dll -Deterministic -ClassName ChatterboxEar -ClassNames ChatterboxFourier, ChatterboxRecording, ChatterboxEar, ChatterboxHearing, ChatterboxPrint, ChatterboxSpeaker } -args $psc.Path, $source, "$making/VoiceStages.dll", $under 2>&1
        if (![IO.File]::Exists("$making/VoiceStages.dll")) { throw "PSC could not compile the voice's stages: $($said | Out-String)" }
        try { Move-Item -LiteralPath $making -Destination $folder } catch { if (![IO.File]::Exists("$folder/VoiceStages.dll")) { throw } }
    }
    $null = [Reflection.Assembly]::LoadFrom((Resolve-Path -LiteralPath "$folder/VoiceStages.dll").Path)
}

# -Speaker is ve.safetensors, -Weights the file that the mel stage and the vocoder are in too.
function Open-ChatterboxVoiceMaker([string] $Root, [string] $Speaker, [string] $Weights) {
    Import-ChatterboxVoiceStages $Root; $matrix = [type] 'ChatterboxMatrix'
    $file = ([type] 'Safetensors')::Open((Resolve-Path -LiteralPath $Speaker).Path)
    try {
        $s = ([type] 'ChatterboxSpeaker')::new()
        $s.Layers = @(foreach ($l in 0..2) {
            $in = Read-ChatterboxNumbers $file "lstm.weight_ih_l$l"; $back = Read-ChatterboxNumbers $file "lstm.weight_hh_l$l"; $wide = $in.Length / 1024; $both = [float[]]::new(1024 * ($wide + 256))
            for ($o = 0; $o -lt 1024; $o++) { [Array]::Copy($in, $o * $wide, $both, $o * ($wide + 256), $wide); [Array]::Copy($back, $o * 256, $both, $o * ($wide + 256) + $wide, 256) }
            $one = Read-ChatterboxNumbers $file "lstm.bias_ih_l$l"; $two = Read-ChatterboxNumbers $file "lstm.bias_hh_l$l"; for ($o = 0; $o -lt 1024; $o++) { $one[$o] += $two[$o] }
            $matrix::Create($both, $one, 1024, 1, $false) })
        $s.Out = Read-ChatterboxMatrix $file 'proj'
    } finally { $file.Close() }
    $file = ([type] 'Safetensors')::Open((Resolve-Path -LiteralPath $Weights).Path)
    # A norm whose mean and spread are fixed is a gain and an offset for each channel.
    $level = { param($name) $mean = Read-ChatterboxNumbers $file "$name.running_mean"; $spread = Read-ChatterboxNumbers $file "$name.running_var"; $n = $mean.Length; $made = [float[]]::new(2 * $n)
        $gain = $offset = $null; if ($file.Find("$name.weight")) { $gain = Read-ChatterboxNumbers $file "$name.weight"; $offset = Read-ChatterboxNumbers $file "$name.bias" }
        for ($i = 0; $i -lt $n; $i++) { $g = ($gain ? $gain[$i] : 1.0) / [Math]::Sqrt([double]$spread[$i] + 1e-5); $made[$i] = $g; $made[$n + $i] = ($offset ? $offset[$i] : 0.0) - $mean[$i] * $g }; , $made }
    # Three bands by three frames, as three frames by three bands.
    $plane = { param($name) $w = Read-ChatterboxNumbers $file "$name.weight"; $t = [float[]]::new($w.Length); for ($i = 0; $i -lt $w.Length; $i += 9) { for ($k = 0; $k -lt 9; $k++) { $t[$i + 3 * ($k % 3) + [Math]::Floor($k / 3)] = $w[$i + $k] } }; $matrix::Create($t, [float[]]::new(0), 32, 9, $false) }
    try {
        $e = ([type] 'ChatterboxEar')::new(); $at = 'tokenizer.encoder'; $layers = 0..5; $one = [float[][]]::new(6); $two = [float[][]]::new(6); $near = [float[][]]::new(6)
        $e.EnterOne = Read-ChatterboxMatrix $file "$at.conv1"; $e.EnterTwo = Read-ChatterboxMatrix $file "$at.conv2"
        foreach ($pair in @('Query', 'attn.query'), @('Key', 'attn.key'), @('Value', 'attn.value'), @('Join', 'attn.out'), @('Widen', 'mlp.0'), @('Narrow', 'mlp.2')) { $e.($pair[0]) = @($layers.ForEach({ Read-ChatterboxMatrix $file "$at.blocks.$_.$($pair[1])" })) }
        foreach ($l in $layers) {
            $one[$l] = Read-ChatterboxNorm $file "$at.blocks.$l.attn_ln"; $two[$l] = Read-ChatterboxNorm $file "$at.blocks.$l.mlp_ln"
            $w = Read-ChatterboxNumbers $file "$at.blocks.$l.attn.fsmn_block.weight"; $t = [float[]]::new($w.Length); for ($c = 0; $c -lt 1280; $c++) { for ($k = 0; $k -lt 31; $k++) { $t[1280 * $k + $c] = $w[31 * $c + $k] } }; $near[$l] = $t
        }
        $e.NormOne = $one; $e.NormTwo = $two; $e.Memory = $near; $e.Down = Read-ChatterboxMatrix $file 'tokenizer.quantizer._codebook.project_down'; $e.Filters = Read-ChatterboxNumbers $file 'tokenizer._mel_filters'
        $p = ([type] 'ChatterboxPrint')::new(); $at = 'speaker_encoder.head'
        $names = @('') + (1, 2).ForEach({ $l = $_; (0, 1).ForEach({ $b = $_; (1, 2).ForEach({ "layer$l.$b.$_" }) }) }) + 'out'
        $p.Plane = @(foreach ($n in $names) { & $plane ($n -eq '' ? "$at.conv1" : $n -eq 'out' ? "$at.conv2" : "$at.$($n.Substring(0, 9))conv$($n[-1])") })
        $norms = [float[][]]::new(10); for ($i = 0; $i -lt 10; $i++) { $n = $names[$i]; $norms[$i] = & $level ($n -eq '' ? "$at.bn1" : $n -eq 'out' ? "$at.bn2" : "$at.$($n.Substring(0, 9))bn$($n[-1])") }; $p.PlaneNorm = $norms
        $p.Past = @((1, 2).ForEach({ $matrix::Create((Read-ChatterboxNumbers $file "$at.layer$_.0.shortcut.0.weight"), [float[]]::new(0), 32, 1, $false) }))
        $past = [float[][]]::new(2); $past[0] = & $level "$at.layer1.0.shortcut.1"; $past[1] = & $level "$at.layer2.0.shortcut.1"; $p.PastNorm = $past
        $at = 'speaker_encoder.xvector'; $p.Enter = Read-ChatterboxMatrix $file "$at.tdnn.linear"; $p.EnterNorm = & $level "$at.tdnn.nonlinear.batchnorm"
        $p.Layers = @(foreach ($pair in @(1, 12), @(2, 24), @(3, 16)) { foreach ($n in 1..$pair[1]) { $of = "$at.block$($pair[0]).tdnnd$n"; $h = ([type] 'ChatterboxHearing')::new()
            $h.NormOne = & $level "$of.nonlinear1.batchnorm"; $h.Narrow = Read-ChatterboxMatrix $file "$of.linear1"; $h.NormTwo = & $level "$of.nonlinear2.batchnorm"
            $h.Local = Read-ChatterboxMatrix $file "$of.cam_layer.linear_local"; $h.AskOne = Read-ChatterboxMatrix $file "$of.cam_layer.linear1"; $h.AskTwo = Read-ChatterboxMatrix $file "$of.cam_layer.linear2"; $h } })
        $half = [float[][]]::new(3); foreach ($n in 1..3) { $half[$n - 1] = & $level "$at.transit$n.nonlinear.batchnorm" }; $p.HalfNorm = $half; $p.Half = @((1..3).ForEach({ Read-ChatterboxMatrix $file "$at.transit$_.linear" }))
        $p.LastNorm = & $level "$at.out_nonlinear.batchnorm"; $p.Out = Read-ChatterboxMatrix $file "$at.dense.linear"; $p.OutNorm = & $level "$at.dense.nonlinear.batchnorm"
        [pscustomobject]@{ Speaker = $s; Ear = $e; Print = $p }
    } finally { $file.Close() }
}

function Invoke-ChatterboxShares($Stage, [int] $Count) { $null = [Threading.Tasks.Parallel]::For(0, $Count, [Action[int]][Delegate]::CreateDelegate([Action[int]], $Stage, 'Share')) }
function Invoke-ChatterboxEar($Ear, [float[]] $Sound) {
    $Ear.Ready(([type] 'ChatterboxRecording')::EarMel($Sound, $Ear.Filters)); do { Invoke-ChatterboxShares $Ear $Ear.Shares() } while ($Ear.Next()); , $Ear.Tokens
}

# The voice of a recording. -Exaggeration is in Chatterbox's file; Turbo doesn't use it. -Keep, for checks, leaves the steps between in .Steps.
function New-ChatterboxVoice($Maker, [string] $Recording, [float] $Exaggeration = 0.5, [switch] $Keep) {
    $sound = [type] 'ChatterboxRecording'; $rate = [int[]]::new(1); $steps = [ordered]@{}; $ear = $Maker.Ear; $ear.Keep = $Maker.Print.Keep = [bool]$Keep
    $x = $sound::Resample($sound::Read([IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $Recording).Path), $rate), $rate[0], 24000)
    if ($x.Length -le 5 * 24000) { throw 'The recording must be longer than 5 seconds.' }
    if ($Keep) { $steps.loaded24 = $x }
    # As loud as Chatterbox makes it: -27 LUFS.
    $gain = [Math]::Pow(10, (-27 - $sound::Loudness($x, 24000)) / 20); if ([double]::IsFinite($gain) -and $gain -gt 0) { $x = [float[]]$x.Clone(); for ($i = 0; $i -lt $x.Length; $i++) { $x[$i] = $x[$i] * $gain } }
    $low = $sound::Resample($x, 24000, 16000)
    # The mel stage's half: the first 10 seconds.
    $first = $x.Length -gt 240000 ? [float[]]$x[0..239999] : $x; $short = $sound::Shorten($first); $mel = $sound::VoiceMel($first)
    $own = Invoke-ChatterboxEar $ear $short; if ($Keep) { $steps['gen.token'] = $ear.Kept; $steps['gen.token.down'] = $ear.Eight; $steps['gen.token.audio16'] = $short; $steps['gen.token.mel'] = $sound::EarMel($short, $ear.Filters) }
    # Two frames of the mel for each token, so a rest of a frame or a token goes.
    $own = [int[]]$own[0..([Math]::Min($own.Length, [Math]::Floor($mel.Length / 160)) - 1)]
    $heard = $sound::PrintMel($short); $Maker.Print.Run($heard)
    # The text model's half: the first 15 seconds, and the speaker from all of it.
    $prompt = Invoke-ChatterboxEar $ear ($low.Length -gt 240000 ? [float[]]$low[0..239999] : $low); if ($prompt.Length -gt 375) { $prompt = [int[]]$prompt[0..374] }
    if ($Keep) { $steps['t3.token'] = $ear.Kept; $steps['t3.token.down'] = $ear.Eight }
    $ends = $sound::Trim($low); $part = [float[]]::new($ends[1] - $ends[0]); [Array]::Copy($low, $ends[0], $part, 0, $part.Length)
    $who = $Maker.Speaker; $who.Ready($sound::SpeakerMel($part)); Invoke-ChatterboxShares $who $who.Pieces; $who.End()
    if ($Keep) { $steps.audio24 = $first; $steps.audio16 = $low; $steps['speaker.trim'] = $ends; $steps['speaker.partials'] = $who.Mel; $steps['speaker.mel'] = $sound::SpeakerMel($part); $steps['speaker.partial_embeds'] = $who.Each; $steps['gen.print'] = $Maker.Print.Kept }
    [pscustomobject]@{ Speaker = $who.Numbers; Prompt = $prompt; Exaggeration = $Exaggeration; PromptTokens = $own; PromptMel = $mel; Print = $Maker.Print.Numbers; Steps = $steps }
}

# Chatterbox keeps a voice as PyTorch saves it: a zip that is not compressed, with the names and shapes in data.pkl and each
# field's numbers in a file of its own, always in this order.
$script:ChatterboxVoiceFields = 'speaker_emb', 'cond_prompt_speech_tokens', 'emotion_adv', 'prompt_token', 'prompt_token_len', 'prompt_feat', 'embedding'
function Save-ChatterboxVoice($Voice, [string] $Path) {
    $shapes = @(1, 256), @(1, $Voice.Prompt.Length), @(1, 1, 1), @(1, $Voice.PromptTokens.Length), @(, 1), @(1, ($Voice.PromptMel.Length / 80), 80), @(1, 192)
    $values = [float[]]$Voice.Speaker, [long[]]$Voice.Prompt, [float[]]@($Voice.Exaggeration), [long[]]$Voice.PromptTokens, [long[]]@($Voice.PromptTokens.Length), [float[]]$Voice.PromptMel, [float[]]$Voice.Print
    $pickle = [IO.MemoryStream]::new(); $put = { param([byte[]] $bytes) $pickle.Write($bytes) }; $script:n = 0
    $text = { param($s) $b = [Text.Encoding]::UTF8.GetBytes($s); & $put (, 0x58 + [BitConverter]::GetBytes([int]$b.Length) + $b) }
    $global = { param($module, $name) & $put (, 0x63 + [Text.Encoding]::ASCII.GetBytes("$module`n$name`n")) }
    $numbers = { param($all) & $put 0x28; foreach ($one in $all) { & $put (, 0x4A + [BitConverter]::GetBytes([int]$one)) }; & $put 0x74 }
    $none = { param($name) & $text $name; & $put 0x4E }
    $field = {
        $i = $script:n++; $shape = $shapes[$i]; $steps = [int[]]::new($shape.Count); $step = 1; for ($d = $shape.Count - 1; $d -ge 0; $d--) { $steps[$d] = $step; $step *= $shape[$d] }
        & $text $script:ChatterboxVoiceFields[$i]; & $global 'torch._utils' '_rebuild_tensor_v2'; & $put 0x28, 0x28; & $text 'storage'; & $global 'torch' ($values[$i] -is [float[]] ? 'FloatStorage' : 'LongStorage'); & $text "$i"; & $text 'cpu'
        & $put (, 0x4A + [BitConverter]::GetBytes([int]$values[$i].Length)); & $put 0x74, 0x51, 0x4B, 0; & $numbers $shape; & $numbers $steps; & $put 0x89; & $global 'collections' 'OrderedDict'; & $put 0x29, 0x52, 0x74, 0x52
    }
    & $put 0x80, 2, 0x7D, 0x28; & $text 't3'; & $put 0x7D, 0x28; & $field; & $none 'clap_emb'; & $field; & $none 'cond_prompt_speech_emb'; & $field; & $put 0x75
    & $text 'gen'; & $put 0x7D, 0x28; & $field; & $field; & $field; & $none 'prompt_feat_len'; & $field; & $put 0x75, 0x75, 0x2E
    $Path = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path); $file = [IO.File]::Create($Path); $zip = [IO.Compression.ZipArchive]::new($file, 'Create')
    try {
        $add = { param($name, [byte[]] $bytes) $entry = $zip.CreateEntry("conds/$name", 'NoCompression'); $entry.LastWriteTime = [DateTimeOffset]::new(1980, 1, 1, 0, 0, 0, [TimeSpan]::Zero); $to = $entry.Open(); try { $to.Write($bytes) } finally { $to.Dispose() } }
        & $add 'data.pkl' $pickle.ToArray(); & $add 'byteorder' ([Text.Encoding]::ASCII.GetBytes('little'))
        for ($i = 0; $i -lt 7; $i++) { $bytes = [byte[]]::new([Buffer]::ByteLength($values[$i])); [Buffer]::BlockCopy($values[$i], 0, $bytes, 0, $bytes.Length); & $add "data/$i" $bytes }
        & $add 'version' ([Text.Encoding]::ASCII.GetBytes("3`n"))
    } finally { $zip.Dispose(); $file.Dispose() }
}

function Read-ChatterboxVoice([string] $Path) {
    $zip = [IO.Compression.ZipFile]::OpenRead((Resolve-Path -LiteralPath $Path).Path)
    try {
        $bytes = { param($end) $entry = $zip.Entries.Where({ $_.FullName.EndsWith("/$end") }, 'First'); if (!$entry) { throw "This is not a voice file: it has no $end." }; $to = [byte[]]::new($entry[0].Length); $from = $entry[0].Open(); try { $from.ReadExactly($to) } finally { $from.Dispose() }; , $to }
        $names = [Text.Encoding]::Latin1.GetString((& $bytes 'data.pkl')); $at = 0
        foreach ($name in $script:ChatterboxVoiceFields) { $at = $names.IndexOf("X$([char]$name.Length)`0`0`0$name", $at, [StringComparison]::Ordinal); if ($at -lt 0) { throw "This is not a voice file for Turbo: $name is missing or out of its place." } }
        $read = { param($n, [type] $type, $size) $b = & $bytes "data/$n"; $v = [Array]::CreateInstance($type, $b.Length / $size); [Buffer]::BlockCopy($b, 0, $v, 0, $b.Length); , $v }
        # What was cut short in PyTorch is still saved whole, so the number of tokens goes by its own field.
        $count = (& $read 4 ([long]) 8)[0]; $own = [int[]](& $read 3 ([long]) 8)[0..($count - 1)]
        $voice = [pscustomobject]@{ Speaker = & $read 0 ([float]) 4; Prompt = [int[]](& $read 1 ([long]) 8); Exaggeration = (& $read 2 ([float]) 4)[0]; PromptTokens = $own; PromptMel = & $read 5 ([float]) 4; Print = & $read 6 ([float]) 4 }
        if ($voice.Speaker.Length -ne 256 -or $voice.Print.Length -ne 192 -or $voice.PromptMel.Length -ne 160 * $count) { throw 'This voice file has not the shapes that Turbo takes.' }
        $voice
    } finally { $zip.Dispose() }
}
