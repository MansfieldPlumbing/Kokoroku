#requires -Version 7.4
<#
.SYNOPSIS
Kokoro evaluator: runs a DSP job candidate on a phone, scores it against stock, logs it, and checks the ratchet.

.DESCRIPTION
One candidate = an emitter kernel with its parameters, run on an input (a capture-derived fixture directory). The
evaluator emits it (cached by a hash of the parameters and every file in src/hexagon, src/kernels and src/jobs), runs it on the attached phone of
the SoC (tools/Invoke-GeneratorTailProbe.ps1; unchanged staged files are not pushed again), scores PCM against the stock
PCM in the input (tools/Measure-KokoroPcmSnr.ps1), writes the WAV, and appends one row to the experiment log (experiments.tsv beside the shared agent rules).
Correctness gates timing: a candidate below its PCM floor is 'discard' whatever its speed.

The ratchet (tools/Kokoro.Ratchet.psd1, committed) lists cases with accepted values: PCM SNR floor, median DSP ms
ceiling, and the exact PCM hash where the path is bit-exact. Test-KokoroRatchet runs every case and prints one line for
the commit message. Only a measured improvement moves an accepted value (Update-KokoroRatchet), never a hand edit.

  Import-Module ./tools/Kokoro.Evaluator.psm1
  Test-KokoroRatchet                                   # every case; one line
  Invoke-KokoroExperiment -Case decoder-generator-stock-input-sm8550 -Parameters @{ ResidentBatchTiles = 16 }
  Invoke-KokoroSweep -Case decoder-generator-stock-input-sm8550 -Grid @{ ResidentHvxThreads = 2, 3, 4 }
#>

$script:Root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$script:Pwsh = (Get-Process -Id $PID).Path
$script:RatchetPath = Join-Path $PSScriptRoot 'Kokoro.Ratchet.psd1'
$script:TypedEmissions = [Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
# The experiment log is kept with the shared project notes, outside this repository.
$script:LogPath = [IO.Path]::GetFullPath((Join-Path $script:Root '../Pwsh-Development/kokoro-hexagon/experiments.tsv'))
$script:Standards = @{
    Pass = 'Ratchet: put the score line in the commit message; Update-KokoroRatchet moves an accepted value only after a measured gain.'
    Fail = 'Make this failure impossible to repeat: a check, a clearer error or a tool fix, not a handoff note.'
}

# A pinned Pwsh source (lib/manifest.json pwshUpstream or pwshAdb): the repository archive at the pinned commit, extracted
# once under build/upstream, every pinned file checked by length and SHA-256 before use.
function Get-KokoroPwshSource {
    param([Parameter(Mandatory)][ValidateSet('pwshUpstream', 'pwshAdb')][string]$Pin)
    $source = (Get-Content -LiteralPath (Join-Path $script:Root 'lib/manifest.json') -Raw | ConvertFrom-Json).$Pin
    if ([string]$source.commit -cnotmatch '^[0-9a-f]{40}$' -or [string]$source.repo -cne 'https://github.com/MansfieldPlumbing/Pwsh') { throw "The $Pin source identity is not admitted." }
    $sourceRoot = Join-Path $script:Root "build/upstream/Pwsh-$($source.commit)"
    if (-not (Test-Path -LiteralPath $sourceRoot)) {
        $archivePath = Join-Path $script:Root "build/upstream/$($source.commit).zip"
        [void][IO.Directory]::CreateDirectory((Split-Path $archivePath))
        $client = [Net.Http.HttpClient]::new()
        try {
            $archiveBytes = $client.GetByteArrayAsync("https://codeload.github.com/MansfieldPlumbing/Pwsh/zip/$($source.commit)").GetAwaiter().GetResult()
            [IO.File]::WriteAllBytes($archivePath, $archiveBytes)
        } finally { $client.Dispose() }
        # GitHub names the folder in the archive after the repository's present name, which changes when it is renamed.
        $unpacked = "$sourceRoot.new"; if (Test-Path -LiteralPath $unpacked) { Remove-Item -LiteralPath $unpacked -Recurse -Force }
        Expand-Archive -LiteralPath $archivePath -DestinationPath $unpacked
        $folder = @(Get-ChildItem -LiteralPath $unpacked -Directory)
        if ($folder.Count -ne 1) { throw "The $Pin archive should hold one folder and holds $($folder.Count)." }
        [IO.Directory]::Move($folder[0].FullName, $sourceRoot); Remove-Item -LiteralPath $unpacked
    }
    foreach ($sourcePin in $source.files) {
        $sourcePath = Join-Path $sourceRoot $sourcePin.path
        if (-not (Test-Path -LiteralPath $sourcePath) -or (Get-Item -LiteralPath $sourcePath).Length -ne [long]$sourcePin.bytes -or
            (Get-FileHash -LiteralPath $sourcePath).Hash -cne $sourcePin.sha256) { throw "Pinned $Pin source integrity failed: $($sourcePin.path)." }
    }
    $sourceRoot
}

# The pinned PowerShell ADB client (Pwsh scripts/adb.ps1). Called with -Api it returns objects (shell: Stdout, Stderr,
# ExitCode; exec-out: bytes); devices are selected by index and their identifiers never leave it.
function Get-KokoroAdbClient { Join-Path (Get-KokoroPwshSource -Pin pwshAdb) 'scripts/adb.ps1' }

# Resident job session: the phone's job listener (src/runspace/KokoroGeneratorTailProbe.ps1 Serve mode), reached through
# the pinned ADB client's stream to localabstract:kokoro-jobs. One session per process; inputs the phone already holds
# (by SHA-256) are not sent again.
$script:DeviceSession = $null
# Close the session's stream when the module is removed or the process exits, so the listener sees the client leave.
$ExecutionContext.SessionState.Module.OnRemove = { if ($null -ne $script:DeviceSession) { try { $script:DeviceSession.Stream.Dispose() } catch { } } }
$null = Register-EngineEvent -SourceIdentifier PowerShell.Exiting -Action { $module = Get-Module Kokoro.Evaluator; if ($module) { & $module { if ($null -ne $script:DeviceSession) { try { $script:DeviceSession.Stream.Dispose() } catch { } } } } }

function Send-KokoroSessionFrame {
    param([Parameter(Mandatory)] $Session, [Parameter(Mandatory)] [hashtable] $Header, [object[]] $Blobs = @())
    $Header.Token = $Session.Token
    $Header.Blobs = @(foreach ($blob in $Blobs) { @{ Sha256 = $blob.Sha256; Bytes = $blob.Bytes.Length } })
    $headerBytes = [Text.Encoding]::UTF8.GetBytes(($Header | ConvertTo-Json -Compress -Depth 4))
    $Session.Writer.Write([int]$headerBytes.Length); $Session.Writer.Write($headerBytes)
    foreach ($blob in $Blobs) { $Session.Writer.Write($blob.Bytes) }
    $Session.Writer.Flush()
    $length = $Session.Reader.ReadInt32()
    if ($length -lt 2 -or $length -gt 1048576) { throw 'Listener response header length out of range.' }
    $response = [Text.Encoding]::UTF8.GetString($Session.Reader.ReadBytes($length)) | ConvertFrom-Json -AsHashtable
    if ($response.Ok -and $response.ContainsKey('OutputBytes')) { $response.Output = $Session.Reader.ReadBytes([int]$response.OutputBytes) }
    $response
}

function Connect-KokoroDeviceSession {
    # Connects to a running listener, or returns $null when none answers with this phone's token.
    param([Parameter(Mandatory)][string]$Adb, [Parameter(Mandatory)][string]$Device, [Parameter(Mandatory)][string]$Package)
    $tokenText = ([string](& $Adb shell -Api -Device $Device "run-as $Package cat files/kokoro/generator-tail/listener-token.txt 2>/dev/null").Stdout).Trim()
    if ($tokenText -cnotmatch '^[0-9A-F]{64}$') { return $null }
    try { $stream = & $Adb stream -Device $Device 'localabstract:kokoro-jobs' } catch { return $null }
    $session = [pscustomobject]@{ Device = $Device; Package = $Package; Token = $tokenText; Stream = $stream
        Reader = [IO.BinaryReader]::new($stream); Writer = [IO.BinaryWriter]::new($stream); Held = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal) }
    try { $ping = Send-KokoroSessionFrame -Session $session -Header @{ Op = 'ping' } } catch { $stream.Dispose(); return $null }
    if (-not $ping.Ok) { $stream.Dispose(); return $null }
    [void]$session.Held.Add([string]$ping.Skel)
    foreach ($held in @($ping.Held)) { [void]$session.Held.Add([string]$held) }
    $session
}

