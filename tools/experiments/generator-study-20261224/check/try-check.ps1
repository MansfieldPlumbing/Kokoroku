# The new check on steps generated earlier: their labels renamed to the live_* names it reads.
param($Tsv) $ErrorActionPreference='Stop'
[Diagnostics.Process]::GetCurrentProcess().PriorityClass='BelowNormal'; $clock=[Diagnostics.Stopwatch]::StartNew()
$env:KOKOROKU_ASSETS='C:/Dev/Kokoroku-Heart-release-assets'; . C:/Dev/Kokoroku-generator-live-state/Invoke-HexagonDevelopment.ps1; . C:/Dev/Kokoroku-generator-live-state/src/jobs/Kokoro.LiveStateCheck.ps1
$steps=[Collections.Generic.List[hashtable]]::new(1000000); $drop=0
foreach($line in [IO.File]::ReadLines($Tsv)){ $a=$line.Split("`t"); $h=@{Op=$a[1]}
    foreach($kv in $a[2].Split(' ')){ $e=$kv.IndexOf('='); if($e -gt 0){ $x=$kv.Substring($e+1); $n=0L; $h[$kv.Substring(0,$e)]=if([long]::TryParse($x,[ref]$n)){ $n } elseif($x -ceq 'True'){ $true } elseif($x -ceq 'False'){ $false } else { $x } } }
    if($a[1] -ceq 'label'){ if($h.Name -cmatch '^in_start__([cn]\d+)_\d+_(\d+)$'){ $h.Name="live_in_$($Matches[1])_$($Matches[2])" } elseif($h.Name -cmatch '^out_end__([cn]\d+)_\d+_\d+_(\d+)$'){ if([int]$Matches[2]){ $h.Name="live_out_$($Matches[1])_$($Matches[2])" } } }
    $steps.Add($h) }
$names=[Collections.Generic.HashSet[string]]::new([string[]]@($steps | Where-Object { $_.Op -ceq 'label' } | ForEach-Object { $_.Name }))
foreach($h in $steps){ if($h.Op -ceq 'label' -and $h.Name.StartsWith('live_in') -and -not $names.Contains($h.Name.Replace('_in_','_out_'))){ "no end for $($h.Name), left out"; $h.Name="was_$($h.Name)" } }
$info=Get-Content "$Tsv.info.json" -Raw | ConvertFrom-Json -AsHashtable; $list=(Get-Content C:/Dev/tmp/live-state/list-offset.txt -Raw).Trim()
"read after $([int]$clock.Elapsed.TotalSeconds) s"
# job.txt: a number, then the sections, then optionally the label after which one transfer is left out.
$last=''; $until=[datetime]::Now.AddMinutes(480)
while([datetime]::Now -lt $until){ $job=(Get-Content C:/Dev/tmp/live-state/job.txt -Raw -ea 0); if(-not $job -or $job -ceq $last){ Start-Sleep 3; continue }; $last=$job; $w=$job.Trim().Split(' '); if($w[0] -ceq 'stop'){ break }
  $map=[ordered]@{Pool=[long]$info['_c256'].pool;List=[long]$list;Threads=4;LoopSpan=2;Sections=[ordered]@{}}
  foreach($name in $w[1].Split(',')){ $i=$info[$name]; $reach=@{}; $ks=if($name -clike '_n*'){,7}else{3,7,11}
    for($branch=0;$branch -lt $ks.Count;$branch++){ for($st=0;$st -lt 6;$st++){ $half=($ks[$branch]-1)/2; $pair=(1+2*[math]::Floor($st/2))*$half; $side=$(if($st % 2){1}else{1+$st})*$half; $delay=if($st % 2){32-$pair}else{$pair}; $reach["b${branch}_s$st"]=@([long][math]::Floor((-$side-$delay)/32),[long][math]::Floor(($side-$delay+31)/32)) } }
    $map.Sections[$name]=[ordered]@{StateFrom=[long]$i.statefrom;StateBytes=[long]$i.statebytes;Slot=[long]$i.slot;Tile=[long]$i.tile;Planes=[long]$i.planes;Kms=[long]$i.kms;Ring=[long]$i.ring;JoinPlanes=65536L;JoinLow=65536L;Reach=$reach;Progress=$(if($name -ceq '_n256'){ @{At=2621440L;Count=4;Spans=@{1=186L;2=366L;6=1086L;7=1266L}} } )} }
  $held=$null; if($w.Count -gt 2){ $k=0; while($steps[$k].Name -cne $w[2]){ $k++ }; for($q=0;$q -le [int]$w[3];$k++){ if($steps[$k].Op -cin 'dmstart','dmlink'){ $q++ } }; $k--; $held=$steps[$k]; $steps[$k]=@{Op='syncht'} }
  $out=& { try{ . C:/Dev/Kokoroku-generator-live-state/src/jobs/Kokoro.LiveStateCheck.ps1; Test-KokoroLiveState -Steps $steps -Map $map; 'PASSED' } catch { "STOPPED $($_.Exception.Message) | $($_.ScriptStackTrace -replace "`n",' ; ')" } }
  if($held){ $steps[$k]=$held }; $out | Set-Content "C:/Dev/tmp/live-state/job-$($w[0]).log.part"; Move-Item -Force "C:/Dev/tmp/live-state/job-$($w[0]).log.part" "C:/Dev/tmp/live-state/job-$($w[0]).log" }
