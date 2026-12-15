# Experimental host witness. No upstream checkpoint available to this entrypoint.
param([string[]]$Utterance,[string]$Destination="$PSScriptRoot/output",[ValidateSet('FP32','Q16','Q8')][string]$Precision='Q8',[int]$WorkerCount=4,[switch]$Interactive,[int]$NoiseSeed=17)
$ErrorActionPreference='Stop'
$start=[Diagnostics.Stopwatch]::StartNew()
$homePath=$PSScriptRoot
if((Get-FileHash "$homePath/Kokoro.OfflineRender.dll").Hash -cne 'BBEC406C4BF75ABA9CDFDE90FA7DF64037C5A3AF9192C2F79ED92DF8FF2688AD'){throw 'Renderer pin mismatch'}
. "$homePath/tools/Invoke-KokoroGeneratorOnly.ps1" -Mode Library -CompiledAssembly "$homePath/Kokoro.OfflineRender.dll" -Threads $WorkerCount -Seed $NoiseSeed
if((Get-FileHash "$homePath/Phonemizer.dll").Hash -cne '0E42E746E5B076874CFD2BB1D79DC1BE694633901B39D12C8D393B46AFA6781B'){throw 'Phonemizer pin mismatch'}
$pronounce=[Reflection.Assembly]::LoadFrom("$homePath/Phonemizer.dll").GetType('CoreDriver',$true).GetMethod('Run').CreateDelegate([Func[string,object]])
. "$homePath/faculty/Sum.ps1"
. "$homePath/faculty/Operations.ps1"
. "$homePath/faculty/HeartScore.ps1"
. "$homePath/faculty/Open-QuantizedOperations.ps1"
. "$homePath/faculty/CompactOperations.ps1"
$expectedBanks=@{'HeartScore.bin'='965DEB72452CF7FE2576BDD758756798965E7BBCB272E9D3782FAFE3A91BCD5A';'Operations.bin'='DDF73BBEB3F6F062B50816E7A7633EB03FE4F5326120D59A1FCE002117AACC B2';'Operations-q16.bin'='BA649D003462B8DB5A23B7D620DF30825820C437B7404B54E961002F0484B772';'Operations-q8.bin'='99544119B3514B95B7329640FFC09CE7C DCEF8EF5B1534107786F8895EB32484'}
$bankFile=switch($Precision){'FP32'{'Operations.bin'};'Q16'{'Operations-q16.bin'};'Q8'{'Operations-q8.bin'}}
foreach($name in @("HeartScore.bin",$bankFile)){if((Get-FileHash "$homePath/faculty/$name").Hash -cne ($expectedBanks[$name].Replace(" ",""))){throw "Faculty pin mismatch: $name"}}
$scoreBank=Open-HeartScore "$homePath/faculty/HeartScore.bin"
$fieldBank=switch($Precision){'FP32'{Open-Operations "$homePath/faculty/Operations.bin"};'Q16'{Open-QuantizedOperations "$homePath/faculty/Operations-q16.bin" 16};'Q8'{Open-CompactOperations "$homePath/faculty/Operations-q8.bin"}}
$null=[IO.Directory]::CreateDirectory($Destination)
"Ready ($Precision) $($start.Elapsed.TotalMilliseconds) ms; generator-only tensor count $($checkpoint.Tensors.Count)"
function Invoke-HeartUtterance([string]$Sentence,[string]$File){
 $timer=[Diagnostics.Stopwatch]::StartNew();$result=$pronounce.Invoke($Sentence);$phones=[string]$result.KokoroPhones
 $phoneMs=$timer.Elapsed.TotalMilliseconds
 if(!$result.Complete -or !$phones -or $phones.Length -gt 510){throw 'Incomplete or oversized phoneme sequence'}
 $timer.Restart();$score=Invoke-HeartScore $scoreBank $phones;$scoreMs=$timer.Elapsed.TotalMilliseconds
 $timer.Restart();$field=if($Precision -ceq "Q8"){New-CompactField $fieldBank $phones $score 10}else{New-Field $fieldBank $phones $score 10};$fieldMs=$timer.Elapsed.TotalMilliseconds
 $timer.Restart();$voice=(Read-OfflineVoiceRow af_heart $phones.Length).Acoustic;$draw=New-OfflineDraws ($score.F.Length*300);$prepMs=$timer.Elapsed.TotalMilliseconds
 $timer.Restart();$pcm=Invoke-OfflineGenerator $field $voice $score.F $draw.Uniform $draw.Harmonic $draw.Extra;$genMs=$timer.Elapsed.TotalMilliseconds
 Write-OfflineWave $File $pcm
 [pscustomobject]@{Text=$Sentence;Phones=$phones;Precision=$Precision;Ticks=$score.F.Length;Seconds=$pcm.Length/24000;PhonemizerMs=$phoneMs;ScoreMs=$scoreMs;FieldMs=$fieldMs;VoiceDrawMs=$prepMs;GeneratorMs=$genMs;TotalMs=$phoneMs+$scoreMs+$fieldMs+$prepMs+$genMs;File=$File;Hash=(Get-FileHash $File).Hash;Status='Rendered';Error=''}
}
$counter=0
function Invoke-One([string]$Sentence,[int]$Id){
 $file=Join-Path $Destination ("{0}-{1}.wav" -f $Id,$Precision)
 try{$row=Invoke-HeartUtterance $Sentence $file}catch{$row=[pscustomobject]@{Text=$Sentence;Phones='';Precision=$Precision;Ticks=0;Seconds=0;PhonemizerMs=0;ScoreMs=0;FieldMs=0;VoiceDrawMs=0;GeneratorMs=0;TotalMs=0;File='';Hash='';Status='Rejected';Error=$_.Exception.Message}}
 $row | Export-Csv (Join-Path $Destination 'utterances.csv') -Append
 $row | Format-List
}
foreach($sentence in $Utterance){$counter++;Invoke-One $sentence $counter}
if($Interactive){while($true){$line=Read-Host 'Heart';if($line -ceq ':quit'){break};if([string]::IsNullOrWhiteSpace($line)){continue};$counter++;Invoke-One $line $counter}}