function Invoke-KokoroResidentJob {
    <#
    .SYNOPSIS
    Runs an emitted job on the phone's resident listener (starting it when none answers) and returns the same shape as
    Invoke-KokoroDeviceJob: Output (run 0's whole buffer), OutputPath (beside the emission), MedianMs and Lines.
    #>
    param([Parameter(Mandatory)] $EmissionArtifact, [Parameter(Mandatory)][string]$InputDirectory, [ValidateSet('SM8550', 'SM8635')][string]$Soc = 'SM8550',
        [ValidateRange(1, 121)][int]$Runs = 3, [ValidateSet('dev.mansfieldplumbing.androidsma.preview', 'dev.mansfieldplumbing.kokoro')][string]$Package = 'dev.mansfieldplumbing.kokoro')
    $layout = $EmissionArtifact.Layout
    $files = [ordered]@{ Skel = $EmissionArtifact.Path; Activations = (Join-Path $InputDirectory 'activations.bin'); Weights = (Join-Path $InputDirectory 'weights.bin'); Tables = (Join-Path $InputDirectory 'tables.bin') }
    if ((Get-FileHash -LiteralPath $files.Skel).Hash -cne $EmissionArtifact.LibrarySHA256) { throw 'Typed emission library integrity mismatch.' }
    $session = $script:DeviceSession
    if ($null -eq $session -or $session.Package -cne $Package) {
        $adb = Get-KokoroAdbClient
        $device = @(& $adb devices -Api | Where-Object { $_.IsAccessible -or $_.Connected } | ForEach-Object { [string]$_.Index } |
            Where-Object { ([string](& $adb shell -Api -Device $_ 'getprop ro.soc.model').Stdout).Trim() -ceq $Soc })
        if ($device.Count -ne 1) { throw "Expected exactly one attached $Soc device, found $($device.Count)." }
        $session = Connect-KokoroDeviceSession -Adb $adb -Device $device[0] -Package $Package
        if ($null -eq $session) {
            $start = & (Join-Path $script:Root 'tools/Invoke-GeneratorTailProbe.ps1') -EmissionDirectory $EmissionArtifact.Directory -EmissionArtifact $EmissionArtifact -FixtureDirectory $InputDirectory -Soc $Soc -Runs 1 -Package $Package -TimeoutSeconds 120 -Adb $adb -Serve 2>&1
            $startText = ($start | ForEach-Object { "$_" }) -join "`n"
            if ($startText -notmatch '(?m)^Listening=kokoro-jobs' -or $startText -notmatch '(?m)^StartupRestored=True\s*$') { throw "Resident listener did not start: $(($start | Select-Object -Last 3) -join ' | ')" }
            $session = Connect-KokoroDeviceSession -Adb $adb -Device $device[0] -Package $Package
            if ($null -eq $session) { throw 'Resident listener started but did not answer.' }
        }
        $script:DeviceSession = $session
    }
    $blobs = [ordered]@{}
    foreach ($name in $files.Keys) { $bytes = [IO.File]::ReadAllBytes($files[$name]); $blobs[$name] = [pscustomobject]@{ Sha256 = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)); Bytes = $bytes } }
    # Callers read the 256-byte header and everything from the PCM to the end (the PCM, then any exported statistics);
    # only those ranges cross back, into an otherwise zero buffer of the job's full size.
    $pcmTail = [long]$layout.OutputBytes - [long]$layout.PcmOffset
    $ranges = @(,([long[]]@(0, 256))) + @(,([long[]]@([long]$layout.PcmOffset, $pcmTail)))
    $header = @{ Op = 'job'; Skel = $blobs.Skel.Sha256; Activations = $blobs.Activations.Sha256; Weights = $blobs.Weights.Sha256; Tables = $blobs.Tables.Sha256
        Tiles = [int]$layout.Tiles; Runs = $Runs; OutputBytes = [int]$layout.OutputBytes; PcmOffset = [int]$layout.PcmOffset; Samples = [int]$layout.Samples; InputBytes = [long]$layout.InputBytes
        Ranges = $ranges }
    $send = @($blobs.Values | Where-Object { -not $session.Held.Contains($_.Sha256) })
    try { $response = Send-KokoroSessionFrame -Session $session -Header $header -Blobs $send }
    catch { $script:DeviceSession = $null; $session.Stream.Dispose(); throw }
    if (-not $response.Ok -and $response.ContainsKey('Missing')) {
        # The listener evicted or never held these: send exactly what it names.
        $resend = @($blobs.Values | Where-Object { $_.Sha256 -cin @($response.Missing) })
        $response = Send-KokoroSessionFrame -Session $session -Header $header -Blobs $resend
    }
    if (-not $response.Ok) { throw "Resident job failed: $(if ($response.Error) { $response.Error } else { ($response.Lines | Select-Object -Last 2) -join ' | ' })" }
    $session.Held.Clear(); foreach ($name in 'Skel', 'Weights', 'Tables') { [void]$session.Held.Add($blobs[$name].Sha256) }
    if ([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([byte[]]$response.Output)) -cne $response.OutputSha256) { throw 'Resident job output integrity mismatch.' }
    if ([long]$response.BufferBytes -ne [long]$layout.OutputBytes) { throw 'Resident job buffer size differs from the layout.' }
    $output = [byte[]]::new([long]$layout.OutputBytes); $at = 0
    foreach ($range in $ranges) { [Array]::Copy([byte[]]$response.Output, $at, $output, $range[0], $range[1]); $at += $range[1] }
    $outputPath = Join-Path $EmissionArtifact.Directory "device-output-$Soc-$([Guid]::NewGuid().ToString('N')).bin"
    [IO.File]::WriteAllBytes($outputPath, $output)
    [pscustomobject]@{ Output = $output; OutputPath = $outputPath; MedianMs = [double]$response.MedianRegionMs; Lines = @($response.Lines) }
}

