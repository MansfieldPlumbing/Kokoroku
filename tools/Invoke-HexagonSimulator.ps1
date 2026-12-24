#requires -Version 7.4
<#
.SYNOPSIS
Tests emitted Hexagon V73 libraries on Linux, without a phone, with Qualcomm's own assembler and simulator.

.DESCRIPTION
Testing only: nothing here builds or ships a kernel. Qualcomm's Hexagon SDK is downloaded from Qualcomm under its own
license, which covers developing and testing software for Qualcomm chips. Its files stay in -Root; never commit or
publish them.

Setup     Downloads and unpacks the SDK (3.1 GB download) into -Root. Needs -AcceptLicense.
Check     Disassembles -Library, assembles the text again with Qualcomm's assembler, which rejects illegal packets, and
          compares every word. Throws on a refused packet, a different word, or a packet whose only memory operation is
          not its last word (slot 0), the fault that hung the phone.
Run       Calls the library as FastRPC would: -InputFiles in order, then one output buffer per -OutputBytes, written to
          -OutputDirectory as output0.bin and so on. Processor faults throw.
SelfTest  Emits a small HMX convolution, checks and runs it, compares each output with arithmetic done here, and shows
          that Check refuses a packet in the wrong order.

The simulator runs HVX, HMX and VTCM under Qualcomm's QuRT. It proves results and legality. Its cycle counts are not
phone timings.

.EXAMPLE
tools/Invoke-HexagonSimulator.ps1 -Mode Check -Library build/conv/libkokoro_hmx_conv_run_skel.so
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('Setup', 'Check', 'Run', 'SelfTest')][string] $Mode,
    [string] $Root = $(if ($env:HEXAGON_SIMULATOR_ROOT) { $env:HEXAGON_SIMULATOR_ROOT } else { Join-Path $HOME '.cache/hexagon-simulator' }),
    [switch] $AcceptLicense,
    [string] $Library,
    [string[]] $InputFiles = @(),
    [long[]] $OutputBytes = @(),
    [string] $OutputDirectory,
    # FastRPC method number; every emitted job uses 2.
    [ValidateRange(0, 31)][int] $Method = 2,
    [ValidateRange(1, 86400)][int] $TimeoutSeconds = 600
)
$ErrorActionPreference = 'Stop'
if (-not $IsLinux) { throw 'This tool drives the Linux Hexagon SDK. Run it on x64 Linux.' }

$sdk = Join-Path $Root 'Hexagon_SDK/6.4.0.2'
$tools = Join-Path $sdk 'tools/HEXAGON_Tools/19.0.04/Tools'
$compat = Join-Path $Root 'ncurses5'
$qurt = Join-Path $sdk 'rtos/qurt/computev73'
# The assembler inside hexagon-clang; the SDK's own hexagon-llvm-mc is a link to a missing file. No duplexes: we emit none.
$assemble = '-c', '-mv73', '-mhvx', '-mhmx', '-mllvm', '-mno-pairing'

