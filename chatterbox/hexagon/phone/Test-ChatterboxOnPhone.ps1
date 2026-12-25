#requires -Version 7.4
<#
.SYNOPSIS
Turns one Chatterbox sentence into sound on the phone's Hexagon chip, compares it with the simulator's, and times it.

.DESCRIPTION
Runs Chatterbox's vocoder twice: first everything in turn on one thread, then with the matrix unit, four vector threads and the copies side by side.
Uses the repository's own phone runner (tools/Invoke-GeneratorTailProbe.ps1), which borrows the Kokoro app for a minute and puts its files
back afterwards. Nothing plays, nothing is installed, and no phone identifier is written down.
Needs: this folder, a checkout of this repository, and the phone on USB with the Kokoro app on it. The first time it copies 44 MB to the phone.
Leaves phone-chatterbox-result.txt and phone-chatterbox.wav.

.EXAMPLE
./Test-ChatterboxOnPhone.ps1 -Kokoroku C:\src\PowerML
#>
param([Parameter(Mandatory)][string]$Kokoroku,[ValidateSet('SM8550')][string]$Soc='SM8550',[ValidateSet('one','six')][string[]]$Jobs=@('one','six'))
$ErrorActionPreference='Stop'; $library=Join-Path $PSScriptRoot 'library'; $runner=Join-Path $Kokoroku 'tools/Invoke-GeneratorTailProbe.ps1'
if(!(Test-Path -LiteralPath $runner)){ throw "There is no checkout of this repository in $Kokoroku." }
Import-Module (Join-Path $Kokoroku 'tools/Kokoro.Evaluator.psm1') -Force
$file=Join-Path $PSScriptRoot 'phone-chatterbox-result.txt'; $lines=[Collections.Generic.List[string]]::new(); $lines.Add("Phone chip: $Soc")
[byte[]]$want=[IO.File]::ReadAllBytes((Join-Path $library 'expected.bin')); [string[]]$scales=[IO.File]::ReadAllLines((Join-Path $library 'scales.txt')); [int]$rows=$scales[0]; [double[]]$step=$scales[1..18]; [double]$seconds=($rows-1)*4/24000