function Stop-KokoroDeviceSession {
    # Ends the phone's resident listener; the app's startup files were restored when it started.
    if ($null -eq $script:DeviceSession) { return }
    try { $null = Send-KokoroSessionFrame -Session $script:DeviceSession -Header @{ Op = 'stop' } } finally { $script:DeviceSession.Stream.Dispose(); $script:DeviceSession = $null }
}

function Get-KokoroSourceKey {
    $files = @(foreach ($d in 'hexagon', 'kernels', 'jobs') { Get-ChildItem (Join-Path $script:Root "src/$d") -Filter '*.ps1' -File }) + @(Get-Item (Join-Path $script:Root 'Invoke-HexagonDevelopment.ps1')) + @(Get-Item (Join-Path $script:Root 'tools/Emit-HexagonProbe.ps1'))
    $lines = foreach ($f in ($files | Sort-Object FullName)) { "$($f.Name)=$((Get-FileHash -LiteralPath $f.FullName).Hash)" }
    [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes(($lines -join "`n"))))
}

function Get-KokoroRatchetCase {
    <# .SYNOPSIS The ratchet's cases (all, or one by name). #>
    param([string]$Name)
    $cases = (Import-PowerShellDataFile $script:RatchetPath).Cases
    if ($Name) { $c = $cases | Where-Object Name -eq $Name; if (-not $c) { throw "No ratchet case '$Name' in $script:RatchetPath." }; if ($c.Blocked) { throw "Case '$Name' is blocked: $($c.Blocked)" }; return $c }
    $cases
}

function Test-KokoroBaselineManifest {
    param([Parameter(Mandatory)][string]$Path)
    # Path is relative to the reference folder in the project notes (KOKORO_NOTES).
    if (-not $env:KOKORO_NOTES) { throw 'Set KOKORO_NOTES to the project notes folder (Invoke-KokoroDevelopment.ps1 sets it).' }
    $manifest = Import-PowerShellDataFile -LiteralPath (Join-Path $env:KOKORO_NOTES "reference/$Path")
    if ($manifest.Schema -ne 1 -or -not $manifest.Files.Count) { throw 'Invalid baseline manifest.' }
    $bundle = [IO.Path]::GetFullPath((Join-Path $script:Root $manifest.Bundle))
    $prefix = $bundle + [IO.Path]::DirectorySeparatorChar
    foreach ($file in $manifest.Files) {
        $artifact = [IO.Path]::GetFullPath((Join-Path $bundle $file.Path))
        if (-not $artifact.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) { throw 'Baseline path leaves its bundle.' }
        if (-not (Test-Path -LiteralPath $artifact -PathType Leaf) -or (Get-Item -LiteralPath $artifact).Length -ne $file.Bytes -or
            (Get-FileHash -LiteralPath $artifact).Hash -cne $file.SHA256) { throw "Baseline artifact integrity mismatch: $($file.Path)" }
    }
}

