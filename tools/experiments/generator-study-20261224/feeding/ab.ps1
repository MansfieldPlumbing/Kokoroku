# First sound and the generator's exact input (field, pitch, noise and level slots), old against new session code. The stand-in is the
# generator; it hashes every span it is given. One checkout per process.
param([string]$Root,[string]$Which='story')
$ErrorActionPreference='Stop'; $T='C:/Dev/tmp/live-generator-check'; $src=[IO.File]::ReadAllText("$Root/tools/Test-LiveSession.ps1")
$add=@'
    if($Part -ceq 'Document'){ $story=[IO.File]::ReadAllLines('C:/Dev/tmp/live-generator-check/live-fixture-front/heart.txt')
        $sets=if($env:AB_WHICH -ceq 'story'){ ,@(,$story) } elseif($env:AB_WHICH -ceq 'time'){ 0..11 | ForEach-Object { ,$story[0..11] } } else { ,@('Yes.','No.','Maybe.','Try the shed.'); ,@('Yes.','Nobody had touched it since morning, so she stood by the window and tried to remember who else had a key.'); ,@('The kettle was already warm.','Yes.'); ,@($story[1],$story[0]); ,@($story[0],$story[3],$story[5]); ,@('Try the shed.'); ,@($story[2]); ,@('It took the better part of an hour to find the drawer, and when it opened there was only a folded map, two pencils, and a note that said, "Not here."','Try the shed.','No.') }
        foreach($say in $sets){ [Threading.Thread]::Sleep(300); $stand.Seen.Clear(); Start-KokoroLive $live; Add-KokoroLiveText $live $say; Wait-KokoroLive $live; $p=Get-KokoroLivePace $live; $first=[int]$live.FirstAt; $ms=[int]$live.Clock.Elapsed.TotalMilliseconds
            Add-KokoroLiveText $live $say; Wait-KokoroLive $live -Stop
            $all=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::ASCII.GetBytes(($stand.Seen -join ''))))
            "AB passages=$(@($say).Count) spans=$($stand.Seen.Count) input=$($all.Substring(0,16)) FirstMs=$first Starved=$([int]$p.StarvedMs) Ms=$ms" } }
    if($false){
'@
$key="    if(`$Part -ceq 'Document'){"; $at=$src.IndexOf($key); $src=$src.Substring(0,$at)+$add+$src.Substring($at+$key.Length)
$k2='$tail=$x; $from='; if(-not $src.Contains($k2)){ throw 'anchor' }
$src=$src.Replace($k2,'$slotAll=[byte[]]::new($r.SlotBytes); $M::Copy($slot,$slotAll,0,$slotAll.Length); $null=$Invoke.Seen.Add([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($slotAll))); $tail=$x; $from=')
$k3='$stand=@{'; $src=$src.Replace($k3,'$stand=@{Seen=[Collections.ArrayList]::new();')
$env:AB_WHICH=$Which
[IO.File]::WriteAllText("$Root/tools/ab-temp.ps1",$src)
& "$Root/tools/ab-temp.ps1" -Assembly $T/package-final/KokoroLiveInput.dll -Tables $T/live-fixture-front/tables.bin -Scales $T/live-fixture-front/scales.bin -Pair $T/pair-8206a70 -Part Document -Workers 3
