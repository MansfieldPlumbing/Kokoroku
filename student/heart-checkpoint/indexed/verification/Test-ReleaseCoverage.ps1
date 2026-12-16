#requires -Version 7.7
# Diagnostic only: unsupported inputs are reported, not silently normalized or dropped.
$ErrorActionPreference='Stop';$root=Split-Path $PSScriptRoot -Parent
. "$root/faculty/Open-FastHeartFrontend.ps1" -heartRoot $root
$cases=@(
 'The quick brown fox jumps over the lazy dog.',
 'Dr. Smith arrived at 3:45 p.m. on Tuesday.',
 'I paid $42.50 for three kilograms of rice.',
 'The temperature was -5 degrees Celsius.',
 'In 2026, we began the experiment.',
 'NASA and the FBI released a report.',
 'Please read the lead sheet before the lead singer arrives.',
 'The wind will wind the spring.',
 'The bass player caught a bass.',
 'She said, "Wait!" Then he left.',
 'Well — perhaps we should try again; what do you think?',
 'The café was quiet, and José ordered tea.',
 'Kokoroku runs on Hexagon in PowerShell.',
 'Satsuma, Palatka, and Interlachen are in Florida.',
 'An extraordinary phonemizer synthesizes unfamiliar terminology.',
 'A quantum electrodynamic interaction can be described mathematically.',
 'Visit example.com for details.',
 'The rocket launched 🚀.',
 ('This extraordinarily long sentence is designed to investigate whether a continuous document can be read without allocating an unbounded acoustic field. '+('The speaker continued describing the scene while the audience listened carefully. '*20)),
 'Measure the vision carefully, especially the unusual vibration of the television.'
)
function Hash-Array([Array]$v){$b=[byte[]]::new([Buffer]::ByteLength($v));[Buffer]::BlockCopy($v,0,$b,0,$b.Length);[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($b))}
$rows=for($i=0;$i -lt $cases.Count;$i++){
 $text=$cases[$i];$phones='';$status='';$detail='';$ticks=0
 try{
  $r=$heartPronounce.Invoke($text);$phones=[string]$r.KokoroPhones
  if(!$r.Complete -or !$phones){$status='PhonemizerRejected';$detail=($r.UnresolvedSpans|ForEach-Object {$_.Word+':'+$_.Status}) -join '|'}
  elseif($phones.Length -gt 510){$status='ChunkingRequired';$detail="phoneme code units=$($phones.Length)"}
  else{
   $a=Get-FastHeartGeneratorInput $text;$b=Get-HeartGeneratorInput $text
   foreach($prop in 'Durations','F0','N','Style','Field'){if((Hash-Array $a.$prop) -cne (Hash-Array $b.$prop)){throw "Parity failure $prop"}}
   $status='Exact';$ticks=$a.F0.Length;$detail=$a.Precision
  }
 }catch{$status='AcousticRejected';$detail=$_.Exception.Message;if($detail -like '*Parity failure*'){throw}}
 Write-Host "$($i+1) $status $detail"
 [pscustomobject]@{Id=$i+1;Text=$text;Phones=$phones;PhoneLength=$phones.Length;Ticks=$ticks;Status=$status;Detail=$detail}
}
$rows|Export-Csv "$PSScriptRoot/release-coverage.csv"
$rows|Group-Object Status|Select-Object Name,Count|Format-Table
