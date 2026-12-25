# Copies the package and asks for all 8 MB of fast memory in 4 MB pages. The step lists and weights stay as they are: none of their matrix reads crosses 4 MB.
$ErrorActionPreference='Stop'; Add-Type -Path "$PSScriptRoot\..\Steps.cs"; $from='C:\dev\chatterbox-phone\Chatterbox-phone-test'; $to="$from-4mb-pages"
if(Test-Path $to){ throw "$to is already there" }; Copy-Item -Recurse $from $to
foreach($job in 'one','six'){ $so="$to\library\$job\libkokoro_generator_tail_skel.so"; $p=[Package]::new($so,"$to\library\weights.bin"); $old=$p.So.Clone(); $pairs=$p.Pairs()
  $ask=@($pairs|Where-Object{ $_.LoAt -eq 0x15D4 -and $_.Value -eq 0x780000 }); $least=@($pairs|Where-Object{ $_.LoAt -eq 0x1670 -and $_.Value -eq 0x77FFFF }); if($ask.Count -ne 1 -or $least.Count -ne 1){ throw 'sizes not found' }
  "$job all pairs with these sizes: $(@($pairs|Where-Object Value -in 0x780000,0x77FFFF).Count)"
  $p.Put($ask[0],[uint32]0x800000); $p.Put($least[0],[uint32]0x7FFFFF); [int]$z=0x15DC
  if($p.Code[$z/4] -ne 0x7800C002L -or $p.Code[$z/4+1] -ne 0x7800C003L){ throw 'page size argument not found' }
  [BitConverter]::GetBytes([uint32]0x7C00C002L).CopyTo($p.So,$z); [BitConverter]::GetBytes([uint32]0x7222C040L).CopyTo($p.So,$z+4)
  [IO.File]::WriteAllBytes($so,$p.So); $lf="$to\library\$job\runner-layout.json"; $j=Get-Content -Raw $lf|ConvertFrom-Json; $j.VtcmBytes=8388608; [IO.File]::WriteAllText($lf,($j|ConvertTo-Json))
  $d=@(0..($old.Length-1)|Where-Object{ $old[$_] -ne $p.So[$_] }); "$job bytes changed: $(($d|ForEach-Object{ '0x{0:X}' -f $_ }) -join ' ')" }
