#requires -Version 7.4
<#
.SYNOPSIS
Separates 7.8 seconds of music into six stems on the phone's Hexagon chip, compares them with the simulator's, and times it.

.DESCRIPTION
Runs the model twice: first everything in turn on one thread, then with the matrix unit, four vector threads and the copies side by side.
Uses this repository's own phone runner (tools/Invoke-GeneratorTailProbe.ps1), which borrows the Kokoro app for a minute and puts its files
back afterwards. Nothing plays, nothing is installed, and no phone identifier is written down.
Needs: a folder with the jobs (README.md says how to make it), and the phone on USB with the Kokoro app on it. The first time it copies 130 MB to the phone.
Leaves phone-whole-result.txt and the phone's six stems as WAV files.

.EXAMPLE
./Test-OnPhone.ps1 -Library C:\demucs-job
#>
param([Parameter(Mandatory)][string]$Library,[string]$Out=(Get-Location).Path,[ValidateSet('SM8550')][string]$Soc='SM8550',[ValidateSet('one','six')][string[]]$Jobs=@('one','six'))
$ErrorActionPreference='Stop'; $root=(Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path; $runner=Join-Path $root 'tools/Invoke-GeneratorTailProbe.ps1'
Import-Module (Join-Path $root 'tools/Kokoro.Evaluator.psm1') -Force
$file=Join-Path $Out 'phone-whole-result.txt'; $lines=[Collections.Generic.List[string]]::new(); $lines.Add("Phone chip: $Soc")
[string[]]$stems='drums','bass','other','vocals','guitar','piano'; [byte[]]$want=[IO.File]::ReadAllBytes((Join-Path $library 'expected.pcm')); $b=[int16[]]::new($want.Length/2); [Buffer]::BlockCopy($want,0,$b,0,$want.Length)

function Read-Answer([string]$Path,[string]$Folder){
    [byte[]]$got=[IO.File]::ReadAllBytes($Path); $m=Get-Content -Raw (Join-Path $Folder 'layers.json')|ConvertFrom-Json; [int]$head=$m.Head; [int]$n=$m.Layers.Count
    if($got.Length -ne $want.Length+$head){ throw "The phone sent $($got.Length) bytes, not $($want.Length+$head)." }
    if([BitConverter]::ToInt32($got,44) -ne 1){ $lines.Add("The job did not run to its end (stage $([BitConverter]::ToInt32($got,36)), $([BitConverter]::ToInt32($got,24)) bytes of fast memory). At stage 2 the phone had no fast memory in pages of 4 MB to give."); return }
    $a=[int16[]]::new($want.Length/2); [Buffer]::BlockCopy($got,$head,$a,0,$want.Length); [int]$samples=$a.Length/12
    if([Linq.Enumerable]::SequenceEqual($a,$b)){ $lines.Add('All six stems are the simulator''s, sample for sample.') }
    else{ $lines.Add('The stems are NOT the simulator''s:')                                                     # how far off, stem by stem
        foreach($s in 0..5){ [double]$signal=0; [double]$noise=0; [int]$bad=0; for([int]$k=2*$samples*$s;$k -lt 2*$samples*($s+1);$k++){ [double]$d=[double]$a[$k]-$b[$k]; if($d){ $bad++ }; $noise+=$d*$d; $signal+=[double]$b[$k]*$b[$k] }
            $lines.Add(('  {0,-7} {1,8} of {2} samples differ, {3:0.0} dB' -f $stems[$s],$bad,(2*$samples),(10*[Math]::Log10([Math]::Max(1e-9,$signal)/[Math]::Max(1e-9,$noise))))) } }
    # Ticks of 19.2 MHz. A row for each thread of each turn: when it came to each layer, when all threads were done, and at the end of the row how long it waited
    $at={ param($turn,$thread,$k) [BitConverter]::ToInt64($got,$m.Ticks+$m.Row*($turn*$m.Threads+$thread)+8*$k)/19200.0 }
    $first={ param($turn,$k) (0..($m.Threads-1)|ForEach-Object{ & $at $turn $_ $k }|Measure-Object -Minimum).Minimum }
    $turns=foreach($t in 0..($m.Turns-1)){ $x=0..$n|ForEach-Object{ & $first $t $_ }; ,[double[]](0..($n-1)|ForEach-Object{ $x[$_+1]-$x[$_] }) }
    $lines.Add(('{0,-14} {1}' -f 'ms a layer',((1..$m.Turns|ForEach-Object{ '{0,9}' -f "turn $_" }) -join '')))
    for([int]$l=0;$l -lt $n;$l++){ $lines.Add(('{0,-14} {1}' -f $m.Layers[$l],(($turns|ForEach-Object{ '{0,9:0.00}' -f $_[$l] }) -join ''))) }
    $sums=@($turns|ForEach-Object{ [Linq.Enumerable]::Sum([double[]]$_) }); $lines.Add(('{0,-14} {1}' -f 'all',(($sums|ForEach-Object{ '{0,9:0.0}' -f $_ }) -join ''))); [double]$best=($sums|Measure-Object -Minimum).Minimum
    if($m.Threads -gt 1){ $lines.Add('ms spent waiting: '+((0..($m.Threads-1)|ForEach-Object{ [int]$t=$_; '{0} {1:0.0}' -f @('matrix','vector 1','vector 2','vector 3','vector 4','copies')[$t],([BitConverter]::ToUInt32($got,$m.Ticks+$m.Row*(($m.Turns-1)*$m.Threads+$t)+$m.Row-4)/19200.0) }) -join ', ')) }
    $lines.Add(('{0:0} ms for 5.85 seconds of new music, {1:0.0} times as fast as it plays; a 3 minute song would take {2:0.0} seconds.' -f $best,(5850/$best),(31*$best/1000)))
    foreach($s in 0..5){ [int]$keep=343980; $pcm=[byte[]]::new(4*$keep); [int]$from=$s*($a.Length/6); for([int]$k=0;$k -lt 2*$keep;$k++){ [BitConverter]::GetBytes([int16][Math]::Clamp([Math]::Round($a[$from+$k]*$m.Step*32767*0.5),-32768,32767)).CopyTo($pcm,2*$k) }
        $w=[IO.BinaryWriter]::new([IO.File]::Create((Join-Path $Out "phone-$($stems[$s]).wav"))); $w.Write([Text.Encoding]::ASCII.GetBytes('RIFF')); $w.Write([int](36+$pcm.Length)); $w.Write([Text.Encoding]::ASCII.GetBytes('WAVEfmt ')); $w.Write(16); $w.Write([int16]1); $w.Write([int16]2); $w.Write(44100); $w.Write(176400); $w.Write([int16]4); $w.Write([int16]16); $w.Write([Text.Encoding]::ASCII.GetBytes('data')); $w.Write($pcm.Length); $w.Write($pcm); $w.Dispose() }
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
