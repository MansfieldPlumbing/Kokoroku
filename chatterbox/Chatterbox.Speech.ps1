#requires -Version 7.7
<#
.SYNOPSIS
Chatterbox Turbo's two stages before the vocoder on a PC's processor: text to speech tokens, and speech tokens to the mel.
.DESCRIPTION
The arithmetic is in SpeechStages.ps1, which PSC compiles once for each version of it and of PSC. This file reads the weights,
with PSC's safetensors reader, and starts the threads. It is the plain form in 32-bit floating point that the phone's form is
checked against; it is not made to be quick.
.EXAMPLE
. ./chatterbox/Chatterbox.Speech.ps1
$tokens = Open-ChatterboxTokens $PWD ./t3_turbo_v1.safetensors
$said = Invoke-ChatterboxTokens $tokens $voice $text
$mel = Invoke-ChatterboxMel (Open-ChatterboxMel $PWD ./s3gen_meanflow.safetensors) $voice $said
#>
param()

# The compiled stages and PSC's safetensors reader.
function Import-ChatterboxStages([string] $Root) {
    if ('ChatterboxThread' -as [type]) { return }
    . "$Root/src/hexagon/Kokoro.Psc.ps1"; $psc = Get-KokoroPsc $Root; $pwsh = (Get-Process -Id $PID).Path
    $source = "$Root/chatterbox/SpeechStages.ps1"; $folder = "$Root/build/chatterbox/$((Get-FileHash -LiteralPath $source).Hash.Substring(0, 16))-$($psc.SHA256.Substring(0, 16))"
    if (![IO.File]::Exists("$folder/SpeechStages.dll")) {
        # In a folder of its own first, so that a build that stops halfway leaves nothing half made behind.
        $making = "$folder.$PID"; $null = [IO.Directory]::CreateDirectory($making)
        foreach ($round in @('HandleTable', 'Sha256', 'Json'), @('ScriptType', 'ByteSource'), @('Tensor'), @('Safetensors')) {
            $jobs = foreach ($name in $round) { Start-Process $pwsh -PassThru -NoNewWindow -RedirectStandardOutput "$making/$name.log" -RedirectStandardError "$making/$name.err" -ArgumentList '-NoProfile', '-File', "`"$($psc.Path)`"", '-Mode', 'BuildFaculty', '-Faculty', $name, '-RuntimeDirectory', "`"$making`"" }
            foreach ($job in $jobs) { $null = $job.Handle; $job.WaitForExit() }
            foreach ($name in $round) { if (![IO.File]::Exists("$making/$name.dll")) { throw "PSC could not build ${name}: $(Get-Content -Raw "$making/$name.err")" } }
        }
        $said = & $pwsh -NoProfile -Command { param($psc, $source, $dll) & $psc -Mode Compile -SourcePath $source -OutputPath $dll -Deterministic -ClassName ChatterboxThread -ClassNames ChatterboxMatrix, ChatterboxMath, ChatterboxTokens, ChatterboxLayer, ChatterboxBlock, ChatterboxMel, ChatterboxThread, ChatterboxWords } -args $psc.Path, $source, "$making/SpeechStages.dll" 2>&1
        if (![IO.File]::Exists("$making/SpeechStages.dll")) { throw "PSC could not compile the stages: $($said | Out-String)" }
        try { Move-Item -LiteralPath $making -Destination $folder } catch { if (![IO.File]::Exists("$folder/SpeechStages.dll")) { throw } }
    }
    foreach ($name in 'HandleTable', 'ScriptType', 'Sha256', 'ByteSource', 'Tensor', 'Json', 'Safetensors', 'SpeechStages') { $null = [Reflection.Assembly]::LoadFrom((Resolve-Path -LiteralPath "$folder/$name.dll").Path) }
}

# One tensor's numbers, a matrix with its offsets, or a norm's gains and offsets.
function Read-ChatterboxNumbers($File, [string] $Name) { $tensor = $File.Find($Name); if (!$tensor) { throw "The weights have no $Name." }; , [float[]] $tensor.Floats(0, $tensor.Count()) }
function Read-ChatterboxMatrix($File, [string] $Name, [switch] $Turned) {
    $weight = Read-ChatterboxNumbers $File "$Name.weight"; $bias = if ($File.Find("$Name.bias")) { Read-ChatterboxNumbers $File "$Name.bias" } else { , [float[]]::new(0) }
    $shape = $File.Find("$Name.weight").Dimensions; $taps = if ($shape.Count -eq 3) { $shape[2] } else { 1 }
    [ChatterboxMatrix]::Create($weight, $bias, [int] $shape[$Turned ? 1 : 0], [int] $taps, [bool] $Turned)
}
function Read-ChatterboxNorm($File, [string] $Name) { , [float[]]((Read-ChatterboxNumbers $File "$Name.weight") + (Read-ChatterboxNumbers $File "$Name.bias")) }

# The text model's words, from vocab.json, merges.txt and added_tokens.json in the folder of the weights.
function Open-ChatterboxWords([string] $Root, [string] $Folder) {
    Import-ChatterboxStages $Root; $Folder = (Resolve-Path -LiteralPath $Folder).Path
    $read = { param($name) $names = [Collections.Generic.List[string]]::new(); $numbers = [Collections.Generic.List[int]]::new(); $path = "$Folder/$name"
        if ([IO.File]::Exists($path)) { $bytes = [IO.File]::ReadAllBytes($path); foreach ($part in ([type] 'JsonPart')::Read(([type] 'ByteSource')::Over($bytes), 0, $bytes.Length).Parts) { $names.Add($part.Name); $numbers.Add([int] $part.Whole()) } }
        @{ Names = $names.ToArray(); Numbers = $numbers.ToArray() } }
    $pieces = & $read 'vocab.json'; $tags = & $read 'added_tokens.json'
    ([type] 'ChatterboxWords')::Create($pieces.Names, $pieces.Numbers, [IO.File]::ReadAllLines("$Folder/merges.txt"), $tags.Names, $tags.Numbers)
}
function ConvertTo-ChatterboxText($Words, [string] $Text) { , $Words.Tokens(([type] 'ChatterboxWords')::Tidy($Text)) }

function Open-ChatterboxTokens([string] $Root, [string] $Weights, [int] $Threads = [Math]::Min(8, [Environment]::ProcessorCount)) {
    Import-ChatterboxStages $Root; $file = ([type] 'Safetensors')::Open((Resolve-Path -LiteralPath $Weights).Path)
    try {
        $m = ([type] 'ChatterboxTokens')::new(); $m.Threads = $Threads; $layers = 0..23
        $m.Query = @($layers.ForEach({ Read-ChatterboxMatrix $file "tfmr.h.$_.attn.c_attn" -Turned })); $m.Join = @($layers.ForEach({ Read-ChatterboxMatrix $file "tfmr.h.$_.attn.c_proj" -Turned }))
        $m.Widen = @($layers.ForEach({ Read-ChatterboxMatrix $file "tfmr.h.$_.mlp.c_fc" -Turned })); $m.Narrow = @($layers.ForEach({ Read-ChatterboxMatrix $file "tfmr.h.$_.mlp.c_proj" -Turned }))
        $one = [float[][]]::new(24); $two = [float[][]]::new(24); foreach ($l in $layers) { $one[$l] = Read-ChatterboxNorm $file "tfmr.h.$l.ln_1"; $two[$l] = Read-ChatterboxNorm $file "tfmr.h.$l.ln_2" }
        $m.NormOne = $one; $m.NormTwo = $two; $m.NormEnd = Read-ChatterboxNorm $file 'tfmr.ln_f'
        $m.Voice = Read-ChatterboxMatrix $file 'cond_enc.spkr_enc'; $m.Head = Read-ChatterboxMatrix $file 'speech_head'
        $m.SpeechTable = Read-ChatterboxNumbers $file 'speech_emb.weight'; $m.TextTable = Read-ChatterboxNumbers $file 'text_emb.weight'; $m.Places = Read-ChatterboxNumbers $file 'tfmr.wpe.weight'
        $m.Temperature = 0.8; $m.Top = 1000; $m.Mass = 0.95; $m.Penalty = 1.2; $m
    } finally { $file.Close() }
}

function Open-ChatterboxMel([string] $Root, [string] $Weights, [int] $Threads = [Math]::Min(8, [Environment]::ProcessorCount)) {
    Import-ChatterboxStages $Root; $file = ([type] 'Safetensors')::Open((Resolve-Path -LiteralPath $Weights).Path)
    $slow = { param($name) $l = ([type] 'ChatterboxLayer')::new()
        foreach ($pair in @('Q', 'self_attn.linear_q'), @('K', 'self_attn.linear_k'), @('V', 'self_attn.linear_v'), @('Place', 'self_attn.linear_pos'), @('Join', 'self_attn.linear_out'), @('Widen', 'feed_forward.w_1'), @('Narrow', 'feed_forward.w_2')) { $l.($pair[0]) = Read-ChatterboxMatrix $file "$name.$($pair[1])" }
        $l.BiasU = Read-ChatterboxNumbers $file "$name.self_attn.pos_bias_u"; $l.BiasV = Read-ChatterboxNumbers $file "$name.self_attn.pos_bias_v"; $l.NormOne = Read-ChatterboxNorm $file "$name.norm_mha"; $l.NormTwo = Read-ChatterboxNorm $file "$name.norm_ff"; $l }
    $quick = { param($name) $l = ([type] 'ChatterboxLayer')::new()
        foreach ($pair in @('Q', 'attn1.to_q'), @('K', 'attn1.to_k'), @('V', 'attn1.to_v'), @('Join', 'attn1.to_out.0'), @('Widen', 'ff.net.0.proj'), @('Narrow', 'ff.net.2')) { $l.($pair[0]) = Read-ChatterboxMatrix $file "$name.$($pair[1])" }
        $l.NormOne = Read-ChatterboxNorm $file "$name.norm1"; $l.NormTwo = Read-ChatterboxNorm $file "$name.norm3"; $l }
    try {
        $m = ([type] 'ChatterboxMel')::new(); $m.Threads = $Threads; $at = 'flow.encoder'
        $m.TokenTable = Read-ChatterboxNumbers $file 'flow.input_embedding.weight'; $m.Speaker = Read-ChatterboxMatrix $file 'flow.spk_embed_affine_layer'; $m.ToMel = Read-ChatterboxMatrix $file 'flow.encoder_proj'
        $m.EnterOne = Read-ChatterboxMatrix $file "$at.embed.out.0"; $m.EnterOneNorm = Read-ChatterboxNorm $file "$at.embed.out.1"; $m.EnterTwo = Read-ChatterboxMatrix $file "$at.up_embed.out.0"; $m.EnterTwoNorm = Read-ChatterboxNorm $file "$at.up_embed.out.1"
        $m.AheadOne = Read-ChatterboxMatrix $file "$at.pre_lookahead_layer.conv1"; $m.AheadTwo = Read-ChatterboxMatrix $file "$at.pre_lookahead_layer.conv2"; $m.Double = Read-ChatterboxMatrix $file "$at.up_layer.conv"; $m.EncoderNorm = Read-ChatterboxNorm $file "$at.after_norm"
        $m.Slow = @(foreach ($n in 0..5) { & $slow "$at.encoders.$n" }); $m.Fast = @(foreach ($n in 0..3) { & $slow "$at.up_encoders.$n" })
        $at = 'flow.decoder.estimator'; $m.TimeOne = Read-ChatterboxMatrix $file "$at.time_mlp.linear_1"; $m.TimeTwo = Read-ChatterboxMatrix $file "$at.time_mlp.linear_2"; $m.TimeMix = Read-ChatterboxMatrix $file "$at.time_embed_mixer"
        $m.Blocks = @(foreach ($name in @('down_blocks.0') + (0..11).ForEach({ "mid_blocks.$_" }) + 'up_blocks.0') { $b = ([type] 'ChatterboxBlock')::new(); $of = "$at.$name.0"
            $b.One = Read-ChatterboxMatrix $file "$of.block1.block.0"; $b.NormOne = Read-ChatterboxNorm $file "$of.block1.block.2"; $b.Two = Read-ChatterboxMatrix $file "$of.block2.block.0"; $b.NormTwo = Read-ChatterboxNorm $file "$of.block2.block.2"
            $b.Time = Read-ChatterboxMatrix $file "$of.mlp.1"; $b.Past = Read-ChatterboxMatrix $file "$of.res_conv"; $b.Layers = @(foreach ($n in 0..3) { & $quick "$at.$name.1.$n" }); $b })
        $m.DownEnd = Read-ChatterboxMatrix $file "$at.down_blocks.0.2"; $m.UpEnd = Read-ChatterboxMatrix $file "$at.up_blocks.0.2"
        $m.Final = Read-ChatterboxMatrix $file "$at.final_block.block.0"; $m.FinalNorm = Read-ChatterboxNorm $file "$at.final_block.block.2"; $m.Out = Read-ChatterboxMatrix $file "$at.final_proj"; $m
    } finally { $file.Close() }
}

function Start-ChatterboxThreads($Stage, [string] $Kind) {
    $Stage.Ready(); $go = [Action[]]@(for ($n = 0; $n -lt $Stage.Threads; $n++) { $one = ([type] 'ChatterboxThread')::new(); $one.Me = $n; $one.$Kind = $Stage; [Action][Delegate]::CreateDelegate([Action], $one, 'Go') })
    # Threads of their own: they wait for each other, so all must run at once.
    $tasks = [Threading.Tasks.Task[]]@(foreach ($one in $go) { [Threading.Tasks.Task]::Factory.StartNew($one, [Threading.CancellationToken]::None, [Threading.Tasks.TaskCreationOptions]::LongRunning, [Threading.Tasks.TaskScheduler]::Default) })
    # A thread that fails would leave the others waiting for it: let them go, and say what it was.
    while (!$tasks.Where({ !$_.IsCompleted }).Count -eq 0) { $null = [Threading.Tasks.Task]::WaitAny($tasks.Where({ !$_.IsCompleted })); if ($tasks.Where({ $_.IsFaulted }).Count) { break } }
    $bad = $tasks.Where({ $_.IsFaulted }, 'First'); if ($bad) { $Stage.Gate.RemoveParticipants($Stage.Gate.ParticipantCount - 1); throw $bad[0].Exception.GetBaseException() }
}

# Speech tokens for text tokens, in a voice: Speaker (256 numbers) and Prompt (its own tokens). The same seed says the same.
function Invoke-ChatterboxTokens($Stage, $Voice, [int[]] $Text, [int] $Most = 1000, [int] $Seed = 17) {
    $Stage.Speaker = $Voice.Speaker; $Stage.Prompt = $Voice.Prompt; $Stage.Text = $Text; $Stage.Forced = $null
    $random = [Random]::new($Seed); $draws = [float[]]::new($Most); for ($i = 0; $i -lt $Most; $i++) { $draws[$i] = $random.NextSingle() }; $Stage.Draws = $draws
    Start-ChatterboxThreads $Stage Tokens; , [int[]]$Stage.Said[0..($Stage.Count - 1)]
}

# The mel, frames by 80 bands, for speech tokens in a voice: PromptTokens, PromptMel (frames by 80) and Print (192 numbers).
# Three tokens of silence go behind, as Chatterbox does it, and what is not speech is left out.
function Invoke-ChatterboxMel($Stage, $Voice, [int[]] $Tokens, [int] $Seed = 17, [float[]] $Noise) {
    $Stage.PromptTokens = $Voice.PromptTokens; $Stage.PromptMel = $Voice.PromptMel; $Stage.Voice = $Voice.Print
    $Stage.Tokens = [int[]](@($Tokens.Where({ $_ -lt 6561 })) + 4299, 4299, 4299); $count = 160 * ($Stage.PromptTokens.Length + $Stage.Tokens.Length)
    if (!$Noise) { $random = [Random]::new($Seed); $Noise = [float[]]::new($count); for ($i = 0; $i -lt $count; $i++) { $Noise[$i] = [Math]::Sqrt(-2 * [Math]::Log(1 - $random.NextDouble())) * [Math]::Cos(2 * [Math]::PI * $random.NextDouble()) } }
    $Stage.Noise = $Noise; Start-ChatterboxThreads $Stage Mel; , $Stage.Mel
}