function Invoke-KokoroEmission {
    <# .SYNOPSIS Emits one job (Emit-HexagonProbe.ps1 -Kernel with -Parameters) or returns the cached emission. #>
    param([Parameter(Mandatory)][string]$Kernel, [hashtable]$Parameters = @{}, [string]$SourceKey = (Get-KokoroSourceKey))
    $pairs = foreach ($k in ($Parameters.Keys | Sort-Object)) { "$k=$($Parameters[$k])" }
    $key = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes("$Kernel`n$($pairs -join "`n")`n$SourceKey"))).Substring(0, 16)
    $dir = Join-Path $script:Root "build/evaluator/emit/$Kernel-$key"
    # The residual stage under the phone harness (a schedule or AdaIN mode set) is typed as well.
    $phoneStage = $Kernel -ceq 'KokoroGenerator60x16Run' -and ($Parameters.ContainsKey('GeneratorSchedule') -or $Parameters.ContainsKey('GeneratorMoments'))
    if ($phoneStage -or $Kernel -cin 'KokoroGeneratorTemplate1Run','KokoroHarmonicSource16Run','KokoroDecoder16Run','KokoroGeneratorWholeSource16Run','KokoroDecoderGenerator16Run') {
        if (-not $script:TypedEmissions.ContainsKey($key)) {
            $artifactPath = Join-Path $dir 'emission-cache.clixml'
            if (Test-Path -LiteralPath $artifactPath -PathType Leaf) {
                $saved = Import-Clixml -LiteralPath $artifactPath
                if ($saved.Schema -ne 2 -or $saved.Kernel -cne $Kernel -or $saved.SourceKey -cne $SourceKey -or
                    $saved.Parameters -cne ($pairs -join "`n") -or $saved.StepsSHA256 -cnotmatch '^[0-9A-F]{64}$') {
                    throw "Cached $Kernel artifact identity mismatch."
                }
                $emission = $saved.Artifact
                # Binary buffers are already persisted by the emitter. Restore their original
                # byte[] types without serializing a second copy of the library into CLIXML.
                $libraryPath = Join-Path $dir ([IO.Path]::GetFileName([string]$emission.Path))
                if (-not (Test-Path -LiteralPath $libraryPath -PathType Leaf) -or
                    (Get-Item -LiteralPath $libraryPath).Length -ne $emission.Bytes -or
                    (Get-FileHash -LiteralPath $libraryPath).Hash -cne $emission.LibrarySHA256) {
                    throw "Cached $Kernel library integrity mismatch."
                }
                $libraryBytes = [IO.File]::ReadAllBytes($libraryPath)
                $codeBytes = [byte[]]::new([int]$emission.CodeBytes)
                [Array]::Copy($libraryBytes, [int]$emission.Link.Entry, $codeBytes, 0, $codeBytes.Length)
                $emission.Path = $libraryPath; $emission.Directory = $dir
                $emission | Add-Member -NotePropertyName Buffers -NotePropertyValue ([pscustomobject]@{Library=$libraryBytes;Code=$codeBytes}) -Force
                # Most consumers need only Layout and the library. Preserve the instruction
                # array on first access, rather than deserializing hundreds of thousands of
                # authoring records for every unchanged invocation.
                $stepsHash = [string]$saved.StepsSHA256
                $stepsPath = Join-Path $dir "emission-steps-$stepsHash.clixml"
                if (-not [IO.File]::Exists($stepsPath) -or (Get-FileHash -LiteralPath $stepsPath).Hash -cne $stepsHash) {
                    throw "Cached $Kernel steps integrity mismatch."
                }
                $getSteps = {
                    if (-not [IO.File]::Exists($stepsPath) -or (Get-FileHash -LiteralPath $stepsPath).Hash -cne $stepsHash) {
                        throw 'Cached emission steps integrity mismatch.'
                    }
                    $restoredSteps = Import-Clixml -LiteralPath $stepsPath
                    $this | Add-Member -NotePropertyName Steps -NotePropertyValue $restoredSteps -Force
                    , $restoredSteps
                }.GetNewClosure()
                $emission | Add-Member -MemberType ScriptProperty -Name Steps -Value $getSteps -Force
                $emission.PSObject.TypeNames.Insert(0, 'Kokoro.Hexagon.Emission')
            } else {
                $emission = & (Join-Path $script:Root 'tools/Emit-HexagonProbe.ps1') -Kernel $Kernel -OutputDirectory $dir -Force @Parameters
            }
            if ($emission -isnot [pscustomobject] -or $null -eq $emission.Layout -or
                $null -eq $emission.PSObject.Properties['Steps'] -or $null -eq $emission.Buffers -or $null -eq $emission.Link) {
                throw "$Kernel emitter did not return its typed artifact and layout."
            }
            $emission | Add-Member -NotePropertyName Key -NotePropertyValue $key -Force
            if (-not (Test-Path -LiteralPath $artifactPath -PathType Leaf)) {
                $properties = [ordered]@{}
                foreach ($property in $emission.PSObject.Properties) {
                    if ($property.Name -cnotin 'Buffers','Steps') { $properties[$property.Name] = $property.Value }
                }
                $temporary = $artifactPath + '.' + [Guid]::NewGuid().ToString('N') + '.tmp'
                $temporarySteps = $temporary + '.steps'
                try {
                    Export-Clixml -InputObject $emission.Steps -LiteralPath $temporarySteps -Depth 40
                    $stepsHash = (Get-FileHash -LiteralPath $temporarySteps).Hash
                    $stepsPath = Join-Path $dir "emission-steps-$stepsHash.clixml"
                    [pscustomobject]@{Schema=2;Kernel=$Kernel;SourceKey=$SourceKey;Parameters=($pairs -join "`n");StepsSHA256=$stepsHash;Artifact=[pscustomobject]$properties} |
                        Export-Clixml -LiteralPath $temporary -Depth 40
                    [IO.File]::Move($temporarySteps, $stepsPath, $true)
                    [IO.File]::Move($temporary, $artifactPath, $true)
                } finally {
                    if ([IO.File]::Exists($temporary)) { [IO.File]::Delete($temporary) }
                    if ([IO.File]::Exists($temporarySteps)) { [IO.File]::Delete($temporarySteps) }
                }
            }
            $script:TypedEmissions.Add($key, $emission)
        }
        $cachedEmission = $script:TypedEmissions[$key]
        if (-not (Test-Path -LiteralPath $cachedEmission.Path -PathType Leaf) -or
            (Get-Item -LiteralPath $cachedEmission.Path).Length -ne $cachedEmission.Bytes -or
            (Get-FileHash -LiteralPath $cachedEmission.Path).Hash -cne $cachedEmission.LibrarySHA256) {
            throw "Cached $Kernel library integrity mismatch."
        }
        return $cachedEmission
    }
    if (-not (Test-Path -LiteralPath (Join-Path $dir 'runner-layout.json'))) {
        $arguments = @('-NoProfile', '-File', (Join-Path $script:Root 'tools/Emit-HexagonProbe.ps1'), '-Kernel', $Kernel, '-OutputDirectory', $dir, '-Force')
        foreach ($k in ($Parameters.Keys | Sort-Object)) { $v = $Parameters[$k]; if ($v -is [bool]) { if ($v) { $arguments += "-$k" } } else { $arguments += "-$k", "$v" } }
        $out = & $script:Pwsh @arguments 2>&1
        if ($LASTEXITCODE -or -not (Test-Path -LiteralPath (Join-Path $dir 'runner-layout.json'))) {
            # The emitter's own message (a thrown layout or encoding error) is the cause; the rest is stack text.
            $cause = @($out | ForEach-Object { "$_" } | Where-Object { $_.Trim().StartsWith('|') -and -not $_.Trim().TrimStart('|').Trim().StartsWith('~') }) | Select-Object -Last 1; if ($cause) { $cause = $cause.Trim().TrimStart('|').Trim() }
            if (-not $cause) { $cause = ($out | Select-Object -Last 1) }
            throw "emission refused ($($pairs -join ' ')): $cause" }
    }
    [pscustomobject]@{ Kernel = $Kernel; Key = $key; Directory = $dir; LibrarySHA256 = (Get-FileHash -LiteralPath (Join-Path $dir 'libkokoro_generator_tail_skel.so')).Hash }
}

function New-KokoroJobInput {
    <#
    .SYNOPSIS Rebuilds a job input (a fixture tree) for other stock captures by replaying a reference tree's builders.
    .DESCRIPTION Reads the reference fixture.json recursively. Each node's builder comes from its Graph; its parameters
    from the recorded keys (captures, calibration captures, child fixtures, margins and settings), passing only the
    parameters the builder declares. -CaptureMap replaces capture folders (old full path -> new full path); calibration
    captures stay, so scales stay fixed across sentences. Children are built first, each once. With an empty map the
    replay must reproduce the reference byte for byte.
    #>
    param([Parameter(Mandatory)][string]$Reference, [hashtable]$CaptureMap = @{}, [Parameter(Mandatory)][string]$OutputDirectory)
    $builders = @{ Decoder16 = 'New-KokoroDecoderFixture.ps1'; Generator60x16 = 'New-KokoroGenerator60x16Fixture.ps1'; GeneratorFront10x16 = 'New-KokoroGeneratorFront10x16Fixture.ps1'
        GeneratorFront16 = 'New-KokoroGeneratorFront16Fixture.ps1'; Generator60x16Tail = 'New-KokoroGeneratorStageTailFixture.ps1'; GeneratorTail16 = 'New-KokoroGeneratorTail16Fixture.ps1'
        Generator16Whole = 'New-KokoroGeneratorWholeFixture.ps1'; HarmonicSource16 = 'New-KokoroHarmonicSource16Fixture.ps1'; HarmonicStft16 = 'New-KokoroHarmonicStft16Fixture.ps1' }
    $childKeys = 'TenFixture', 'SixtyFixture', 'FrontFixture', 'SourceFixture', 'DecoderFixture', 'StageFixture', 'TailFixture', 'NoiseResFixture', 'UpInputScaleFixture'
    $settingKeys = 'Margin', 'TurnsBits', 'Module', 'Blocks', 'MagnitudeRange', 'MergeUnit'
    $built = @{}; $out = [IO.Path]::GetFullPath($OutputDirectory); $null = New-Item -ItemType Directory -Force $out
    # Fixtures built before 2026-10-09 do not record a chained stage's -FrontFixture/-NoiseResFixture. A chained stage's
    # activations.bin is its front fixture's inputs.bin byte for byte, so the front is found by content in the tree.
    $fronts = @{}
    $walk = $null; $walk = { param([string]$d) $j = Get-Content -LiteralPath (Join-Path $d 'fixture.json') -Raw | ConvertFrom-Json
        $in = Join-Path $d 'inputs.bin'; if ($j.Graph -like 'GeneratorFront*' -and (Test-Path -LiteralPath $in)) { $fronts[(Get-FileHash -LiteralPath $in).Hash] = [IO.Path]::GetFullPath($d) }
        foreach ($k in $childKeys) { if ($j.PSObject.Properties[$k] -and $j.$k) { & $walk $j.$k } } }
    & $walk $Reference
    # With a capture map, every capture the tree records must be mapped: mixing two sentences' captures fails here,
    # not six builders later (2026-10-09: per-block resblock captures were missed).
    if ($CaptureMap.Count) {
        $recorded = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        $scan = $null; $scan = { param([string]$d) $j = Get-Content -LiteralPath (Join-Path $d 'fixture.json') -Raw | ConvertFrom-Json
            if ($j.PSObject.Properties['Captures']) { foreach ($c in $j.Captures) { [void]$recorded.Add([IO.Path]::GetFullPath($c.Directory)) } }
            if ($j.PSObject.Properties['Capture'] -and $j.Capture) { [void]$recorded.Add([IO.Path]::GetFullPath($j.Capture)) }
            foreach ($k in $childKeys) { if ($j.PSObject.Properties[$k] -and $j.$k) { & $scan $j.$k } } }
        & $scan $Reference
        $unmapped = @($recorded | Where-Object { -not $CaptureMap.ContainsKey($_) })
        if ($unmapped) { throw "Captures recorded in the reference tree but not in -CaptureMap: $($unmapped -join '; ')" }
    }
    $map = { param([string]$d) $full = [IO.Path]::GetFullPath($d); if ($CaptureMap.ContainsKey($full)) { $CaptureMap[$full] } else { $full } }
    $build = $null
    $build = {
        param([string]$refDir)
        $refDir = [IO.Path]::GetFullPath($refDir); if ($built.ContainsKey($refDir)) { return $built[$refDir] }
        $j = Get-Content -LiteralPath (Join-Path $refDir 'fixture.json') -Raw | ConvertFrom-Json
        $graph = $j.Graph; if ($graph -eq 'Generator60x16' -and $j.PSObject.Properties['StageFixture']) { $graph = 'Generator60x16Tail' }   # a stage-only chained fixture
        $tool = $builders[$graph]; if (-not $tool) { throw "No builder known for Graph '$($j.Graph)' ($refDir)." }
        $declared = [Management.Automation.Language.Parser]::ParseFile((Join-Path $script:Root "tools/$tool"), [ref]$null, [ref]$null).ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath }
        $a = @{}
        if ($graph -like 'Generator60x16*' -and $tool -eq 'New-KokoroGeneratorStageTailFixture.ps1' -and -not ($j.PSObject.Properties['FrontFixture'] -and $j.FrontFixture)) {
            $act = Join-Path $refDir 'activations.bin'; $front = $fronts[(Get-FileHash -LiteralPath $act).Hash]
            if ($front) { $fj = Get-Content -LiteralPath (Join-Path $front 'fixture.json') -Raw | ConvertFrom-Json; $a.FrontFixture = & $build $front; $a.NoiseResFixture = & $build $fj.NoiseResFixture }
        }
        foreach ($k in $childKeys) { if ($j.PSObject.Properties[$k] -and $j.$k -and $k -in $declared) { $a[$k] = & $build $j.$k } }
        $caps = @(); if ($j.PSObject.Properties['Captures']) { $caps = @($j.Captures | ForEach-Object { $_.Directory }) } elseif ($j.PSObject.Properties['Capture']) { $caps = @($j.Capture) }
        if ($caps -and 'CaptureDirectory' -in $declared) { $a.CaptureDirectory = @($caps | Select-Object -Unique | ForEach-Object { & $map $_ }) }
        $cals = @(); if ($j.PSObject.Properties['CalibrationCaptures']) { $cals = @($j.CalibrationCaptures | ForEach-Object { if ($_ -is [string]) { $_ } else { $_.Directory } }) }
        if (-not $cals -and $j.PSObject.Properties['StftFixture']) { $cals = @((Get-Content -LiteralPath (Join-Path $j.StftFixture 'fixture.json') -Raw | ConvertFrom-Json).CalibrationCaptures | ForEach-Object { if ($_ -is [string]) { $_ } else { $_.Directory } }) }
        if ($cals -and 'CalibrationDirectory' -in $declared) { $a.CalibrationDirectory = @($cals) }
        foreach ($k in $settingKeys) { if ($j.PSObject.Properties[$k] -and $null -ne $j.$k -and $k -in $declared) { $a[$k] = $j.$k } }
        if ($a.ContainsKey('CaptureDirectory') -and (Get-Command (Join-Path $script:Root "tools/$tool")).Parameters['CaptureDirectory'].ParameterType -eq [string]) { $a.CaptureDirectory = $a.CaptureDirectory[0] }
        $dest = Join-Path $out (Split-Path $refDir -Leaf); if ($refDir.EndsWith('\stft')) { $dest = Join-Path $out 'stft-' }
        $a.OutputDirectory = $dest
        Write-Host ("  {0,-44} {1}" -f (Split-Path $refDir -Leaf), $tool) -ForegroundColor DarkGray
        $null = & (Join-Path $script:Root "tools/$tool") @a
        $built[$refDir] = $dest
        $dest
    }
    & $build $Reference
}

