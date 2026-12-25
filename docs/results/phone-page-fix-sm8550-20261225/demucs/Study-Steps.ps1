#requires -Version 7.4
param([Parameter(Mandatory)][ValidateSet('one','six')][string]$Job)
$ErrorActionPreference='Stop'; Add-Type -Path "$PSScriptRoot\..\Steps.cs"; $r='C:\dev\demucs-phone-whole\Demucs-whole-phone-test\library'
$p=[Package]::new("$r\$Job\libkokoro_generator_tail_skel.so","$r\weights.bin"); "== $Job, whole_here 0x$($p.Here.ToString('X'))"
$pairs=$p.Pairs(); $pairs|Where-Object{ $_.Value -in 0x780000,0x77FFFF,145260543,145260544 }|ForEach-Object{ '  size: file 0x{0:X} r{1} = 0x{2:X}' -f $_.LoAt,$_.Reg,$_.Value }
$lists=@($pairs|Where-Object{ $_.Value -ge 0x5DC7000 -and $_.Value -lt 145260544 -and $_.LoAt -gt 0x1700 -and $_.LoAt -lt 0x1C00 -and $_.Value%32 -eq 0 }); foreach($l in $lists){ $next=$pairs|Where-Object{ $_.LoAt -gt $l.HiAt }|Select-Object -First 1; '  list: file 0x{0:X} r{1} at 0x{2:X}, then file 0x{3:X} r{4} = {5}' -f $l.LoAt,$l.Reg,$l.Value,$next.LoAt,$next.Reg,$next.Value }
# the copy routine: what the first steps with a copy into fast memory call
$w=$p; foreach($l in $lists){ $next=$pairs|Where-Object{ $_.LoAt -gt $l.HiAt }|Select-Object -First 1; $n=[int]$next.Value; $by=@{}; for($i=0;$i -lt [Math]::Min($n,30000);$i++){ $o=$l.Value+32L*$i; if(($p.U($o) -band 0x3F) -in 0x13,0x1A){ $by["0x$($p.U($o+4).ToString('X'))"]++ } }; "  list at 0x$($l.Value.ToString('X')), $n steps; routines between tensors and fast memory: $(($by.GetEnumerator()|Sort-Object Value -Descending|Select-Object -First 4|ForEach-Object{ "$($_.Key) x$($_.Value)" }) -join ', ')"
    $copy=$by.GetEnumerator()|Sort-Object Value -Descending|Select-Object -First 1; if($copy){ $p.CopyAt=[Convert]::ToUInt32($copy.Key.Substring(2),16) }; $p.Study($l.Value,$n) }
