param([string]$Job)
$ErrorActionPreference='Stop'; Add-Type -Path "$PSScriptRoot\..\Steps.cs"; $r='C:\dev\chatterbox-phone\Chatterbox-phone-test\library'
$p=[Package]::new("$r\$Job\libkokoro_generator_tail_skel.so","$r\weights.bin"); $pairs=$p.Pairs()
$lists=@($pairs|Where-Object{ $_.LoAt -ge 0x17F0 -and $_.LoAt -lt 0x1C00 -and $_.Value -ge 0x2803000 -and $_.Value -lt 0x2A2A000 -and $_.Value%32 -eq 0 }); "== $Job, lists $($lists.Count)"
foreach($l in $lists){ $n=$pairs|Where-Object{ $_.LoAt -gt $l.HiAt }|Select-Object -First 1; $by=@{}; $kinds=@{}; $c=[int]$n.Value
  for($i=0;$i -lt $c;$i++){ $o=$l.Value+32L*$i; if(!$p.At($p.U($o+4)+$p.Here)){ $by["0x$($p.U($o+4).ToString('X')) k$($p.U($o) -band 63)"]++ }else{ $kinds["k$($p.U($o) -band 63)"]++ } }
  "list 0x$($l.Value.ToString('X')) $c steps ends 0x$(($l.Value+32L*$c).ToString('X')); others: $(($by.GetEnumerator()|Sort-Object Value -Descending|Select-Object -First 8|ForEach-Object{ "$($_.Key) x$($_.Value)" }) -join ', '); matrix kinds $(($kinds.GetEnumerator()|ForEach-Object{ "$($_.Key) x$($_.Value)" }) -join ', ')"
  if($kinds.Count){ $p.Study($l.Value,$c); $p.Reach($l.Value,$c,4MB); $p.Shifts($l.Value,$c,512KB) } }
