using module ./SpeakerObservation.psm1
#requires -Version 7.7
param(
    [Parameter(Mandatory)][string] $Root,
    [ValidateSet('Initialize','Run','Worker','Step','Status','Verify','Pause','Continue','Cancel')][string] $Action = 'Run',
    [string] $Objective,
    [string] $Plan,
    [string] $InputRepository,
    [string] $HeartPackage,
    [string] $Renderer
)
$ErrorActionPreference = 'Stop'
$base = [IO.Path]::GetFullPath($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Root))
$corpus = Join-Path $base 'corpus'
$control = Join-Path $base 'control.json'
$leasePath = Join-Path $base 'dispatch.lock'
$entry = Join-Path $PSScriptRoot 'Invoke-SpeakerObservation.ps1'
$objectiveRef = Join-Path $base 'objective.ref'

function Open-AcquisitionLease([string] $Path, [bool] $Wait) {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    do {
        try { return [IO.File]::Open($Path, 'OpenOrCreate', 'ReadWrite', 'None') }
        catch [IO.IOException] {
            $code = $_.Exception.HResult -band 0xffff
            if ($code -notin 11,32,33) { throw }
            if (!$Wait) { return }
            if ($clock.Elapsed.TotalMinutes -ge 5) { throw "Lease timeout for $Path." }
            Start-Sleep -Milliseconds 100
        }
    } while ($true)
}

function Set-AcquisitionJson([string] $Path, $Value) {
    $temp = "$Path.partial"
    $file = [IO.File]::Open($temp, 'Create', 'Write', 'None')
    try { $file.Write((ConvertTo-SpeakerBytes $Value)); $file.Flush($true) }
    finally { $file.Dispose() }
    [IO.File]::Move($temp, $Path, $true)
}

function Get-AcquisitionJson([string] $Path) {
    $file = [IO.File]::Open($Path, 'Open', 'Read', [IO.FileShare]'ReadWrite,Delete')
    $reader = [IO.StreamReader]::new($file)
    try { $reader.ReadToEnd() | ConvertFrom-Json -AsHashtable } finally { $reader.Dispose() }
}

function Get-AcquisitionControl {
    try { Get-AcquisitionJson $control } catch [IO.FileNotFoundException] { return }
}

function Set-AcquisitionControl([string] $State, [string] $Reason) {
    $guard = Open-AcquisitionLease $leasePath $true
    try {
        if ([IO.File]::Exists($control) -and (Get-AcquisitionJson $control).State -ceq 'Cancel') {
            if ($State -ceq 'Cancel') { return }
            throw 'A cancelled objective is terminal.'
        }
        if ($State -ceq 'Continue') { [IO.File]::Delete($control); return }
        Set-AcquisitionJson $control ([ordered]@{State=$State; Reason=$Reason; Utc=[DateTimeOffset]::UtcNow.ToString('o')})
    } finally { $guard.Dispose() }
}

