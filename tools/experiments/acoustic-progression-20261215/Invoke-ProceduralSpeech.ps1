#requires -Version 7.7
# Single af_heart query or ordered batch. Reuses the in-process decoder across lines.
# Phone mode sends a single fixed-size job. Select Host for the float reference generator.
param(
 [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string[]]$Sentences,
 [ValidateSet('Host','Phone','Features')][string]$Device='Host',
 [switch]$Shortcut,
 [ValidateSet('Control','Displaced','Recursive','Refit')][string]$Procedure='Control',
 [ValidateRange(0,510)][int]$Chunk=0,
 [switch]$WholeMoments,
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
if($Procedure -eq 'Control'){
 if($Chunk){throw 'Chunked scores require Displaced, Recursive or Refit.'}
 . "$PSScriptRoot/Gestures.ps1"
 Assert-Artifact "$lab/gestures48.bin" 'E69817CC6E3A59A38659C562DC5D8A76AE6B037F07E8877803EED69ABED3FF58'
 $g=Open-Gestures "$lab/gestures48.bin"
}else{
 . "$PSScriptRoot/Displaced.ps1"
 if($Procedure -eq 'Refit'){
  $path="$repo/build/gesture-columns/unique/refit/Recursive.bin"
  Assert-Artifact $path 'EEA3CD9A845DDE4551E5C2BC43F748C578975081F8EBEE7EFA84DE536C5D0E20'
 }elseif($Procedure -eq 'Recursive'){
  $path="$repo/build/gesture-columns/derived/Recursive.bin"
  Assert-Artifact $path 'EAD32457336D9EA8946BBB72B5BC6D147883F24D513621DF58AE72854150F41C'
 }else{
  $path="$repo/build/gesture-columns/motion/Motion.bin"
  Assert-Artifact $path '81BDF7A7EA345BC248F7D1AA61B84FFEF52FB9A4CA8D50E7265BE8EDB6D8A606'
 }
 $plan=Open-DisplacementScore $path
}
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
  if($Procedure -eq 'Control'){$score=Get-GestureSpeech $g $ph}
  else{
   if(!$Chunk){$values=Get-DisplacedRows $plan ('^'+$ph+'$')}
   else{
    $stream=New-DisplacementStream $plan
    $values=[float[]]::new(529*($ph.Length+2))
    for($t=0;$t -lt $ph.Length;$t+=$Chunk){
     $take=[math]::Min($Chunk,$ph.Length-$t)
     $piece=Add-DisplacementPhones $stream $ph.Substring($t,$take) -End:($t+$take -eq $ph.Length)
     [array]::Copy($piece.Values,0,$values,529*$piece.Start,$piece.Values.Length)
    }
   }
   $score=ConvertFrom-DisplacedRows $values $ph
  }
  $style=(Read-OfflineVoiceRow af_heart $ph.Length).Acoustic
  $asr=$align.Invoke($score.X,$score.D)
  $scoreMs=$watch.Elapsed.TotalMilliseconds
  $lengths=$score.D
  if($WholeMoments){$lengths=[int[]]@($score.F.Length/2)}
  $features=(Invoke-OfflineDecoder $asr $score.F $score.N $style -TokenDurations $lengths).Features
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
  [ordered]@{Text=$phrase;Procedure=$Procedure;Chunk=$Chunk;WholeMoments=$WholeMoments.IsPresent;Phones=$ph;ScoreMs=$scoreMs;Frontend=$front;PCM=$total;WS=[Environment]::WorkingSet;F0=$score.F;N=$score.N;Durations=$score.D} | ConvertTo-Json | Set-Content "$path.json"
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
