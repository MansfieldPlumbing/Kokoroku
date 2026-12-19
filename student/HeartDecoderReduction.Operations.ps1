# Loaded into the existing offline renderer's module, outside deployment.
function Invoke-ReducedDecoderNorm([float[]] $Values, [int] $Frames, [float[]] $Style, [string] $Name, [hashtable] $Plan) {
    $channels = [int]($Values.Length / $Frames)
    $prefix = "decoder.module.$Name"
    if (!$adaInCache.ContainsKey($prefix)) {
        $weight = [float[]]::new($channels); [Array]::Fill($weight,[float]1)
        $bias = [float[]]::new($channels)
        if ($checkpoint.Tensors.Contains("$prefix.norm.weight")) { $weight = Read-OfflineWeight "$prefix.norm.weight" }
        if ($checkpoint.Tensors.Contains("$prefix.norm.bias")) { $bias = Read-OfflineWeight "$prefix.norm.bias" }
        $adaInCache.Add($prefix, @{Fc=(Read-OfflineWeight "$prefix.fc.weight"); Bias=(Read-OfflineWeight "$prefix.fc.bias"); NormWeight=$weight; NormBias=$bias})
    }
    $site = $adaInCache[$prefix]
    if (!$Plan.StyleProjection.ContainsKey($Name)) {
        $Plan.StyleProjection.Add($Name, $reductionKernel::Style($Style,$site.Fc,$site.Bias))
    }
    $norm = $Plan['Norm']
    if ($Plan['NormBlocks'] -and ($Name -creplace '\.norm[12]$','') -cnotin $Plan['NormBlocks']) { $norm = 'Live' }
    $levels = if ($norm -ceq 'Donor') { $Plan.Donor[$Name] }
        else { $reductionKernel::Levels($Values,$Frames,(Get-OfflineSiteTokenFrames $levelContext.Durations $Frames)) }
    return ,($reductionKernel::Normalize($Values,$Frames,$Plan.StyleProjection[$Name],$site.NormWeight,$site.NormBias,$levels,
        (!$Plan['NoActivation'] -and $Name -cnotin $Plan['LinearSites']),($norm -ceq 'SharedVariance')))
}

function Invoke-ReducedDecoderMix([float[]] $Values, [int] $Frames, [string] $Name, [bool] $Center) {
    if (!$Center) { return ,(Invoke-OfflineConv $Values $Frames $Name -Padding 1) }
    $key = "decoder.module.$Name.center"
    if (!$convolutionCache.ContainsKey($key)) {
        $conv = Get-OfflineConvolution $Name 1 $false
        if ($conv.Kernel -ne 3) { throw 'Center-tap probe requires a three-tap convolution.' }
        $convolutionCache.Add($key,@{Weights=$reductionKernel::Center($conv.Weights);Bias=$conv.Bias;
            InputChannels=$conv.InputChannels;OutputChannels=$conv.OutputChannels;Kernel=1;Packed=@{}})
    }
    return ,(Invoke-OfflineConv $Values $Frames "$Name.center")
}

function Invoke-ReducedDecoderBlock([float[]] $InputValues, [int] $Frames, [float[]] $Style, [string] $Name, [bool] $Upsample, [hashtable] $Plan) {
    $cin = [int]($InputValues.Length / $Frames)
    $outputFrames = $Frames
    if ($Upsample) { $outputFrames *= 2 }
    $center = $Plan['Center'] -ceq 'All' -or ($Plan['Center'] -ceq 'Final' -and $Upsample)
    $next = $null
    if (!$Plan['ShortcutOnly'] -or !$Upsample) {
        $next = Invoke-ReducedDecoderNorm $InputValues $Frames $Style "$Name.norm1" $Plan
        if ($Upsample) {
            if ($Plan['Nearest']) { $next = $nearest2.Invoke($next,$cin,$Frames) }
            elseif ($Plan['LegacyPool']) { $next = Invoke-OfflineConv $next $Frames "$Name.pool" -Stride 2 -Padding 1 -Groups $cin -Transpose -OutputPadding 1 }
            else {
                $pool = Get-OfflineConvolution "$Name.pool" $cin $true
                $next = $reductionKernel::Expand($next,$Frames,$pool.Weights,$pool.Bias)
                $profile.Add([pscustomobject]@{Stage="$Name.pool";Kind='Polyphase';Frames=$outputFrames})
            }
        }
        $next = Invoke-ReducedDecoderMix $next $outputFrames "$Name.conv1" ($center -or "$Name.conv1" -cin $Plan['CenterSites'])
        $next = Invoke-ReducedDecoderNorm $next $outputFrames $Style "$Name.norm2" $Plan
        $next = Invoke-ReducedDecoderMix $next $outputFrames "$Name.conv2" ($center -or "$Name.conv2" -cin $Plan['CenterSites'])
    }
    $cout = if ($null -ne $next) { [int]($next.Length / $outputFrames) } else { 512 }
    $shortcut = $InputValues
    if (!$Plan['NoShortcut']) {
        if ($cin -ne $cout) { $shortcut = Invoke-OfflineConv $shortcut $Frames "$Name.conv1x1" }
        if ($Upsample) { $shortcut = $nearest2.Invoke($shortcut,$cout,$Frames) }
    }
    if ($null -eq $next) { $next = [float[]]::new($shortcut.Length) }
    if ($Plan['NoShortcut']) { $shortcut = [float[]]::new($next.Length) }
    return ,($residual.Invoke($next,$shortcut,[float]0.70710677))
}
