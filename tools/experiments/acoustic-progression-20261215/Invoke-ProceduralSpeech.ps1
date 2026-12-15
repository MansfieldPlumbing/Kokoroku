#requires -Version 7.7
# Single af_heart query or ordered batch. Reuses the in-process decoder across lines.
# Phone mode sends a single fixed-size job. Select Host for the float reference generator.
param(
 [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string[]]$Sentences,
 [ValidateSet('Host','Phone','Features')][string]$Device='Host',
 [switch]$Shortcut,
 [ValidatePattern('^[a-zA-Z0-9_-]+$')][string]$Trial=('query-'+[guid]::NewGuid().ToString('N'))
)
$ErrorActionPreference='Stop'
$whole=[Diagnostics.Stopwatch]::StartNew()
$HostWave=$Device -eq 'Host'
$Arms=if($Shortcut){'decode.1'}else{'full'}
. "$PSScriptRoot/Open-Decoder.ps1"
$readWeight=(Get-Command Read-OfflineWeight).ScriptBlock
function Read-OfflineWeight([string]$Name,[switch]$GeneratorStyle){
 if(!$Name.StartsWith('decoder.module.',[StringComparison]::Ordinal)){throw "Unexpected upstream request $Name"}
 return ,(& $readWeight @PSBoundParameters)
}
. "$PSScriptRoot/Gestures.ps1"
Assert-Artifact "$lab/gestures48.bin" 'E69817CC6E3A59A38659C562DC5D8A76AE6B037F07E8877803EED69ABED3FF58'
$g=Open-Gestures "$lab/gestures48.bin"
$dest=(New-Item -ItemType Directory "$lab/$Trial").FullName
$originalBlock=(Get-Command Invoke-OfflineDecoderBlock).ScriptBlock
function Invoke-OfflineDecoderBlock([float[]]$InputValues,[int]$Frames,[float[]]$AcousticStyle,[string]$Name,[switch]$Upsample,[string]$Module='decoder.module.',[int]$FrameRate=40){
 if($Module -cne 'decoder.module.' -or $Name -cne $arm){return ,(& $originalBlock @PSBoundParameters)}
 $cin=[int]($InputValues.Length/$Frames)
 if($Upsample){$InputValues=$nearest2.Invoke($InputValues,$cin,$Frames);$Frames*=2}
 $shortcut=Invoke-OfflineConv $InputValues $Frames ($Name+'.conv1x1') -Module $Module
 return ,$residual.Invoke([float[]]::new($shortcut.Length),$shortcut,[float]0.70710677)
}
$i=0
foreach($phrase in $Sentences){
 $i++
 foreach($arm in $Arms){
  $profile.Clear()
  $watch=[Diagnostics.Stopwatch]::StartNew()
  $pron=$pronounce.Invoke($phrase)
  if(!$pron.Complete){throw "Unresolved $phrase"}
  $ph=$pron.KokoroPhones
  if($ph.Length -gt 510){throw 'Voice style lookup supports at most 510 phoneme symbols per request.'}
  $score=Get-GestureSpeech $g $ph
  $style=(Read-OfflineVoiceRow af_heart $ph.Length).Acoustic
  $asr=$align.Invoke($score.X,$score.D)
  $scoreMs=$watch.Elapsed.TotalMilliseconds
  $features=(Invoke-OfflineDecoder $asr $score.F $score.N $style -TokenDurations $score.D).Features
  $front=$watch.Elapsed.TotalMilliseconds
  $path="$dest/$i-$arm"
  $total=$null
  if($HostWave){
   $draw=New-OfflineDraws ($score.F.Length*300)
   $pcm=Invoke-OfflineGenerator $features $style $score.F $draw.Uniform $draw.Harmonic $draw.Extra
   $total=$watch.Elapsed.TotalMilliseconds
   Write-OfflineWave "$path.wav" $pcm
  }
  if($null -ne $script:OfflineTextEncoder -or $lstmCache.Count -or @($weightCache.Keys | Where-Object {$_ -notlike 'decoder.module.*'}).Count){throw 'Unexpected upstream access'}
  $buf=[byte[]]::new(4*$features.Length);[Buffer]::BlockCopy($features,0,$buf,0,$buf.Length);[IO.File]::WriteAllBytes("$path.bin",$buf)
  [ordered]@{Text=$phrase;Phones=$ph;ScoreMs=$scoreMs;Frontend=$front;PCM=$total;WS=[Environment]::WorkingSet;F0=$score.F;N=$score.N;Durations=$score.D} | ConvertTo-Json | Set-Content "$path.json"
  "$i $arm $scoreMs $front $total $($score.F.Length)"
 }
}
$weightCache.Keys | Sort-Object | Set-Content "$dest/weights.txt"
if($Device -eq 'Phone'){
 $cases=foreach($number in 1..$Sentences.Length){"$number-$Arms"}
 & "$PSScriptRoot/Invoke-Phone.ps1" -Trial $Trial -Cases $cases -Name "$Trial-device"
}
"OutputDirectory=$dest"
"TotalMs=$($whole.Elapsed.TotalMilliseconds)"
