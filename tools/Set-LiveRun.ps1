# For a phone run of the live generator on a prepared fixture: writes input-ring.txt and runner-layout.json for $Spans spans
# beside live-layout.json, live-ring.json for a live session, and with -Fixture and -PaddedFixture a longer copy of a fixture, silent past its end.
param([Parameter(Mandatory)][string]$Emission,[Parameter(Mandatory)][int]$Spans,[string]$Fixture,[string]$PaddedFixture)
$ErrorActionPreference='Stop'
$live=Get-Content -LiteralPath (Join-Path $Emission 'live-layout.json') -Raw | ConvertFrom-Json -AsHashtable
$b0,$b1,$b2=$live.Builds; $n0=$b0.Ring.Spans.Count; $u0=$b0.LoopFirst; $closing=$n0-$b0.LoopEnd; $m=$Spans-$n0
if($Spans -lt $u0+1+$closing){ throw "A run needs at least $($u0+1+$closing) spans." }
$grow={param($a,$b,$c,$what) if($c-$b -ne $b-$a){ throw "$what is not linear in the length." }; $a+$m*($b-$a) }
foreach($k in 'Slots','At','MailboxAt','PcmAt','PcmSlotBytes','SlotBytes','XBytes','F0Bytes','SeedsAt'){ if($b1.Ring[$k] -ne $b0.Ring[$k] -or $b2.Ring[$k] -ne $b0.Ring[$k]){ throw "$k moves with the length." } }
if($b1.InputBytes -ne $b0.InputBytes -or $b1.OutputBytes -ne $b0.OutputBytes -or $b1.PcmOffset -ne $b0.PcmOffset){ throw 'The buffers grow with the length.' }
$row={param($build,$k) $r=$build.Ring.Spans[$k]; $p=$build.Ring.PcmSpans[$k]; ,[long[]]@($k,$r.XFirst,$r.XEnd,$r.F0First,$r.F0End,$p.T0,$p.T1) }
$rows=for($k=0;$k -lt $Spans;$k++){
    if($k -lt $u0){ $r=& $row $b0 $k }
    elseif($k -lt $Spans-$closing){ $a=& $row $b0 $u0; $z=& $row $b0 ($u0+1); $r=[long[]]::new(7); for($f=0;$f -lt 7;$f++){ $r[$f]=$a[$f]+($k-$u0)*($z[$f]-$a[$f]) } }
    else { $q=$k-($Spans-$closing); $a=& $row $b0 ($n0-$closing+$q); $z=& $row $b1 ($n0+1-$closing+$q); $r=[long[]]::new(7); for($f=0;$f -lt 7;$f++){ $r[$f]=$a[$f]+$m*($z[$f]-$a[$f]) } }
    $r[0]=$k; $r -join ' ' }
$frames=& $grow $b0.Frames $b1.Frames $b2.Frames 'Frames'; $source=& $grow $b0.Ring.SourceInputOffset $b1.Ring.SourceInputOffset $b2.Ring.SourceInputOffset 'The pitch place'
$seeds=& $grow $b0.Ring.FieldSeeds $b1.Ring.FieldSeeds $b2.Ring.FieldSeeds 'The seed place'; $field=& $grow $b0.Ring.FieldBytes $b1.Ring.FieldBytes $b2.Ring.FieldBytes 'The field'
$levels=$b0.Ring.Levels; $head=[ordered]@{Slots=$b0.Ring.Slots;At=$b0.Ring.At;MailboxAt=$b0.Ring.MailboxAt;PcmAt=$b0.Ring.PcmAt;PcmSlotBytes=$b0.Ring.PcmSlotBytes;FieldBytes=$field;FieldSeeds=$seeds;SlotBytes=$b0.Ring.SlotBytes
    XBytes=$b0.Ring.XBytes;F0Bytes=$b0.Ring.F0Bytes;SourceInputOffset=$source;InputBytes=$b0.InputBytes;SeedsAt=[Math]::Max(0,$b0.Ring.SeedsAt);LevelsAt=$(if($levels){$levels.At}else{0});LevelSlotBytes=$(if($levels){$levels.SlotBytes}else{0});EndMark=$Spans}
if($levels -and "$($levels.BanksAt)" -cne '128 221312 331904 405632'){ throw 'The level slot has moved.' }
@(@($head.Keys | ForEach-Object { "$_ $($head[$_])" }) -join ' ') + @($rows) | Set-Content (Join-Path $Emission 'input-ring.txt')
[pscustomobject]@{PcmOffset=$b0.PcmOffset;Tiles=$b0.Tiles;OutputBytes=$b0.OutputBytes;Samples=5*($frames-1);InputBytes=$b0.InputBytes;Speech='True';Runs=9} | ConvertTo-Json | Set-Content (Join-Path $Emission 'runner-layout.json')
# What Kokoro.LiveSession.ps1 needs (its Ring), whatever the length.
if($levels){ [ordered]@{Tiles=$b0.Tiles;InputBytes=$b0.InputBytes;OutputBytes=$b0.OutputBytes;Slots=$b0.Ring.Slots;At=$b0.Ring.At;SlotBytes=$b0.Ring.SlotBytes;XBytes=$b0.Ring.XBytes;SeedsAt=$b0.Ring.SeedsAt
    PcmAt=$b0.Ring.PcmAt;PcmSlotBytes=$b0.Ring.PcmSlotBytes;LevelsAt=$levels.At;LevelSlotBytes=$levels.SlotBytes;LoopFirst=$u0;Closing=$closing} | ConvertTo-Json | Set-Content (Join-Path $Emission 'live-ring.json') }
if($Fixture){
    $old=[IO.File]::ReadAllBytes((Join-Path $Fixture 'activations.bin')); if($old.Length -ne $b0.Ring.FieldBytes){ throw 'That fixture is not one of the first build.' }
    $new=[byte[]]::new($field); $blank=[uint16[]]::new($source/2); [Array]::Fill[uint16]($blank,32768); [Buffer]::BlockCopy($blank,0,$new,0,$source)
    # Field, then pitch, then seeds: each part is longer in the longer build.
    [Buffer]::BlockCopy($old,0,$new,0,$b0.Ring.SourceInputOffset); $pitch=4*[Math]::Floor(($b0.Frames-1)/60); [Buffer]::BlockCopy($old,$b0.Ring.SourceInputOffset,$new,$source,$pitch); [Buffer]::BlockCopy($old,$b0.Ring.FieldSeeds,$new,$seeds,8)
    $null=New-Item -ItemType Directory -Path $PaddedFixture; [IO.File]::WriteAllBytes((Join-Path $PaddedFixture 'activations.bin'),$new)
    foreach($name in 'weights.bin','tables.bin'){ [IO.File]::Copy((Join-Path $Fixture $name),(Join-Path $PaddedFixture $name)) } }
"Spans=$Spans Frames=$frames Samples=$(5*($frames-1)) FieldBytes=$field"