function Get-AcquisitionStatus {
    $done = @(Get-ChildItem -LiteralPath "$base/progress" -Filter '*.ref' -File)
    $fail = @(Get-ChildItem -LiteralPath "$base/failures" -Filter '*.json' -File)
    $runs = foreach ($path in $done) {
        $receipt = (Read-SpeakerMetadata $base $path.FullName).Value
        if ($receipt.ObjectiveSHA256 -cne $goalInfo.SHA256 -or $receipt.Case -cne $path.BaseName -or
            $receipt.Observations -ne $receipt.Records.Count) { throw "Invalid case receipt $($path.BaseName)." }
        $receipt
    }
    $elapsed = [double]($runs | Measure-Object WorkSeconds -Sum).Sum
    $observations = [int]($runs | Measure-Object Observations -Sum).Sum
    $audio = [long]($runs | Measure-Object Samples -Sum).Sum
    $allocated = if ([IO.File]::Exists("$base/usage.json")) { (Get-AcquisitionJson "$base/usage.json").StoredBytes } else {0}
    $staged = [long](Get-ChildItem -LiteralPath "$base/slots" -Recurse -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
    $controlState = Get-AcquisitionControl
    [pscustomobject]@{
        ObjectiveSHA256=$goalInfo.SHA256; Purpose=$goal.Purpose; PlannedCases=$goal.Cases.Count
        State=if ($controlState) {$controlState.State} elseif ($done.Count -eq $goal.Cases.Count) {'Complete'} elseif ($fail.Count) {'Attention'} else {'Ready'}
        ControlReason=$controlState.Reason
        CompletedCases=$done.Count; RemainingCases=$goal.Cases.Count-$done.Count; FailedCases=$fail.Count
        Observations=$observations; AudioSeconds=$audio/24000; WorkerSeconds=$elapsed
        ObservationsPerWorkerMinute=if ($elapsed) {60*$observations/$elapsed} else {0}
        PublishedBytes=$allocated; StagingBytes=$staged; PublicationRecoveryPending=[IO.File]::Exists("$base/publish.pending")
        PeakWorkingSetBytes=[long]($runs | Measure-Object PeakWorkingSetBytes -Maximum).Maximum
        FreeBytes=([IO.DriveInfo]::new([IO.Path]::GetPathRoot($base))).AvailableFreeSpace
        LastInterruption=if ([IO.File]::Exists("$base/last-interruption.json")) {Get-AcquisitionJson "$base/last-interruption.json"}
    }
}

function Get-CorpusFiles([string] $Path) {
    foreach ($folder in 'stock-activation-buffers','metadata','inputs','records') {
        if ($folder -ceq 'inputs' -and [IO.File]::Exists("$Path/recipe.ref")) { Get-Item -LiteralPath "$Path/recipe.ref" }
        $dir = Join-Path $Path $folder
        if ([IO.Directory]::Exists($dir)) { Get-ChildItem -LiteralPath $dir -File }
    }
}

function Publish-AcquisitionCase([string] $Slot, $Row, [double] $Seconds, [int] $Created, [int] $Reused) {
    $case = $Row.Case
    $phase = Join-Path $Slot 'capture'
    $textHash = Get-SpeakerDigest ([Text.Encoding]::UTF8.GetBytes($Row.Text))
    $inputRef = "inputs/$textHash.ref"
    $inputInfo = Read-SpeakerMetadata $phase "$phase/$inputRef"
    $recipe = Read-SpeakerMetadata $phase "$phase/recipe.ref"
    $records = @(Get-ChildItem -LiteralPath "$phase/records" -Filter '*.ref' -File | Sort-Object Name)
    $expected = $goal.Voices.Count
    if ($goal.FixedClock) { $expected += ($goal.Voices.Count-1) * $(if ($Row.Components -ceq 'true') {3} else {1}) }
    if ($records.Count -ne $expected -or $inputInfo.Value.Case -cne $case -or $inputInfo.Value.Split -cne $Row.Split -or
        $inputInfo.Value.OriginalText -cne $Row.Text -or $inputInfo.Value.RecipeSHA256 -cne $recipe.SHA256) {
        throw "Staged input or record count does not match assigned case $case."
    }
    $samples = 0L
    $identities = [ordered]@{}
    $blobs = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($item in $records) {
        $observation = Open-SpeakerObservation $phase $item.BaseName
        if ($observation.Request.InputSHA256 -cne $inputInfo.SHA256 -or $observation.Request.RecipeSHA256 -cne $recipe.SHA256) {
            throw "Staged observation belongs to another input or recipe."
        }
        $samples += $observation.Tensors['generator.waveform'].Count
        $identities[$observation.Id] = $observation.SHA256
        foreach ($tensor in $observation.Tensors.Values) { if ($tensor.Retained) { $null=$blobs.Add($tensor.SHA256) } }
    }
    $files = @(
        foreach ($digest in $blobs) { Get-Item -LiteralPath "$phase/stock-activation-buffers/$digest.gz" }
        foreach ($digest in (@($recipe.SHA256,$inputInfo.SHA256)+@($identities.Values))) { Get-Item -LiteralPath "$phase/metadata/$digest.json" }
        Get-Item -LiteralPath "$phase/recipe.ref","$phase/$inputRef"
        $records
    )
    $guard = Open-AcquisitionLease $leasePath $true
    try {
        if ([IO.File]::Exists("$base/progress/$Case.ref")) { return }
        $pending = Join-Path $base 'publish.pending'
        $usage = Join-Path $base 'usage.json'
        if ([IO.File]::Exists($pending) -or ![IO.File]::Exists($usage)) {
            $stored = 0L
            foreach ($item in Get-CorpusFiles $corpus) {
                if ($item.Name.EndsWith('.partial',[StringComparison]::Ordinal)) { [IO.File]::Delete($item.FullName) }
                else { $stored += $item.Length }
            }
            Set-AcquisitionJson $usage @{StoredBytes=$stored}
            [IO.File]::Delete($pending)
        }
        $stored = (Get-AcquisitionJson $usage).StoredBytes
        if (($stored -isnot [long] -and $stored -isnot [int]) -or $stored -lt 0) { throw 'Invalid published-byte ledger.' }
        $mapped = [Collections.Generic.List[object]]::new()
        $added = 0L
        foreach ($item in $files) {
            $relative = [IO.Path]::GetRelativePath($phase,$item.FullName)
            $destination = Join-Path $corpus $relative
            if ([IO.File]::Exists($destination)) {
                if ((Get-FileHash -LiteralPath $destination).Hash -cne (Get-FileHash -LiteralPath $item.FullName).Hash) {
                    throw "Conflicting or corrupt published file $relative. Original evidence preserved."
                }
            } else {
                $added += $item.Length
                $mapped.Add(@{Source=$item.FullName; Destination=$destination})
            }
        }
        if ($stored+$added -gt [long]$goal.MaxEvidenceMiB*1MB) { throw 'Published evidence byte cap reached.' }
        Assert-AcquisitionFreeSpace $added
        Set-AcquisitionJson $pending @{Case=$Case; AddedBytes=$added}
        foreach ($move in $mapped) {
            $target = $move.Destination
            $temp = "$target.partial"
            $source = [IO.File]::OpenRead($move.Source)
            try {
                $file = [IO.File]::Open($temp,'CreateNew','Write','None')
                try { $source.CopyTo($file); $file.Flush($true) } finally { $file.Dispose() }
            } finally { $source.Dispose() }
            [IO.File]::Move($temp,$target)
        }
        Set-AcquisitionJson $usage @{StoredBytes=$stored+$added}
        [IO.File]::Delete($pending)
        $peak = [Diagnostics.Process]::GetCurrentProcess().PeakWorkingSet64
        $null = Publish-SpeakerMetadata $base "$base/progress/$Case.ref" ([ordered]@{
            Schema='Kokoroku.SpeakerCaseReceipt/1'; ObjectiveSHA256=$goalInfo.SHA256; Case=$Case
            Observations=$records.Count; Samples=$samples; Records=$identities; NewBytes=$added
            CreatedThisAttempt=$Created; ReusedFromStaging=$Reused; ProcessId=$PID
            WorkSeconds=$Seconds; PeakWorkingSetBytes=$peak; Utc=[DateTimeOffset]::UtcNow.ToString('o')
        })
    } finally { $guard.Dispose() }
}

function Clear-AcquisitionSlot([string] $Slot) {
    # The slot lease stays held. Keep the assignment until all disposable files are gone.
    foreach ($item in Get-CorpusFiles "$Slot/capture") { [IO.File]::Delete($item.FullName) }
    foreach ($name in 'writer.lock','recipe.ref.partial') { [IO.File]::Delete("$Slot/capture/$name") }
    $guard = Open-AcquisitionLease $leasePath $true
    try { foreach ($name in 'plan.csv','job.json.partial','job.json') { [IO.File]::Delete("$Slot/$name") } }
    finally { $guard.Dispose() }
}

function Assert-AcquisitionFreeSpace([long] $Additional) {
    if (([IO.DriveInfo]::new([IO.Path]::GetPathRoot($base))).AvailableFreeSpace -lt [long]$goal.MinFreeMiB*1MB+$Additional) {
        throw 'Acquisition volume reached its free-space reserve.'
    }
}

function Invoke-AcquisitionStep {
    if ([IO.File]::Exists($control)) { return 4 }
    $slotLease = $null
    try {
        for ($number=0; $number -lt $goal.MaxWorkers; $number++) {
            $slot = Join-Path $base "slots/$number"
            $slotLease = Open-AcquisitionLease "$slot/worker.lock" $false
            if (!$slotLease) { continue }
            if ([IO.File]::Exists("$slot/job.json")) {
                $job = Get-AcquisitionJson "$slot/job.json"
                if ([IO.File]::Exists("$base/progress/$($job.Case).ref")) { Clear-AcquisitionSlot $slot }
                elseif ([IO.File]::Exists("$base/failures/$($job.Case).json")) { $slotLease.Dispose(); $slotLease=$null; continue }
            }
            break
        }
        if (!$slotLease) { return 2 }
        $guard = Open-AcquisitionLease $leasePath $true
        try {
            if (![IO.File]::Exists("$slot/job.json")) {
                $assigned = @(Get-ChildItem -LiteralPath "$base/slots" -Directory | ForEach-Object {
                    $path = Join-Path $_.FullName 'job.json'
                    if ([IO.File]::Exists($path)) { (Get-AcquisitionJson $path).Case }
                })
                $next = $null
                foreach ($row in $goal.Cases) {
                    if ($row.Case -notin $assigned -and ![IO.File]::Exists("$base/progress/$($row.Case).ref") -and ![IO.File]::Exists("$base/failures/$($row.Case).json")) {
                        $next=$row; break
                    }
                }
                if (!$next) { return 2 }
                Set-AcquisitionJson "$slot/job.json" @{Case=$next.Case; ObjectiveSHA256=$goalInfo.SHA256}
            }
            $job = Get-AcquisitionJson "$slot/job.json"
            $case = @($goal.Cases.Where({$_.Case -ceq $job.Case}))
            if ($job.ObjectiveSHA256 -cne $goalInfo.SHA256 -or $case.Count -ne 1) { throw 'Slot points to a different objective.' }
            $job.ProcessId = $PID
            Set-AcquisitionJson "$slot/job.json" $job
        } finally { $guard.Dispose() }
        $started = [Diagnostics.Stopwatch]::StartNew()
        try {
            Assert-AcquisitionFreeSpace ([long]$goal.MaxStageMiB*$goal.MaxWorkers*1MB)
            [pscustomobject]$case[0] | Export-Csv -LiteralPath "$slot/plan.csv"
            $argsForCapture = @{
                Root="$slot/capture"; Plan="$slot/plan.csv"; InputRepository=$goal.InputRepository
                HeartPackage=$goal.HeartPackage; Renderer=$goal.Renderer; Voices=[string[]]$goal.Voices
                Threads=$goal.Threads; NaturalOnly=!$goal.FixedClock; MaxPhones=$goal.MaxPhones
                MaxStoreMiB=$goal.MaxStageMiB-80; ControlPath=$control
            }
            $events = @(& $entry @argsForCapture)
            $completion = @($events -clike 'DONE *')
            $outcome = if ($completion.Count -eq 1) { [regex]::Match($completion[0],'^DONE created=(\d+) reused=(\d+) ') }
            if (!$outcome -or !$outcome.Success) {
                if ([IO.File]::Exists($control)) { return 4 }
                throw 'Case exited without a completed capture.'
            }
            Publish-AcquisitionCase $slot $case[0] $started.Elapsed.TotalSeconds ([int]$outcome.Groups[1].Value) ([int]$outcome.Groups[2].Value)
            Clear-AcquisitionSlot $slot
            return 0
        } catch {
            Set-AcquisitionJson "$base/failures/$($job.Case).json" ([ordered]@{
                Case=$job.Case; Error=$_.Exception.Message; Stack=$_.ScriptStackTrace
                Seconds=$started.Elapsed.TotalSeconds; Utc=[DateTimeOffset]::UtcNow.ToString('o'); Slot=$slot
            })
            return 5
        }
    } finally { if ($slotLease) { $slotLease.Dispose() } }
}

function Start-AcquisitionProcess([string] $Operation) {
    $info = [Diagnostics.ProcessStartInfo]::new((Join-Path $PSHOME $(if ($IsWindows) {'pwsh.exe'} else {'pwsh'})))
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    foreach ($arg in '-NoProfile','-NonInteractive','-File',$PSCommandPath,'-Action',$Operation,'-Root',$base) { $info.ArgumentList.Add($arg) }
    [Diagnostics.Process]::Start($info)
}

if ($Action -ceq 'Initialize') {
    $null = [IO.Directory]::CreateDirectory($base)
    $guard = Open-AcquisitionLease $leasePath $true
    try {
        if ([IO.File]::Exists($objectiveRef)) { throw 'Objective already initialized.' }
        $spec = Import-PowerShellDataFile -LiteralPath $Objective
        if (!$spec.Purpose -or $spec.FixedClock -isnot [bool]) { throw 'Specify Purpose and FixedClock in the objective.' }
        foreach ($limit in @(@('MaxWorkers',1,32),@('Threads',1,64),@('MaxWorkerMiB',64,1048576),
            @('MaxStageMiB',96,65536),@('MaxEvidenceMiB',1,1048576),@('MinFreeMiB',0,1048576),@('MaxPhones',1,510))) {
            $value = $spec[$limit[0]]
            if ($value -isnot [int] -or $value -lt $limit[1] -or $value -gt $limit[2]) { throw "Invalid objective limit $($limit[0])." }
        }
        [string[]] $voices = $spec.Voices
        if (!$voices.Count -or @($voices | Sort-Object -Unique).Count -ne $voices.Count -or
            @($voices.Where({$_ -cnotin 'af_heart','am_michael','af_bella'})).Count -or
            ($spec.FixedClock -and $voices[0] -cne 'af_heart')) { throw 'Invalid objective voices.' }
        $cases = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        $texts = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        $groups = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
        $rows = @(foreach ($row in Import-Csv -LiteralPath $Plan) {
            $normalized = [regex]::Replace($row.Text.Normalize([Text.NormalizationForm]::FormC).Trim(),'\s+',' ')
            if ($row.Case -cnotmatch '^[a-z0-9-]{1,64}$' -or $row.Group -cnotmatch '^[a-z0-9-]{1,64}$' -or
                $row.Split -cnotin 'train','development','withheld' -or $row.Components -cnotin 'true','false' -or
                !$normalized -or $row.Text.Length -gt 4096 -or !$cases.Add($row.Case) -or !$texts.Add($normalized)) { throw "Invalid or duplicate candidate $($row.Case)." }
            if (!$groups.TryAdd($row.Group,$row.Split) -and $groups[$row.Group] -cne $row.Split) { throw "Group $($row.Group) crosses partitions." }
            [ordered]@{Case=$row.Case; Split=$row.Split; Group=$row.Group; Components=$row.Components; Text=$row.Text
                Rank=(Get-SpeakerDigest (ConvertTo-SpeakerBytes @([string]$spec.SelectionSeed,$row.Case,$normalized)))}
        })
        $selected = @(foreach ($split in 'train','development','withheld') {
            $count = $spec.SplitCounts[$split]
            if ($count -isnot [int] -or $count -lt 0 -or $count -gt 100000) { throw "Invalid quota for $split." }
            $pool = @($rows | Where-Object Split -CEQ $split | Sort-Object Rank,Case)
            if ($pool.Count -lt $count) { throw "Insufficient candidate rows for $split." }
            $pool | Select-Object -First $count
        })
        if (!$selected.Count) { throw 'The objective selects no inputs.' }
        foreach ($folder in 'metadata','progress','failures','slots','corpus/metadata','corpus/inputs','corpus/records','corpus/stock-activation-buffers') {
            $null = [IO.Directory]::CreateDirectory((Join-Path $base $folder))
        }
        for ($i=0; $i -lt $spec.MaxWorkers; $i++) { $null=[IO.Directory]::CreateDirectory("$base/slots/$i") }
        $settings = [ordered]@{
            Schema='Kokoroku.SpeakerObjective/1'; Purpose=[string]$spec.Purpose; SelectionSeed=[string]$spec.SelectionSeed
            CandidatePlanSHA256=(Get-FileHash -LiteralPath $Plan).Hash; Voices=$voices; FixedClock=$spec.FixedClock
            CaptureSHA256=(Get-FileHash -LiteralPath $entry).Hash
            TensorModuleSHA256=(Get-FileHash -LiteralPath "$PSScriptRoot/SpeakerObservation.psm1").Hash
            InputRepository=(Resolve-Path -LiteralPath $InputRepository).Path; HeartPackage=(Resolve-Path -LiteralPath $HeartPackage).Path
            Renderer=(Resolve-Path -LiteralPath $Renderer).Path; Cases=$selected
        }
        foreach ($key in 'MaxWorkers','Threads','MaxWorkerMiB','MaxStageMiB','MaxEvidenceMiB','MinFreeMiB','MaxPhones') { $settings[$key]=$spec[$key] }
        $selected | ForEach-Object {[pscustomobject]$_} | Export-Csv -LiteralPath "$base/plan.csv"
        $settings.PlanSHA256 = (Get-FileHash -LiteralPath "$base/plan.csv").Hash
        "Initialized objective $(Publish-SpeakerMetadata $base $objectiveRef $settings) with $($selected.Count) inputs."
    } finally { $guard.Dispose() }
    return
}

$goalInfo = Read-SpeakerMetadata $base $objectiveRef
$goal = $goalInfo.Value
if ($goal.Schema -cne 'Kokoroku.SpeakerObjective/1') { throw 'Invalid acquisition objective.' }
if ($Action -in 'Step','Run','Worker' -and ($goal.CaptureSHA256 -cne (Get-FileHash -LiteralPath $entry).Hash -or
    $goal.TensorModuleSHA256 -cne (Get-FileHash -LiteralPath "$PSScriptRoot/SpeakerObservation.psm1").Hash)) {
    throw 'The capture sources differ from this objective.'
}
switch ($Action) {
    'Status' { Get-AcquisitionStatus }
    'Pause' { Set-AcquisitionControl 'Pause' 'Operator request' }
    'Continue' { Set-AcquisitionControl 'Continue' 'Operator request' }
    'Cancel' { Set-AcquisitionControl 'Cancel' 'Operator request' }
    'Verify' {
        if ((Get-FileHash -LiteralPath "$base/plan.csv").Hash -cne $goal.PlanSHA256) { throw 'Frozen plan differs from the objective.' }
        $argsForVerify = @{Root=$corpus; Plan="$base/plan.csv"; Mode='Verify'; Voices=[string[]]$goal.Voices; NaturalOnly=!$goal.FixedClock}
        & $entry @argsForVerify
        foreach ($row in $goal.Cases) {
            $receipt = (Read-SpeakerMetadata $base "$base/progress/$($row.Case).ref").Value
            if ($receipt.ObjectiveSHA256 -cne $goalInfo.SHA256 -or $receipt.Case -cne $row.Case) { throw 'Case receipt belongs to another objective.' }
            foreach ($id in $receipt.Records.Keys) {
                if ((Open-SpeakerObservation $corpus $id).SHA256 -cne $receipt.Records[$id]) { throw "Committed observation differs at $id." }
            }
        }
    }
    'Step' { exit (Invoke-AcquisitionStep) }
    'Worker' {
        while (![IO.File]::Exists($control)) {
            $child = Start-AcquisitionProcess 'Step'
            try {
                while (!$child.WaitForExit(200)) {
                    $child.Refresh()
                    if ($child.HasExited) { break }
                    try { $privateBytes = $child.PrivateMemorySize64 } catch { if ($child.HasExited) { break }; throw }
                    if ($privateBytes -gt [long]$goal.MaxWorkerMiB*1MB) {
                        try {
                            Set-AcquisitionControl 'Pause' "Worker $($child.Id) exceeded the sampled private memory budget at $privateBytes bytes."
                            $guard = Open-AcquisitionLease $leasePath $true
                            try { Set-AcquisitionJson "$base/last-interruption.json" @{
                                Kind='MemoryBudget'; ProcessId=$child.Id; PrivateBytes=$privateBytes
                                LimitBytes=[long]$goal.MaxWorkerMiB*1MB; Utc=[DateTimeOffset]::UtcNow.ToString('o')
                            } } finally { $guard.Dispose() }
                        }
                        finally { if (!$child.HasExited) { $child.Kill(); $child.WaitForExit() } }
                        return
                    }
                }
                if ($child.ExitCode -in 4,5) { return }
                if ($child.ExitCode -notin 0,2,5) {
                    $guard = Open-AcquisitionLease $leasePath $true
                    try { Set-AcquisitionJson "$base/last-interruption.json" @{ProcessId=$child.Id; ExitCode=$child.ExitCode; Utc=[DateTimeOffset]::UtcNow.ToString('o')} }
                    finally { $guard.Dispose() }
                    throw "Capture process exited $($child.ExitCode). Restart to resume the slot."
                }
                if ($child.ExitCode -eq 0) { continue }
            } finally { $child.Dispose() }
            if (@(Get-ChildItem "$base/progress" -Filter '*.ref' -File).Count -eq $goal.Cases.Count -or
                @(Get-ChildItem "$base/failures" -Filter '*.json' -File).Count) { return }
            Start-Sleep -Milliseconds 500
        }
    }
    'Run' {
        $runClock = [Diagnostics.Stopwatch]::StartNew()
        $before = Get-AcquisitionStatus
        $children = @(for ($i=0;$i -lt $goal.MaxWorkers;$i++) { Start-AcquisitionProcess 'Worker' })
        $exitCodes = [Collections.Generic.List[int]]::new()
        try {
            foreach ($child in $children) { $child.WaitForExit(); $exitCodes.Add($child.ExitCode) }
        } finally { foreach ($child in $children) { $child.Dispose() } }
        $status=Get-AcquisitionStatus
        $status | Add-Member -NotePropertyMembers @{
            RunWallSeconds=$runClock.Elapsed.TotalSeconds
            ObservationsPublishedDuringRun=$status.Observations-$before.Observations
            WorkerExitCodes=$exitCodes.ToArray()
        }
        $guard=Open-AcquisitionLease $leasePath $true
        try { Set-AcquisitionJson "$base/status.json" $status } finally { $guard.Dispose() }
        $status
        if ($status.FailedCases -or ($status.RemainingCases -and $exitCodes.Exists([Predicate[int]]{param($code) $code -ne 0}))) { exit 1 }
    }
}