function Invoke-SdkTool([string] $Name, [string[]] $Arguments) {
    $saved = $env:LD_LIBRARY_PATH
    try {
        $env:LD_LIBRARY_PATH = Join-Path $compat 'lib/x86_64-linux-gnu'
        $text = & (Join-Path $tools "bin/$Name") @Arguments 2>&1
        if ($LASTEXITCODE) { throw "$Name failed ($LASTEXITCODE):`n$(($text | Select-Object -First 20) -join "`n")" }
        $text
    } finally { $env:LD_LIBRARY_PATH = $saved }
}

function Install-HexagonSdk {
    if (-not $AcceptLicense) {
        throw 'The Hexagon SDK has its own license from Qualcomm (testing and development for Qualcomm chips, no redistribution). Read it at https://softwarecenter.qualcomm.com, then pass -AcceptLicense.'
    }
    [void][IO.Directory]::CreateDirectory($Root)
    if (-not (Test-Path (Join-Path $tools 'bin/hexagon-sim'))) {
        $zip = Join-Path $Root 'sdk.zip'
        & curl -fsSL --retry 3 -o $zip 'https://softwarecenter.qualcomm.com/api/download/software/sdks/Hexagon_SDK/Linux/Debian/6.4.0.2/Hexagon_SDK_lnx.zip'
        if ($LASTEXITCODE) { throw 'The SDK did not download. The network must allow softwarecenter.qualcomm.com and apigwx-aws.qualcomm.com.' }
        if ((Get-FileHash $zip).Hash -cne 'DA8B90A4F51402128380BE136DAD07669A9829A870BA21FD90FEC2C3ACE70F13') { throw "Unexpected SDK download: $zip" }
        & unzip -q -o $zip 'Hexagon_SDK/6.4.0.2/incs/*' 'Hexagon_SDK/6.4.0.2/rtos/qurt/computev73/*' `
            'Hexagon_SDK/6.4.0.2/libs/run_main_on_hexagon/*' 'Hexagon_SDK/6.4.0.2/tools/HEXAGON_Tools/19.0.04/Tools/*' -d $Root
        if ($LASTEXITCODE) { throw 'The SDK did not unpack.' }
        Remove-Item $zip
    }
    # The simulator links ncurses 5, which current Ubuntu releases no longer carry.
    if (-not (Test-Path (Join-Path $compat 'lib/x86_64-linux-gnu/libncurses.so.5'))) {
        foreach ($package in 'libtinfo5', 'libncurses5') {
            $deb = Join-Path $Root "$package.deb"
            & curl -fsSL --retry 3 -o $deb "http://archive.ubuntu.com/ubuntu/pool/universe/n/ncurses/${package}_6.3-2ubuntu0.4_amd64.deb"
            if ($LASTEXITCODE) { throw "$package did not download." }
            & dpkg-deb -x $deb $compat
            if ($LASTEXITCODE) { throw "$package did not unpack." }
            Remove-Item $deb
        }
    }
    (Invoke-SdkTool 'hexagon-sim' '--version') -match 'Simulator|Version' | Select-Object -First 1
}

function Get-ExecutableSegment([byte[]] $Bytes) {
    if ([BitConverter]::ToUInt32($Bytes, 0) -ne 0x464C457F -or [BitConverter]::ToUInt16($Bytes, 18) -ne 164) { throw 'Not a Hexagon ELF library.' }
    $header = [BitConverter]::ToInt32($Bytes, 28)
    foreach ($index in 0..([BitConverter]::ToUInt16($Bytes, 44) - 1)) {
        $at = $header + 32 * $index
        if ([BitConverter]::ToInt32($Bytes, $at) -eq 1 -and ([BitConverter]::ToInt32($Bytes, $at + 24) -band 1)) {
            $start = [BitConverter]::ToInt32($Bytes, $at + 4)
            return , $Bytes[$start..($start + [BitConverter]::ToInt32($Bytes, $at + 16) - 1)]
        }
    }
    throw 'The library has no executable segment.'
}

function Test-HexagonPackets([byte[]] $Code) {
    $work = [IO.Directory]::CreateTempSubdirectory('hexagon-check-').FullName
    try {
        [IO.File]::WriteAllBytes("$work/code.bin", $Code)
        [IO.File]::WriteAllText("$work/wrap.s", ".text`n.p2align 5`n.incbin `"$work/code.bin`"`n")
        [void](Invoke-SdkTool 'hexagon-clang' ($assemble + "$work/wrap.s", '-o', "$work/wrap.o"))
        # The shell writes the listing: PowerShell would build an object for each of several hundred thousand lines.
        & /bin/sh -c '"$1" -d --mcpu=hexagonv73 --mattr=+hvxv73,+hvx-length128b,+hmxv73 "$2" > "$3"' sh "$tools/bin/hexagon-llvm-objdump" "$work/wrap.o" "$work/code.dis"
        if ($LASTEXITCODE) { throw 'The disassembler failed.' }
        $text = [IO.File]::ReadAllText("$work/code.dis")
        $text = $text.Substring($text.IndexOf(">:`n") + 3)
        # One label on every packet, so that each branch and loop target exists.
        $text = [regex]::Replace($text, '(?m)^ *([0-9a-f]+):\t(?:[0-9a-f]{2} ?){4}\t[0-9a-f]{8} \{', ".L`$1:`n{")
        $text = [regex]::Replace($text, '(?m)^ *[0-9a-f]+:\t(?:[0-9a-f]{2} ?){4}\t[0-9a-f]{8} ', '')
        $text = [regex]::Replace($text, '0x([0-9a-f]+) <[^>\n]*>', '.L$1')
        $text = [regex]::Replace($text, '(loop[01]\()0x([0-9a-f]+)', '$1.L$2')
        if ($text.Contains('<unknown>')) { throw 'The library holds a word that is not a V73 instruction.' }
        [IO.File]::WriteAllText("$work/again.s", ".text`n.p2align 5`n$text")
        [void](Invoke-SdkTool 'hexagon-clang' ($assemble + "$work/again.s", '-o', "$work/again.o"))
        [void](Invoke-SdkTool 'hexagon-llvm-objcopy' ('-O', 'binary', '--only-section=.text', "$work/again.o", "$work/again.bin"))
        $again = [IO.File]::ReadAllBytes("$work/again.bin")
        if ($again.Length -ne $Code.Length) { throw "Qualcomm's assembler produced $($again.Length) bytes from $($Code.Length)." }

        $words = [uint[]]::new($Code.Length / 4); [Buffer]::BlockCopy($Code, 0, $words, 0, $Code.Length)
        $theirs = [uint[]]::new($words.Length); [Buffer]::BlockCopy($again, 0, $theirs, 0, $again.Length)
        # The instructions in code order, to name the memory operations.
        $lines = [regex]::Replace($text, '(?m)^\.L.*\n', '').Split("`n")
        [int] $packets = 0; [int] $reordered = 0; [int] $first = 0; [bool] $differs = $false
        $wrong = [Collections.Generic.List[string]]::new()
        for ([int] $i = 0; $i -lt $words.Length; $i++) {
            if ($words[$i] -ne $theirs[$i]) { $differs = $true }
            $parse = $words[$i] -band 0xC000
            if ($parse -ne 0xC000 -and $parse -ne 0) { continue }                 # the packet goes on
            $packets++
            if ($differs) {
                $reordered++
                $mine = $words[$first..$i].ForEach({ $_ -band 0xFFFF3FFF }) | Sort-Object
                $other = $theirs[$first..$i].ForEach({ $_ -band 0xFFFF3FFF }) | Sort-Object
                $memory = @($first..$i | Where-Object { $lines[$_] -match '\b(?:v|mx)?mem\w*\(' })
                if (Compare-Object $mine $other) { $wrong.Add(('0x{0:x}: different words: {1}' -f (4 * $first), ($lines[$first..$i] -join ' '))) }
                elseif ($memory.Count -eq 1 -and $memory[0] -ne $i) { $wrong.Add(('0x{0:x}: memory operation outside slot 0: {1}' -f (4 * $first), ($lines[$first..$i] -join ' '))) }
                $differs = $false
            }
            $first = $i + 1
        }
        if ($wrong.Count) { throw "$($wrong.Count) of $packets packets are wrong:`n$(($wrong | Select-Object -First 10) -join "`n")" }
        [pscustomobject]@{ Packets = $packets; Instructions = $words.Length; OtherOrder = $reordered; Wrong = 0 }
    } finally { Remove-Item $work -Recurse -Force }
}

$runnerSource = @'
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
#include "remote.h"
void *memalign(size_t, size_t);
/* library symbol scalars input... size:output... */
int main(int count, char **value) {
    remote_arg argument[64]; char *name[64]; int n = 0, inputs = 0;
    void *library = dlopen(value[1], RTLD_NOW);
    if (!library) { printf("RUNNER cannot load: %s\n", dlerror()); return 1; }
    int (*invoke)(remote_handle64, uint32_t, remote_arg *) = dlsym(library, value[2]);
    if (!invoke) { printf("RUNNER no entry %s\n", value[2]); return 1; }
    for (int i = 4; i < count; i++, n++) {
        char *output = strchr(value[i], ':'); long size;
        if (output) { size = strtol(value[i], 0, 0); name[n] = output + 1; }
        else { int file = open(value[i], O_RDONLY); size = lseek(file, 0, SEEK_END); close(file); inputs++; }
        char *data = memalign(128, size + 128);
        if (!data) { printf("RUNNER no memory for %ld bytes\n", size); return 1; }
        argument[n].buf.pv = data; argument[n].buf.nLen = size;
        if (output) { memset(data, 0, size); continue; }
        int file = open(value[i], O_RDONLY);
        for (long done = 0; done < size;) {
            long got = read(file, data + done, size - done > 1048576 ? 1048576 : size - done);
            if (got <= 0) { printf("RUNNER cannot read %s\n", value[i]); return 1; }
            done += got;
        }
        close(file);
    }
    int result = invoke(0, strtoul(value[3], 0, 16), argument);
    for (int i = inputs; i < n; i++) {
        FILE *file = fopen(name[i], "wb"); fwrite(argument[i].buf.pv, 1, argument[i].buf.nLen, file); fclose(file);
    }
    printf("RUNNER returned %d\n", result);
    return 0;
}
'@

function Invoke-HexagonLibrary([string] $Path, [string[]] $Files, [long[]] $Sizes, [string] $Destination) {
    $work = [IO.Directory]::CreateTempSubdirectory('hexagon-run-').FullName
    $saved = $env:LD_LIBRARY_PATH
    try {
        Copy-Item $Path "$work/library.so"
        # Our libraries carry no section headers, so the entry's name is read from the bytes.
        $entry = @([regex]::Matches([Text.Encoding]::Latin1.GetString([IO.File]::ReadAllBytes($Path)), '\w+_handle_invoke(?=\0)').Value | Sort-Object -Unique)
        if ($entry.Count -ne 1) { throw "Expected one *_handle_invoke entry, found $($entry.Count)." }
        [IO.File]::WriteAllText("$work/runner.c", $runnerSource)
        [void](Invoke-SdkTool 'hexagon-clang' ('-mv73', '-O2', '-G0', '-fPIC', '-shared', "-I$sdk/incs", "-I$sdk/incs/stddef",
            "-I$qurt/include/qurt", "-I$qurt/include/posix", "$work/runner.c", '-o', "$work/runner.so"))
        [IO.File]::WriteAllText("$work/devices.cfg", "$tools/lib/iss/qtimer.so --csr_base=0xFC900000 --irq_p=3 --freq=19200000 --cnttid=1`n$tools/lib/iss/l2vic.so 32 0xFC910000`n")
        [IO.File]::WriteAllText("$work/rtos.cfg", "$qurt/debugger/lnx64/qurt_model.so`n")
        $arguments = [Collections.Generic.List[string]]::new()
        foreach ($file in $Files) { $name = "input$($arguments.Count).bin"; Copy-Item $file "$work/$name"; $arguments.Add($name) }
        for ($i = 0; $i -lt $Sizes.Count; $i++) { $arguments.Add("$($Sizes[$i]):output$i.bin") }
        $scalars = '{0:x8}' -f ($Method -shl 24 -bor $Files.Count -shl 16 -bor $Sizes.Count -shl 8)
        $env:LD_LIBRARY_PATH = Join-Path $compat 'lib/x86_64-linux-gnu'
        Push-Location $work
        try {
            $log = & timeout $TimeoutSeconds "$tools/bin/hexagon-sim" -mv73 --simulated_returnval --usefs . --pmu_statsfile pmu.txt `
                --cosim_file devices.cfg --l2tcm_base 0xd800 --rtos rtos.cfg "$qurt/sdksim_bin/runelf.pbn" -- `
                "$sdk/libs/run_main_on_hexagon/ship/hexagon_toolv19_v73/run_main_on_hexagon_sim" -- `
                ./runner.so ./library.so $entry[0] $scalars @arguments 2>&1 | ForEach-Object ToString
        } finally { Pop-Location }
        if ($LASTEXITCODE -eq 124) { throw "The library did not finish in $TimeoutSeconds seconds." }
        [string] $line = @($log) -match 'RUNNER ' | Select-Object -Last 1
        if ($line -notmatch 'RUNNER returned (-?\d+)') { throw "The library did not return:`n$((@($log) | Select-Object -Last 25) -join "`n")" }
        $result = [int] $Matches[1]
        [void][IO.Directory]::CreateDirectory($Destination)
        for ($i = 0; $i -lt $Sizes.Count; $i++) { Move-Item "$work/output$i.bin" $Destination -Force }
        [pscustomobject]@{ Result = $result; OutputDirectory = $Destination }
    } finally { $env:LD_LIBRARY_PATH = $saved; Remove-Item $work -Recurse -Force }
}

function Test-HexagonSimulator {
    $work = [IO.Directory]::CreateTempSubdirectory('hexagon-selftest-').FullName
    try {
        # A legal packet { r1 = add(r0,#1); memw(r0+#0) = r2 } passes; the same words with the store first must not.
        [IO.File]::WriteAllText("$work/order.s", ".text`n{ r1 = add(r0,#1)`n memw(r0+#0) = r2 }`n")
        [void](Invoke-SdkTool 'hexagon-clang' ($assemble + "$work/order.s", '-o', "$work/order.o"))
        [void](Invoke-SdkTool 'hexagon-llvm-objcopy' ('-O', 'binary', '--only-section=.text', "$work/order.o", "$work/order.bin"))
        $legal = [IO.File]::ReadAllBytes("$work/order.bin")
        [void](Test-HexagonPackets $legal)
        $add = [BitConverter]::ToUInt32($legal, 0); $store = [BitConverter]::ToUInt32($legal, 4)
        $illegal = [byte[]]([BitConverter]::GetBytes([uint](($store -band 0xFFFF3FFF) -bor ($add -band 0xC000))) +
            [BitConverter]::GetBytes([uint](($add -band 0xFFFF3FFF) -bor ($store -band 0xC000))))
        $refused = $false
        try { [void](Test-HexagonPackets $illegal) } catch { $refused = "$_" -match 'outside slot 0'; if (-not $refused) { throw } }
        if (-not $refused) { throw 'Check accepted a store outside slot 0.' }

        # One tile of a 128-channel, kernel-3 HMX convolution between two halo tiles.
        [int] $channels = 128; [int] $kernel = 3; [int] $blocks = 4; [int] $shift = 13
        $emission = & (Join-Path $PSScriptRoot '../Invoke-HexagonDevelopment.ps1') Emit -Parameters @{
            Kernel = 'KokoroHmxConvRun'; ConvChannels = $channels; ConvKernel = $kernel; ConvDilation = 1; ConvTiles = 1; OutputDirectory = "$work/emit"
        }
        $check = Test-HexagonPackets (Get-ExecutableSegment ([IO.File]::ReadAllBytes($emission.Path)))
        $random = [Random]::new(7)
        # Activations: one byte in the high half of each halfword, rows in pairs. The low half is noise that must not matter.
        [int[]] $x = [int[]]::new(96 * $channels); $activations = [byte[]]::new(3 * $blocks * 2048); $random.NextBytes($activations)
        for ([int] $row = 0; $row -lt 96; $row++) {
            for ([int] $c = 0; $c -lt $channels; $c++) {
                [int] $at = ((($row -shr 5) * $blocks + ($c -shr 5)) * 2048) + ((($row -band 31) -shr 1) * 128) + (($c -band 31) * 4) + (($row -band 1) * 2) + 1
                $x[$row * $channels + $c] = $activations[$at]
            }
        }
        $raw = [byte[]]::new($kernel * $channels * $channels); $random.NextBytes($raw)
        [int[]] $w = [int[]]::new($raw.Length); $weights = [byte[]]::new($raw.Length)
        for ([int] $k = 0; $k -lt $kernel; $k++) {
            for ([int] $o = 0; $o -lt $channels; $o++) {
                for ([int] $c = 0; $c -lt $channels; $c++) {
                    [int] $from = ($k * $channels + $o) * $channels + $c; [int] $byte = $raw[$from]
                    $w[$from] = if ($byte -gt 127) { $byte - 256 } else { $byte }
                    [int] $at = ((((($o -shr 6) * $kernel + $k) * $blocks + ($c -shr 5)) * 2 + (($o -shr 5) -band 1)) * 8 + (($c -band 31) -shr 2)) * 128 + ($o -band 31) * 4 + ($c -band 3)
                    $weights[$at] = $byte
                }
            }
        }
        [int[]] $bias = [int[]]::new($channels); $tables = [byte[]]::new($blocks * 256)
        for ([int] $o = 0; $o -lt $channels; $o++) {
            [int] $sum = 0
            for ([int] $k = 0; $k -lt $kernel; $k++) { for ([int] $c = 0; $c -lt $channels; $c++) { $sum += $w[($k * $channels + $o) * $channels + $c] } }
            $bias[$o] = (1 -shl 20) - 128 * $sum + $random.Next(65536)
            [int] $at = ($o -shr 5) * 256 + ($o -band 31) * 4
            [BitConverter]::GetBytes((16 - ($shift - 8)) -shl 10).CopyTo($tables, $at)         # scale, FP16 exponent
            [BitConverter]::GetBytes($bias[$o]).CopyTo($tables, $at + 128)
        }
        [IO.File]::WriteAllBytes("$work/config", [BitConverter]::GetBytes(1)); [IO.File]::WriteAllBytes("$work/activations", $activations)
        [IO.File]::WriteAllBytes("$work/weights", $weights); [IO.File]::WriteAllBytes("$work/tables", $tables)
        $run = Invoke-HexagonLibrary $emission.Path ("$work/config", "$work/activations", "$work/weights", "$work/tables") (64 + $blocks * 2048) "$work/out"
        $output = [IO.File]::ReadAllBytes("$work/out/output0.bin")
        if ($run.Result -or [BitConverter]::ToInt32($output, 36) -ne 7) { throw "The convolution returned $($run.Result) at stage $([BitConverter]::ToInt32($output, 36))." }
        [int] $wrong = 0; [int] $saturated = 0
        for ([int] $row = 0; $row -lt 32; $row++) {
            for ([int] $o = 0; $o -lt $channels; $o++) {
                [int] $sum = $bias[$o]
                for ([int] $k = 0; $k -lt $kernel; $k++) {
                    [int] $xAt = ($row + 31 + $k) * $channels; [int] $wAt = ($k * $channels + $o) * $channels
                    for ([int] $c = 0; $c -lt $channels; $c++) { $sum += $x[$xAt + $c] * $w[$wAt + $c] }
                }
                [int] $expected = [Math]::Clamp($sum -shr $shift, 0, 255)
                if ($expected -eq 0 -or $expected -eq 255) { $saturated++ }
                if ($output[64 + ($o -shr 5) * 2048 + ($row -shr 1) * 128 + ($o -band 31) * 4 + ($row -band 1) * 2 + 1] -ne $expected) { $wrong++ }
            }
        }
        if ($wrong) { throw "$wrong of $(32 * $channels) convolution outputs are wrong." }
        [pscustomobject]@{ Packets = $check.Packets; Outputs = 32 * $channels; Wrong = 0; Saturated = $saturated; IllegalOrderRefused = $refused }
    } finally { Remove-Item $work -Recurse -Force }
}

if ($Mode -ceq 'Setup') { return Install-HexagonSdk }
if (-not (Test-Path "$tools/bin/hexagon-sim")) { throw "No Hexagon SDK in $Root. Run -Mode Setup -AcceptLicense first." }
if ($Mode -ceq 'SelfTest') { return Test-HexagonSimulator }
if (-not $Library) { throw "-Mode $Mode needs -Library." }
$Library = (Resolve-Path $Library).Path
if ($Mode -ceq 'Check') { return Test-HexagonPackets (Get-ExecutableSegment ([IO.File]::ReadAllBytes($Library))) }
if (-not $OutputDirectory) { throw '-Mode Run needs -OutputDirectory.' }
Invoke-HexagonLibrary $Library @($InputFiles | ForEach-Object { (Resolve-Path $_).Path }) $OutputBytes ([IO.Path]::GetFullPath($OutputDirectory, $PWD.Path))