# Each row has the level and the angle of 9 frequencies: back to 16 samples, 4 further on for each row, and added up under the window.
function Write-Sound([uint16[]]$Tiles,[string]$Path){
    $cos=[double[]]::new(144); $sin=[double[]]::new(144); $window=[double[]]::new(16); $sum=[double[]]::new(4*$rows+16); $level=[double[]]::new(4*$rows+16)
    for([int]$n=0;$n -lt 16;$n++){ $window[$n]=0.5-0.5*[Math]::Cos(2*[Math]::PI*$n/16); for([int]$k=0;$k -lt 9;$k++){ [double]$half=$k%8 ? 2 : 1; $cos[9*$n+$k]=$half*[Math]::Cos(2*[Math]::PI*$k*$n/16)/16; $sin[9*$n+$k]=$half*[Math]::Sin(2*[Math]::PI*$k*$n/16)/16 } }
    $re=[double[]]::new(9); $im=[double[]]::new(9)
    for([int]$r=0;$r -lt $rows;$r++){ [int]$at=1024*($r -shr 5)+64*(($r -band 31) -shr 1)+($r -band 1)
        for([int]$k=0;$k -lt 9;$k++){ [double]$m=[Math]::Min(100.0,[Math]::Exp(($Tiles[$at+2*$k]-32768)*$step[$k])); [double]$a=[Math]::Sin(($Tiles[$at+2*$k+18]-32768)*$step[$k+9]); $re[$k]=$m*[Math]::Cos($a); $im[$k]=$m*[Math]::Sin($a) }
        for([int]$n=0;$n -lt 16;$n++){ [double]$v=0; for([int]$k=0;$k -lt 9;$k++){ $v+=$re[$k]*$cos[9*$n+$k]-$im[$k]*$sin[9*$n+$k] }; $sum[4*$r+$n]+=$v*$window[$n]; $level[4*$r+$n]+=$window[$n]*$window[$n] } }
    [int]$count=4*($rows-1); $pcm=[byte[]]::new(2*$count); for([int]$i=0;$i -lt $count;$i++){ [BitConverter]::GetBytes([int16][Math]::Round(32767*[Math]::Clamp($sum[$i+8]/$level[$i+8],-0.99,0.99))).CopyTo($pcm,2*$i) }
    $w=[IO.BinaryWriter]::new([IO.File]::Create($Path)); $w.Write([Text.Encoding]::ASCII.GetBytes('RIFF')); $w.Write([int](36+$pcm.Length)); $w.Write([Text.Encoding]::ASCII.GetBytes('WAVEfmt ')); $w.Write(16); $w.Write([int16]1); $w.Write([int16]1); $w.Write(24000); $w.Write(48000); $w.Write([int16]2); $w.Write([int16]16); $w.Write([Text.Encoding]::ASCII.GetBytes('data')); $w.Write([int]$pcm.Length); $w.Write($pcm); $w.Dispose()
}
function Read-Answer([string]$Path,[string]$folder){
    [byte[]]$got=[IO.File]::ReadAllBytes($Path); $m=Get-Content -Raw (Join-Path $folder 'layout.txt')|ConvertFrom-StringData; foreach($name in 'Threads','Turns','Ticks','Row','Head','At'){ $m[$name]=[int]$m[$name] }; $m.Layers=[string[]]$m.Layers.Split(', '); [int]$head=$m.Head+$m.At; [int]$n=$m.Layers.Count
    if($got.Length -lt $want.Length+$head){ throw "The phone sent $($got.Length) bytes, fewer than $($want.Length+$head)." }
    if([BitConverter]::ToInt32($got,44) -ne 1){ $lines.Add('The job did not reach its end.') }
    $a=[uint16[]]::new($want.Length/2); $b=[uint16[]]::new($want.Length/2); [Buffer]::BlockCopy($got,$head,$a,0,$want.Length); [Buffer]::BlockCopy($want,0,$b,0,$want.Length)
    if([Linq.Enumerable]::SequenceEqual($a,$b)){ $lines.Add('Every number is the simulator''s.') }
    else{ [double]$signal=0; [double]$noise=0; [int]$bad=0; for([int]$k=0;$k -lt $a.Length;$k++){ [double]$d=[double]$a[$k]-$b[$k]; if($d){ $bad++ }; $noise+=$d*$d; $signal+=[Math]::Pow($b[$k]-32768.0,2) }; $lines.Add(('NOT the simulator''s numbers: {0} of {1} differ, {2:0.0} dB' -f $bad,$a.Length,(10*[Math]::Log10([Math]::Max(1e-9,$signal)/[Math]::Max(1e-9,$noise))))) }
    # Ticks of 19.2 MHz. A row for each thread of each turn: when it came to each layer, when all threads were done, and at the end of the row how long it waited
    $at={ param($turn,$thread,$k) [BitConverter]::ToInt64($got,$m.Ticks+$m.Row*($turn*$m.Threads+$thread)+8*$k)/19200.0 }
    $first={ param($turn,$k) (0..($m.Threads-1)|ForEach-Object{ & $at $turn $_ $k }|Measure-Object -Minimum).Minimum }
    $turns=foreach($t in 0..($m.Turns-1)){ $x=0..$n|ForEach-Object{ & $first $t $_ }; ,[double[]](0..($n-1)|ForEach-Object{ $x[$_+1]-$x[$_] }) }
    $lines.Add(('{0,-14} {1}' -f 'ms a part',((1..$m.Turns|ForEach-Object{ '{0,9}' -f "turn $_" }) -join '')))
    for([int]$l=0;$l -lt $n;$l++){ $lines.Add(('{0,-14} {1}' -f $m.Layers[$l],(($turns|ForEach-Object{ '{0,9:0.00}' -f $_[$l] }) -join ''))) }
    $sums=@($turns|ForEach-Object{ [Linq.Enumerable]::Sum([double[]]$_) }); $lines.Add(('{0,-14} {1}' -f 'all',(($sums|ForEach-Object{ '{0,9:0.0}' -f $_ }) -join ''))); [double]$best=($sums|Measure-Object -Minimum).Minimum
    if($m.Threads -gt 1){ $lines.Add('ms spent waiting: '+((0..($m.Threads-1)|ForEach-Object{ [int]$t=$_; '{0} {1:0.0}' -f @('matrix','vector 1','vector 2','vector 3','vector 4','copies')[$t],([BitConverter]::ToUInt32($got,$m.Ticks+$m.Row*(($m.Turns-1)*$m.Threads+$t)+$m.Row-4)/19200.0) }) -join ', ')) }
    $lines.Add(('{0:0.0} ms for {1:0.00} seconds of speech, {2:0} times as fast as it plays. This is the vocoder only, not the text part.' -f $best,$seconds,(1000*$seconds/$best)))
    Write-Sound $a (Join-Path $PSScriptRoot 'phone-chatterbox.wav')
}

foreach($job in $Jobs){
    $lines.Add(''); $lines.Add($(if($job -eq 'one'){ '== Everything in turn, one thread' }else{ '== Six threads side by side' })); $folder=Join-Path $library $job
    try{
        $said=@(& $runner -EmissionDirectory $folder -FixtureDirectory $library -Soc $Soc -Adb (Get-KokoroAdbClient) -Runs 1 -Silent -ResidentPayloads -SharedWorkspace -CapturePcm -TimeoutSeconds 300); $text=$said -join "`n"
        $found=[regex]::Match($text,'(?m)^PcmPath=(.+?)\s*$')
        if($found.Success){ Read-Answer $found.Groups[1].Value $folder; $lines.Add(([regex]::Matches($text,'(?m)^(Run=\d InvokeRc.*|ResidentPayloads=.*|Passed=.*|StartupRestored=.*)$').Value -join "`n")) }
        else{ $lines.Add('The phone gave no answer. What the runner said:'); $lines.Add($text) }
    }catch{ $lines.Add("It stopped: $_") }
    [IO.File]::WriteAllLines($file,$lines)
}
$lines; "Written to $file"
