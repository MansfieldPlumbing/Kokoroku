#requires -Version 7.7
param([string]$BridgeRoot='/mnt/data/work/Kokoroku-Heart-Bridge',[string]$IndexedRoot='/mnt/data/work/Kokoroku-Heart-Indexed',[string]$Out=$PSScriptRoot,[ValidateSet('Capture','Evaluate')][string]$Run='Capture',[int]$StartCase=0,[int]$EndCase=11)
$ErrorActionPreference='Stop'
$originalPath="$BridgeRoot/tools/Invoke-KokoroGeneratorOnly.ps1"
$experimentalPath="$BridgeRoot/tools/Invoke-KokoroStageBridge.Experimental.ps1"
$source=[IO.File]::ReadAllText($originalPath)
$start='        $branches = [object[]]::new(3)'
$end='        $x = $average3.Invoke($branches[0], $branches[1], $branches[2])'
$i=$source.IndexOf($start);$j=$source.IndexOf($end,$i)+$end.Length
if($i -lt 0 -or $j -lt $i){throw 'Missing expected source seam'}
$original=$source.Substring($i,$j-$i)
$sub=@'
        if ($stage -eq 0 -and $script:StageBridgeMode -ne 'Original') {
            if ($script:StageBridgeMode -ne 'Bypass') {
                $x = Invoke-OfflineConv $x $frames 'experimental.stagebridge' -Padding $script:StageBridgePadding
            }
        } else {
            if ($stage -eq 0 -and $script:StageBridgeCapture) { Write-OfflineArray "$script:StageBridgePrefix-input.f32" $x }
__ORIGINAL__
            if ($stage -eq 0 -and $script:StageBridgeCapture) { Write-OfflineArray "$script:StageBridgePrefix-output.f32" $x }
        }
'@
$sub=$sub.Replace('__ORIGINAL__',$original)
$source=$source.Substring(0,$i)+$sub+$source.Substring($j)
[IO.File]::WriteAllText($experimentalPath,$source)
. $experimentalPath -Mode Library -CompiledAssembly "$BridgeRoot/Kokoro.OfflineRender.dll" -InputRepository $BridgeRoot -Threads 4 -Seed 1
. "$IndexedRoot/faculty/Open-FastHeartFrontend.ps1" -heartRoot $IndexedRoot
$cases=@('The sun is shining.','Please close the door.','She has a little dog.','It is a beautiful day.','A blue bird sang in the garden.','Did you bring your coat?','The clock struck twelve.','Put the books on the shelf.','We need more time.','The last train leaves at seven.','Six small birds flew north.','Keep the window open.')
$script:StageBridgeMode='Original';$script:StageBridgeCapture=$false;$script:StageBridgePadding=0;$script:StageBridgePrefix=''
$receipt=[Collections.Generic.List[object]]::new()
function Measure-Render($a,$draw,$case,$mode){
  $script:StageBridgeMode=$mode
  $script:StageBridgePrefix="$Out/captures/$case"
  $watch=[Diagnostics.Stopwatch]::StartNew()
  $profile.Clear()
  $pcm=Invoke-OfflineGenerator $a.Field $a.Style $a.F0 $draw.Uniform $draw.Harmonic $draw.Extra
  $ms=$watch.Elapsed.TotalMilliseconds
  Write-OfflineWave "$Out/audio/$case-$mode.wav" $pcm
  $receipt.Add([pscustomobject]@{Case=$case;Text=$cases[$case];Mode=$mode;Ticks=$a.F0.Length;Ms=$ms;Samples=$pcm.Length;Convs=$profile.Count})
  Write-Host "$case $mode $([math]::Round($ms,1)) ms, $($a.F0.Length) ticks"
  return ,$pcm
}
if($Run -eq 'Capture'){
 $script:StageBridgeCapture=$true
 for($case=$StartCase;$case -le $EndCase;$case++){
  $a=Get-FastHeartGeneratorInput $cases[$case];$draw=New-OfflineDraws ($a.F0.Length*300)
  $null=Measure-Render $a $draw $case 'Original'
  $receipt|Export-Csv "$Out/capture-$StartCase.csv" -NoTypeInformation
 }
}else{
 $models=@(Get-ChildItem "$Out/models/*.weights.f32" | Sort-Object Name)
 for($case=$StartCase;$case -le $EndCase;$case++){
  $a=Get-FastHeartGeneratorInput $cases[$case];$draw=New-OfflineDraws ($a.F0.Length*300)
  $null=Measure-Render $a $draw $case 'Original'
  $null=Measure-Render $a $draw $case 'Bypass'
  foreach($m in $models){
   $name=$m.Name.Replace('.weights.f32','');$k=[int]($name -replace '^k','');$script:StageBridgePadding=[int](($k-1)/2)
   $w=Read-OfflineArray $m.FullName ([float]) (256*256*$k);$b=Read-OfflineArray "$Out/models/$name.bias.f32" ([float]) 256
   $convolutionCache['decoder.module.experimental.stagebridge']=[pscustomobject]@{Weights=$w;Bias=$b;InputChannels=256;OutputChannels=256;Kernel=$k;Packed=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)}
   $null=Measure-Render $a $draw $case $name
  }
  $receipt|Export-Csv "$Out/evaluate-$StartCase.csv" -NoTypeInformation
 }
}
