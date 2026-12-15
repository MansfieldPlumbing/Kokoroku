#requires -Version 7.7
param([ValidateSet('acquisition','inquiry-selection','evaluation-heldout')][string]$Split='acquisition',[int[]]$Ids=@())
$ErrorActionPreference='Stop'
$campaignRoot=$PSScriptRoot
$stock='/mnt/data/stock-oracle-20261215';$runtime='/mnt/data/heart-runtime-20261215/portable'
. "$stock/host/tools/Invoke-KokoroPrecomputedDecoder.ps1" -Mode Library -CompiledAssembly "$stock/prior/lib/Kokoro.OfflineRender.dll" -Threads 4 -Seed 17
$pronounce=[Reflection.Assembly]::LoadFrom("$runtime/Phonemizer.dll").GetType('CoreDriver',$true).GetMethod('Run').CreateDelegate([Func[string,object]])
$lines=@(Get-Content -LiteralPath "$campaignRoot/manifests/$Split.txt"|Where-Object{![string]::IsNullOrWhiteSpace($_)})
$prefix=switch($Split){'acquisition'{'A'}'inquiry-selection'{'I'}'evaluation-heldout'{'E'}}
if(!$Ids.Count){$Ids=1..$lines.Count}
foreach($idx in $Ids){
 if($idx -lt 1 -or $idx -gt $lines.Count){throw "Bad index $idx"}
 $id='{0}{1:D3}' -f $prefix,$idx;$text=$lines[$idx-1];$stem="$campaignRoot/captures/$id-Stock"
 if(Test-Path "$stem.json"){$meta=Get-Content "$stem.json" -Raw|ConvertFrom-Json;if($meta.Text -cne $text -or (Get-FileHash "$stem.bin").Hash -cne $meta.BinSHA256){throw "Existing capture mismatch $id"};continue}
 $p=$pronounce.Invoke($text);if(!$p.Complete){throw "Incomplete $id"};$phones=[string]$p.KokoroPhones
 $clock=[Diagnostics.Stopwatch]::StartNew();$r=Invoke-OfflineSpeech -Phonemes $phones -Voice af_heart -SkipGenerator;$clock.Stop()
 $m=$r.F0.Length;$sum=0;foreach($d in $r.Durations){$sum+=$d}
 if($r.Durations.Length -ne $phones.Length+2 -or $m -ne 2*$sum -or $r.N.Length -ne $m -or $r.Features.Length -ne 512*$m -or $r.AcousticStyle.Length -ne 128){throw "Alignment $id"}
 Write-OfflineArray "$stem.bin" $r.Features
 $meta=[ordered]@{Id=$id;Regime='RecoveredStockKokoro82M';Voice='af_heart';Seed=17;SkipGenerator=$true;Text=$text;Phones=$phones;Durations=$r.Durations;F0=$r.F0;N=$r.N;Style=$r.AcousticStyle;Ticks=$m;BinSHA256=(Get-FileHash "$stem.bin").Hash;ElapsedMs=$clock.Elapsed.TotalMilliseconds}
 $meta|ConvertTo-Json -Depth 4|Set-Content "$stem.json.tmp" -Encoding utf8;Move-Item "$stem.json.tmp" "$stem.json"
 [pscustomobject]@{Id=$id;Ticks=$m;Ms=$meta.ElapsedMs;Hash=$meta.BinSHA256}|Export-Csv "$campaignRoot/capture.csv" -NoTypeInformation -Append
 Write-Host "$id ticks=$m ms=$([math]::Round($meta.ElapsedMs))"
}
