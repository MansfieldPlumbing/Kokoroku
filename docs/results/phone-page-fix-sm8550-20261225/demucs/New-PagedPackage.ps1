# Makes the whole-model package again so that no matrix read crosses a page of fast memory (the crash of December 24):
# asks for all 8 MB in 4 MB pages, moves fast memory up by 464 KB, and copies the input of the tiles that would still cross to a slot of their own.
param([string]$From='C:\dev\demucs-phone-whole\Demucs-whole-phone-test',[string]$To='C:\dev\demucs-phone-whole\Demucs-whole-phone-test-4mb-pages')
$ErrorActionPreference='Stop'; Add-Type -Path "$PSScriptRoot\..\Steps.cs"; [long]$lists=0x5DC7000; [long]$shift=464KB; [long]$slot=76KB; [int]$slots=6; $src="$From\library"; $out="$To\library"
foreach($d in 'one','six'){ $null=New-Item -ItemType Directory -Force "$out\$d" }; Copy-Item "$From\README.md","$From\Test-WholeOnPhone.ps1" $To; foreach($n in 'tables.bin','expected.pcm','activations.bin','one\layers.json','six\layers.json'){ Copy-Item "$src\$n" "$out\$n" }
$body=[IO.MemoryStream]::new(); $packs=@{}; [long]$at=$lists
foreach($job in 'one','six'){ $p=[Package]::new("$src\$job\libkokoro_generator_tail_skel.so","$src\weights.bin"); $packs[$job]=$p; $pairs=$p.Pairs(); $p.CopyAt=0x1B0
    $places=@($pairs|Where-Object{ $_.LoAt -gt 0x17F0 -and $_.LoAt -lt 0x1C00 -and $_.Value -ge $lists -and $_.Value -lt 145260544 -and $_.Value%32 -eq 0 }); if($places.Count -ne @{one=1;six=6}[$job]){ throw "lists: $($places.Count)" }
    foreach($l in $places){ $n=$pairs|Where-Object{ $_.LoAt -gt $l.HiAt }|Select-Object -First 1; [int]$count=0; [string]$said=''; [int]$old=$n.Value; [long]$was=$l.Value; [byte[]]$new=$p.Fix($was,$old,$shift,$slot,$slots,[ref]$count,[ref]$said)
        "$job list at 0x$($was.ToString('X')): $old steps, now $count; $said"; '  '+$p.Same($new,0,$count,$was,$old,$shift); $p.Put($l,[uint32]$at); $p.Put($n,[uint32]$count); $body.Write($new,0,$new.Length); $at+=$new.Length } }
[long]$size=[long][Math]::Ceiling($at/4096)*4096
foreach($job in 'one','six'){ $p=$packs[$job]; $pairs=$p.Pairs(); $len=@($pairs|Where-Object Value -eq 145260543); $ask=@($pairs|Where-Object Value -eq 0x780000); $least=@($pairs|Where-Object Value -eq 0x77FFFF); if($len.Count -ne 1 -or $ask.Count -ne 1 -or $least.Count -ne 1){ throw 'sizes not found' }
    $p.Put($len[0],[uint32]($size-1)); $p.Put($ask[0],[uint32]0x800000); $p.Put($least[0],[uint32]0x7FFFFF)
    [int]$z=0x15DC; if($p.Code[$z/4] -ne 0x7800C002L -or $p.Code[$z/4+1] -ne 0x7800C003L){ throw 'the page size argument is not where it was' }      # r2 = 0, r3 = 0 ...
    [BitConverter]::GetBytes([uint32]0x7C00C002L).CopyTo($p.So,$z); [BitConverter]::GetBytes([uint32]0x7222C040L).CopyTo($p.So,$z+4)                     # ... now r3:2 = 0, then r2.h = 0x40: 4 MB
    [IO.File]::WriteAllBytes("$out\$job\libkokoro_generator_tail_skel.so",$p.So); $j=Get-Content -Raw "$src\$job\runner-layout.json"|ConvertFrom-Json; $j.WeightBytes=$size; $j.VtcmBytes=8388608; [IO.File]::WriteAllText("$out\$job\runner-layout.json",($j|ConvertTo-Json)) }
$f=[IO.File]::Create("$out\weights.bin"); $f.Write($packs.one.W,0,[int]$lists); $body.Position=0; $body.CopyTo($f); $f.SetLength($size); $f.Dispose(); "weights.bin: $size bytes"
