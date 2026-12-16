. "$PSScriptRoot/Prosody.ps1"
function Read-Table($reader){$map=New-Map;$n=$reader.ReadInt32();if($n -lt 0 -or $n -gt 100000){throw 'table size'};for($i=0;$i -lt $n;$i++){$key=$reader.ReadString();$v=[double[]]::new(18);for($j=0;$j -lt 18;$j++){$v[$j]=$reader.ReadDouble();if(![double]::IsFinite($v[$j])){throw 'invalid coefficient'}};$map.Add($key,$v)};return ,$map}

function Open-HeartScore([string]$path){
$reader=[IO.BinaryReader]::new([IO.File]::OpenRead($path));try{if($reader.ReadString() -cne 'HeartScore/1'){throw 'magic'};$choice=@(foreach($i in 0..2){[pscustomobject]@{View=$reader.ReadInt32();Shrink=$reader.ReadDouble()}});$model=@{Base=(Read-Table $reader);Residual=(Read-Table $reader)};if($reader.BaseStream.Position -ne $reader.BaseStream.Length){throw 'trailing data'}}finally{$reader.Dispose()}

return @{Model=$model;Choice=$choice}
}
function Invoke-HeartScore($retained,[string]$Phones,[switch]$VoiceThreshold75){
 $row=[ScoreRow]::new(('^'+$Phones+'$'),$null,$null,$null);$score=Get-AcquiredScore $retained.Model $row $retained.Choice
 if($VoiceThreshold75){for($i=0;$i -lt $score.F.Length;$i++){if($score.F[$i] -le 75){$score.F[$i]=0}}}
 return $score
}
