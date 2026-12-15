#requires -Version 7.7
$ErrorActionPreference='Stop'
$campaignRoot=$PSScriptRoot;$runtime='/mnt/data/heart-runtime-20261215/portable'
. "$runtime/tools/Invoke-KokoroGeneratorOnly.ps1" -Mode Library -CompiledAssembly "$runtime/Kokoro.OfflineRender.dll" -Threads 4 -Seed 17
$pronounce=[Reflection.Assembly]::LoadFrom("$runtime/Phonemizer.dll").GetType('CoreDriver',$true).GetMethod('Run').CreateDelegate([Func[string,object]])
. "$campaignRoot/source/Sum.ps1"
. "$campaignRoot/source/Operations.ps1"
. "$campaignRoot/source/HeartScore.ps1"
$scoreBank=Open-HeartScore "$runtime/faculty/HeartScore.bin"
$pilotBank=Open-Operations "$campaignRoot/StockPilot.bin"
$null=[IO.Directory]::CreateDirectory("$campaignRoot/audio")
$case=Get-Content "$campaignRoot/captures/E023-Stock.json" -Raw|ConvertFrom-Json
$p=$pronounce.Invoke($case.Text);if(!$p.Complete -or $p.KokoroPhones -cne $case.Phones){throw 'Pronunciation mismatch'}
$teacherScore=@{D=[int[]]$case.Durations;F=[float[]]$case.F0;N=[float[]]$case.N};$acquiredScore=Invoke-HeartScore $scoreBank $p.KokoroPhones
$stockField=Read-OfflineArray "$campaignRoot/captures/E023-Stock.bin" ([float]) (512*$teacherScore.F.Length)
$style=[float[]]$case.Style
$old=Open-Operations "$runtime/faculty/Operations.bin"
try{$null=New-Field $old $case.Phones $acquiredScore 10;throw 'Expected historical unseen key rejection'}catch{if($_.Exception.Message -notlike 'unseen *'){throw};"Original bank: $($_.Exception.Message)"|Set-Content "$campaignRoot/old-rejection.txt"}
$results=foreach($arm in 'Stock','MatchedScore','Procedural'){
 $s=if($arm -eq 'Procedural'){$acquiredScore}else{$teacherScore}
 $field=if($arm -eq 'Stock'){,$stockField}else{, (New-Field $pilotBank $p.KokoroPhones $s 10)}
 $draw=New-OfflineDraws ($s.F.Length*300)
 $clock=[Diagnostics.Stopwatch]::StartNew();$pcm=Invoke-OfflineGenerator $field $style $s.F $draw.Uniform $draw.Harmonic $draw.Extra;$clock.Stop()
 if($pcm.Length -ne $s.F.Length*300){throw 'PCM extent'}
 $f="$campaignRoot/audio/E023-$arm.wav";Write-OfflineWave $f $pcm
 [pscustomobject]@{Id='E023';Arm=$arm;Ticks=$s.F.Length;Samples=$pcm.Length;GeneratorMs=$clock.Elapsed.TotalMilliseconds;Sha256=(Get-FileHash $f).Hash;TensorCount=$checkpoint.Tensors.Count}
}
$results|Export-Csv "$campaignRoot/render.csv";$results|Format-Table
