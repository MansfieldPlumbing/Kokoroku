# PROTOTYPE. Stock, ours, and "bare": ours with every step switched off that writes over the learned timing and melody.
$ErrorActionPreference='Stop'; $src="$PWD/Kokoroku.ps1"; . $src; $all=Open-Kokoroku $src 'C:/Dev/Kokoroku-Heart-release-assets' 'Preferred'
$g=Open-KokorokuGenerator $all; $d0="$PWD/build/lit/hatch"; $null=mkdir -Force $d0
function Out-Line($m,$name){ $f="$d0/$name.wav"; if([IO.File]::Exists($f)){[IO.File]::Delete($f)}; $pcm = & $g { param($f,$s,$p) $profile.Clear(); $d=New-OfflineDraws (300*$p.Length); [float[]]$o=Invoke-OfflineGenerator $f $s $p $d.Uniform $d.Harmonic $d.Extra; ,$o } $m.Field $m.Style $m.F0; Write-OfflineWave $f $pcm
  [IO.File]::WriteAllText("$d0/$name.json",(@{P=[string]$m.Read.KokoroPhones;D=[int[]]$m.Durations;F=[float[]]$m.F0;E=[float[]]$m.N;C=[int[]]$m.Contexts.Types;W=[string[]]$m.Contexts.Words;From=[int[]]$m.Contexts.From;To=[int[]]$m.Contexts.To}|ConvertTo-Json -Compress)); "$name $((Get-Date).ToString('T'))" }
$lines='Why?','Why, what a surprise!','Why wait for Walt White?','We were with him in my mind.','The rain had stopped by the time we reached the house.','She folded the letter twice and put it back in the drawer.'
$n=0; foreach($l in $lines){ $n++; Out-Line (Invoke-KokorokuStages $all $l @{} $null $false ([StudentReading]::new(42))) "$n-ours" }
$off='Set-StudentQuestionShapes','Set-StudentQuestionEnds','Set-StudentTurnTime','Set-StudentOpeningTime','Set-StudentTagTime','Set-StudentLoneTime','Set-StudentReadingTime','Set-StudentErTime','Set-StudentReadingPitch','Set-StudentAccents','Set-StudentLeaned','Set-StudentLoneReplies','Set-StudentLoneFalls','Set-StudentQuestionVoice','Set-StudentAskingHeight','Set-StudentRises','Set-StudentOpeningVoice'
foreach($f in $off){ if(!(Get-Command $f -EA Ignore)){"missing $f"}; Set-Item "function:$f" { } }
$n=0; foreach($l in $lines){ $n++; Out-Line (Invoke-KokorokuStages $all $l @{} $null $false $null) "$n-bare" }
$s=$all.With('Stock').With(@{Pronunciation='Objects'}); $n=0; foreach($l in $lines){ $n++; Out-Line (Invoke-KokorokuStages $s $l @{} $null $false ([StudentReading]::new(42))) "$n-stock" }