function Test-KokoroKernel {
    <#
    .SYNOPSIS Emits kernels (any tools/Emit-HexagonProbe.ps1 -Kernel, with -Parameters) and checks their instruction bytes
    against the SDK assembler (tools/Test-HexagonEmission.ps1). One line per kernel; cached by kernel, parameters and the
    emitter sources. This is the cheap first check for a new or changed kernel, before the simulator or a phone.
    #>
    param([Parameter(Mandatory)][string[]]$Kernel, [hashtable]$Parameters = @{})
    $sourceKey = Get-KokoroSourceKey
    foreach ($k in @($Kernel | ForEach-Object { $_.Split(',') } | Where-Object { $_ })) {
        $pairs = foreach ($n in ($Parameters.Keys | Sort-Object)) { "$n=$($Parameters[$n])" }
        $key = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes("$k`n$($pairs -join "`n")`n$sourceKey"))).Substring(0, 16)
        $dir = Join-Path $script:Root "build/evaluator/kernel/$k-$key"
        $row = [ordered]@{ Kernel = $k; Parameters = ($pairs -join ' '); CodeBytes = $null; AssemblerMatch = $false; LibrarySHA256 = ''; Reason = '' }
        try {
            # Test-HexagonEmission.ps1 writes its verdict to <dir>/<kernel>/check-<guid>/verification.json.
            if (-not (Test-Path -LiteralPath $dir) -or -not (Get-ChildItem -LiteralPath $dir -Recurse -Filter 'verification.json' | Select-Object -First 1)) {
                $arguments = @('-NoProfile', '-File', (Join-Path $script:Root 'tools/Test-HexagonEmission.ps1'), '-Kernel', $k, '-OutputDirectory', $dir, '-Force')
                foreach ($n in ($Parameters.Keys | Sort-Object)) { $v = $Parameters[$n]; if ($v -is [bool]) { if ($v) { $arguments += "-$n" } } else { $arguments += "-$n", "$v" } }
                $out = & $script:Pwsh @arguments 2>&1
                if ($LASTEXITCODE) { throw (($out | Select-Object -Last 3) -join ' | ') }
            }
            $v = Get-ChildItem -LiteralPath $dir -Recurse -Filter 'verification.json' | Select-Object -First 1 | Get-Content -Raw | ConvertFrom-Json
            $row.CodeBytes = $v.CodeBytes; $row.AssemblerMatch = [bool]$v.InstructionBytesMatch; $row.LibrarySHA256 = $v.LibrarySHA256
        } catch { $row.Reason = "$_" }
        Write-Host ('{0,-6} {1,-36} {2,7} bytes {3}' -f $(if ($row.AssemblerMatch) { 'PASS' } else { 'FAIL' }), $k, $row.CodeBytes, $row.Reason) -ForegroundColor $(if ($row.AssemblerMatch) { 'Green' } else { 'Yellow' })
        if (-not $row.AssemblerMatch) { Write-Host "  ! $($script:Standards.Fail)" -ForegroundColor DarkYellow }
        [pscustomobject]$row
    }
}

function Invoke-KokoroExperiment {
    <#
    .SYNOPSIS Runs one candidate of a ratchet case (the case's parameters, overridden by -Parameters) on the phone and
    scores it. Prints one line; returns the full result. Status: keep (meets every accepted value and improves one),
    hold (meets them, no gain beyond noise), discard (misses one), crash (did not produce output).
    #>
    param([Parameter(Mandatory)][string]$Case, [hashtable]$Parameters = @{}, [string]$Setup, [string]$Hypothesis = '', [ValidateRange(1, 20)][int]$Runs = 3,
        [ValidateSet('dev.mansfieldplumbing.androidsma.preview', 'dev.mansfieldplumbing.kokoro')][string]$Package = 'dev.mansfieldplumbing.kokoro')
    $c = Get-KokoroRatchetCase $Case
    if ($Setup) {
        $s = (Import-PowerShellDataFile $script:RatchetPath).Setups[$Setup]; if ($null -eq $s) { throw "No setup '$Setup' in $script:RatchetPath." }
        $merged = @{}; foreach ($k in $s.Keys) { $merged[$k] = $s[$k] }; foreach ($k in $Parameters.Keys) { $merged[$k] = $Parameters[$k] }; $Parameters = $merged
        if (-not $Hypothesis) { $Hypothesis = "setup $Setup" }
    }
    $p = @{}; foreach ($k in $c.Parameters.Keys) { $p[$k] = $c.Parameters[$k] }; foreach ($k in $Parameters.Keys) { $p[$k] = $Parameters[$k] }
    $label = ($p.Keys | Sort-Object | ForEach-Object { "$_=$($p[$_])" }) -join ' '
    $r = [ordered]@{ Case = $c.Name; Setup = $label; Status = 'crash'; MedianMs = $null; PcmSnrDb = $null; Clipped = $null; PcmSHA256 = $null; Wav = $null; Reason = '' }
    try {
        if ($c.BaselineManifest) { Test-KokoroBaselineManifest -Path $c.BaselineManifest }
        $e = Invoke-KokoroEmission -Kernel $c.Kernel -Parameters $p
        $inputDir = Join-Path $script:Root $c.Input
        if ($null -ne $e.PSObject.Properties['Layout']) {
            $out = & (Join-Path $script:Root 'tools/Invoke-GeneratorTailProbe.ps1') -EmissionDirectory $e.Directory -EmissionArtifact $e -FixtureDirectory $inputDir -Soc $c.Soc -Runs $Runs -Package $Package -TimeoutSeconds 300 -Adb (Get-KokoroAdbClient) 2>&1
        } else {
            $out = & $script:Pwsh -NoProfile -File (Join-Path $script:Root 'tools/Invoke-GeneratorTailProbe.ps1') -EmissionDirectory $e.Directory -FixtureDirectory $inputDir -Soc $c.Soc -Runs $Runs -Package $Package -TimeoutSeconds 300 -Adb (Get-KokoroAdbClient) 2>&1
        }
        $text = ($out | ForEach-Object { "$_" }) -join "`n"
        $field = { param([string]$n) $i = $text.IndexOf("$n="); if ($i -lt 0) { return $null }; $j = $i + $n.Length + 1; $k = $j; while ($k -lt $text.Length -and -not [char]::IsWhiteSpace($text[$k])) { $k++ }; $text.Substring($j, $k - $j) }
        $outputPath = & $field 'OutputPath'
        if (-not $outputPath -or $text -notmatch '(?m)^Passed=True\s*$' -or $text -notmatch '(?m)^StartupRestored=True\s*$') {
            $r.Reason = "phone run failed or startup was not restored: $(($out | Select-Object -Last 3) -join ' | ')"; throw 'invalid phone receipt'
        }
        $r.MedianMs = [double](& $field 'MedianRegionMs')
        $wavDir = Join-Path $script:Root 'build/evaluator/wav'; $null = New-Item -ItemType Directory -Force $wavDir
        $r.Wav = Join-Path $wavDir ("{0}-{1}-{2:yyyyMMdd-HHmmss}.wav" -f $c.Name, $e.Key, (Get-Date))
        $pcmOffset = if ($null -ne $e.PSObject.Properties['Layout']) { [int]$e.Layout.PcmOffset } else {
            [int](Get-Content -LiteralPath (Join-Path $e.Directory 'runner-layout.json') -Raw | ConvertFrom-Json).PcmOffset
        }
        $m = & (Join-Path $script:Root 'tools/Measure-KokoroPcmSnr.ps1') -OutputPath $outputPath -FixtureDirectory $inputDir -PcmOffset $pcmOffset -WavPath $r.Wav
        $r.PcmSnrDb = $m.PcmSnrDb; $r.Clipped = $m.ClippedSamples; $r.PcmSHA256 = $m.PcmSHA256
        $misses = @()
        if ($r.PcmSnrDb -lt $c.PcmSnrDbFloor) { $misses += "PCM $($r.PcmSnrDb) dB < floor $($c.PcmSnrDbFloor)" }
        if ($c.ClippedCeiling -ne $null -and $r.Clipped -gt $c.ClippedCeiling) { $misses += "clipped $($r.Clipped) > $($c.ClippedCeiling)" }
        if ($c.PcmSHA256 -and -not $Parameters.Count -and $r.PcmSHA256 -ne $c.PcmSHA256) { $misses += "PCM hash $($r.PcmSHA256.Substring(0, 8)) != accepted $($c.PcmSHA256.Substring(0, 8))" }
        if ($r.MedianMs -gt $c.MedianMsCeiling * (1 + $c.NoiseFraction)) { $misses += "median $($r.MedianMs) ms > ceiling $($c.MedianMsCeiling) (+$([int](100 * $c.NoiseFraction))% noise)" }
        $gain = ($r.MedianMs -lt $c.MedianMsCeiling * (1 - $c.NoiseFraction)) -or ($r.PcmSnrDb -gt $c.PcmSnrDbFloor + 0.1)
        $r.Status = if ($misses) { 'discard' } elseif ($gain) { 'keep' } else { 'hold' }
        $r.Reason = $misses -join '; '
        # A case with no accepted values yet: its first run is a measurement, not a pass; the values it sets are
        # committed with the case (and Test-KokoroRatchet does not count it as passing).
        if ($null -eq $c.MedianMsCeiling -or $null -eq $c.PcmSnrDbFloor) { $r.Status = 'measured'; $r.Reason = 'no accepted values yet: this run sets them' }
    } catch { if (-not $r.Reason) { $r.Reason = "$_" } }
    $null = New-Item -ItemType Directory -Force (Split-Path $script:LogPath)
    if (-not (Test-Path $script:LogPath)) { [IO.File]::WriteAllText($script:LogPath, "time`tcommit`tcase`tsetup`tstatus`tmedian_ms`tpcm_db`tclipped`tpcm_sha256`treason`thypothesis`n") }
    $commit = (git -C $script:Root rev-parse --short HEAD 2>$null) + $(if (git -C $script:Root status --porcelain 2>$null) { '+' } else { '' })
    [IO.File]::AppendAllText($script:LogPath, ((@((Get-Date).ToString('s'), $commit, $r.Case, $r.Setup, $r.Status, $r.MedianMs, $r.PcmSnrDb, $r.Clipped, $r.PcmSHA256, $r.Reason, $Hypothesis) -join "`t") + "`n"))
    $color = @{ keep = 'Green'; hold = 'Gray'; discard = 'Yellow'; crash = 'Red'; measured = 'Cyan' }[$r.Status]
    Write-Host ("{0,-8} {1}  [{2}]  {3} ms  {4} dB  clip {5}  pcm {6}  {7}" -f $r.Status.ToUpper(), $c.Name, $label, $r.MedianMs, $r.PcmSnrDb, $r.Clipped, $(if ($r.PcmSHA256) { $r.PcmSHA256.Substring(0, 8) }), $r.Reason) -ForegroundColor $color
    if ($r.Status -in 'discard', 'crash') { Write-Host "  ! $($script:Standards.Fail)" -ForegroundColor DarkYellow } elseif ($r.Status -eq 'keep') { Write-Host "  ! $($script:Standards.Pass)" -ForegroundColor DarkYellow }
    [pscustomobject]$r
}

function Invoke-KokoroSweep {
    <# .SYNOPSIS Every combination of -Grid values as experiments on one case; the experiment log keeps every row. #>
    param([Parameter(Mandatory)][string]$Case, [Parameter(Mandatory)][hashtable]$Grid, [string]$Hypothesis = '', [int]$Runs = 3)
    $combos = @(@{})
    foreach ($k in ($Grid.Keys | Sort-Object)) { $combos = @(foreach ($c in $combos) { foreach ($v in @($Grid[$k])) { $n = $c.Clone(); $n[$k] = $v; $n } }) }
    foreach ($c in $combos) { Invoke-KokoroExperiment -Case $Case -Parameters $c -Hypothesis $Hypothesis -Runs $Runs }
}

function Compare-KokoroSetup {
    <#
    .SYNOPSIS Runs named setups (tools/Kokoro.Ratchet.psd1 Setups) on one case and prints them fastest first, with
    the change against Baseline. Every run is also an experiment-log row.
    #>
    param([Parameter(Mandatory)][string]$Case, [string[]]$Setup = @('Baseline'), [int]$Runs = 3)
    $names = @($Setup | ForEach-Object { $_.Split(',') } | Where-Object { $_ }); if ('Baseline' -notin $names) { $names = @('Baseline') + $names }
    $rows = foreach ($n in $names) { $r = Invoke-KokoroExperiment -Case $Case -Setup $n -Runs $Runs 6>$null; [pscustomobject]@{ Setup = $n; Status = $r.Status; MedianMs = $r.MedianMs; PcmSnrDb = $r.PcmSnrDb; Clipped = $r.Clipped; Pcm = $(if ($r.PcmSHA256) { $r.PcmSHA256.Substring(0, 8) }); Reason = $r.Reason } }
    $base = ($rows | Where-Object Setup -eq 'Baseline').MedianMs
    foreach ($r in ($rows | Sort-Object { if ($null -eq $_.MedianMs) { [double]::MaxValue } else { $_.MedianMs } })) {
        $noise = (Get-KokoroRatchetCase $Case).NoiseFraction
        $delta = if ($base -and $r.MedianMs) { $d = ($r.MedianMs - $base) / $base; '{0:+0.0;-0.0}%{1}' -f (100 * $d), $(if ([math]::Abs($d) -lt $noise -and $r.Setup -ne 'Baseline') { ' (noise)' } else { '' }) } else { '' }
        Write-Host ('{0,-10} {1,-8} {2,9} ms {3,7}  {4,6} dB  clip {5}  pcm {6}  {7}' -f $r.Setup, $r.Status, $r.MedianMs, $delta, $r.PcmSnrDb, $r.Clipped, $r.Pcm, $r.Reason)
    }
    $rows
}

function Test-KokoroRatchet {
    <#
    .SYNOPSIS Runs every ratchet case (or -Case) with its accepted setup, prints one line for the commit message, writes
    a JSON receipt beside the experiment log, and returns the receipt. Any regression or crash, and any requested case
    that is neither run nor marked blocked, throws after the receipt is written (a nonzero exit under pwsh -File).
    #>
    param([string[]]$Case, [int]$Runs = 3)
    $all = @(Get-KokoroRatchetCase)
    $unknown = @($Case | Where-Object { $_ -and $_ -notin $all.Name })
    $cases = @($all | Where-Object { -not $Case -or $_.Name -in $Case })
    $blocked = @($cases | Where-Object { $_.Blocked })
    foreach ($c in $blocked) { Write-Host ("BLOCKED  {0}  ({1})  {2}" -f $c.Name, $c.Audio, $c.Blocked) -ForegroundColor DarkGray }
    $results = @(foreach ($c in ($cases | Where-Object { -not $_.Blocked })) { Invoke-KokoroExperiment -Case $c.Name -Runs $Runs })
    $bad = @($results | Where-Object Status -in 'discard', 'crash'); $better = @($results | Where-Object Status -eq 'keep')
    $line = "ratchet: {0} run, {1} regressions, {2} improved, {3} blocked" -f $results.Count, $bad.Count, $better.Count, $blocked.Count
    $unaccepted = @($results | Where-Object Status -eq 'measured')
    $receipt = [ordered]@{ Line = $line; Passed = (-not $bad.Count -and -not $unknown.Count -and -not $unaccepted.Count -and $results.Count -gt 0); Date = (Get-Date).ToString('o')
        Commit = (git -C $script:Root rev-parse HEAD 2>$null); Dirty = [bool](git -C $script:Root status --porcelain 2>$null)
        Results = @($results | ForEach-Object { [ordered]@{ Case = $_.Case; Setup = $_.Setup; Status = $_.Status; MedianMs = $_.MedianMs; PcmSnrDb = $_.PcmSnrDb; Clipped = $_.Clipped; PcmSHA256 = $_.PcmSHA256; Reason = $_.Reason } })
        Blocked = @($blocked | ForEach-Object { [ordered]@{ Case = $_.Name; Reason = $_.Blocked } }); UnknownCases = $unknown }
    $receiptPath = Join-Path (Split-Path $script:LogPath) 'ratchet-latest.json'
    [IO.File]::WriteAllText($receiptPath, ($receipt | ConvertTo-Json -Depth 5))
    Write-Host $line -ForegroundColor $(if ($receipt.Passed) { 'Green' } else { 'Yellow' })
    [pscustomobject]$receipt
    if (-not $receipt.Passed) { throw "Ratchet failed: $line$(if ($unknown) { "; unknown cases: $($unknown -join ', ')" })$(if (-not $results.Count) { '; no case ran' }) (receipt $receiptPath)" }
}

function Update-KokoroRatchet {
    <#
    .SYNOPSIS Moves one case's accepted values to a measured experiment result (a 'keep' row), in the committed ratchet
    file: the median becomes the new ceiling, the SNR the new floor (never lowered), the PCM hash the accepted hash.
    #>
    param([Parameter(Mandatory)]$Result, [hashtable]$Parameters)
    if ($Result.Status -ne 'keep') { throw "Only a 'keep' result moves the ratchet (this one is '$($Result.Status)')." }
    $text = [IO.File]::ReadAllText($script:RatchetPath)
    $c = Get-KokoroRatchetCase $Result.Case
    $text = $text.Replace("MedianMsCeiling = $($c.MedianMsCeiling)", "MedianMsCeiling = $($Result.MedianMs)")
    if ($Result.PcmSnrDb -gt $c.PcmSnrDbFloor) { $text = $text.Replace("PcmSnrDbFloor = $($c.PcmSnrDbFloor)", "PcmSnrDbFloor = $($Result.PcmSnrDb)") }
    if ($c.PcmSHA256) { $text = $text.Replace("PcmSHA256 = '$($c.PcmSHA256)'", "PcmSHA256 = '$($Result.PcmSHA256)'") }
    [IO.File]::WriteAllText($script:RatchetPath, $text)
    Write-Host "Ratchet moved for $($c.Name); commit tools/Kokoro.Ratchet.psd1 with the change and its score line." -ForegroundColor Green
}

Export-ModuleMember -Function Get-KokoroPwshSource, Get-KokoroAdbClient, Invoke-KokoroResidentJob, Stop-KokoroDeviceSession,Get-KokoroSourceKey,Get-KokoroRatchetCase, Invoke-KokoroEmission, Test-KokoroKernel, New-KokoroJobInput, Invoke-KokoroExperiment, Invoke-KokoroSweep, Compare-KokoroSetup, Test-KokoroRatchet, Update-KokoroRatchet
