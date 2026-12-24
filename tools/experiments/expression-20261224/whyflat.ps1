# Which step flattens "Why?": the pitch after every step that writes it.
$src="$PWD/Kokoroku.ps1"; . $src; $all=Open-Kokoroku $src 'C:/Dev/Kokoroku-Heart-release-assets' 'Preferred'; $script:n=0
foreach($name in 'Set-StudentMelody','Set-StudentReadingPitch','Set-StudentAccents','Set-StudentLeaned','Set-StudentLoneReplies','Set-StudentLoneFalls','Set-StudentQuestionVoice','Set-StudentAskingHeight','Set-StudentRises','Set-StudentVoicing'){
  $null=Set-PSBreakpoint -Command $name -Action ([scriptblock]::Create("`$p=Get-Variable pitch -Scope 1 -ValueOnly -ErrorAction Ignore; if(!`$p){`$p=`$pitch}; Write-Host 'before $name' ((`$p|?{`$_ -ge 40}|%{[int]`$_}) -join ' ')")) }
foreach($l in 'Why?'){ $m=Invoke-KokorokuStages $all $l @{} $null $false ([StudentReading]::new(42)) @{Bare=$true}; Write-Host 'end' (($m.F0|?{$_ -ge 40}|%{[int]$_}) -join ' ') }
