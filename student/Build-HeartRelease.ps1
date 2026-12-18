#requires -Version 7.7
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string] $AssetDirectory,
    [Parameter(Mandatory)][string] $Compiler,
    [Parameter(Mandatory)][string] $OutputDirectory
)
$ErrorActionPreference = 'Stop'
$manifest = Import-PowerShellDataFile -LiteralPath "$PSScriptRoot/percepts/Heart.psd1"
$release = $manifest.Release
$assets = (Resolve-Path -LiteralPath $AssetDirectory).Path
$compilerPath = (Resolve-Path -LiteralPath $Compiler).Path
$output = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory)
$pwsh = Join-Path $PSHOME 'pwsh.exe'
if (!$IsWindows -or [Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture -ne 'X64' -or
    $PSVersionTable.PSVersion.ToString() -cne $release.PowerShellVersion) {
    throw 'Use the pinned Windows x64 PowerShell build described in Heart.psd1.'
}

function Assert-ReleaseHash([string] $Path, [string] $Expected) {
    $identity = Get-FileHash -LiteralPath $Path -Algorithm SHA256
    if ($identity.Hash -cne $Expected) {
        throw "SHA-256 mismatch for ${Path}. Expected $Expected, found $($identity.Hash)."
    }
    $identity
}

$archive = Join-Path $assets $release.Archive
$checkpoint = Join-Path $assets $release.Checkpoint
Assert-ReleaseHash $pwsh $release.PowerShellSHA256 | Out-Null
Assert-ReleaseHash $compilerPath $release.PSCSHA256 | Out-Null
Assert-ReleaseHash $archive $manifest.SourceArchiveSHA256 | Out-Null
Assert-ReleaseHash $checkpoint $manifest.Generator.SHA256 | Out-Null

$null = New-Item -ItemType Directory -Path $output -ErrorAction Stop
$handoff = Join-Path $output 'handoff'
$baseline = Join-Path $output 'baseline'
Expand-Archive -LiteralPath $archive -DestinationPath $handoff
$restore = @(Get-ChildItem -LiteralPath $handoff -Recurse -File -Filter Restore-Handoff.ps1)
if ($restore.Count -ne 1) { throw 'Expected one restore script in the pinned handoff.' }
& $restore[0].FullName -Destination $baseline

$student = Join-Path $output 'StudentProsody.dll'
& "$PSScriptRoot/Build-StudentAcousticField.ps1" -Compiler $compilerPath -RuntimeDirectory "$output/sts" -OutputPath $student
$inputs = @{ Baseline = $baseline; StudentAssembly = $student }
& "$PSScriptRoot/percepts/Build-HeartPercepts.ps1" @inputs -CheckpointPath $checkpoint -OutputDirectory "$output/windows"
& "$PSScriptRoot/percepts/Build-HeartPercepts.ps1" @inputs -FrontendOnly -Compress -OutputDirectory "$output/android-frontend"
& "$PSScriptRoot/Export-HeartConsole.ps1" -Directory "$output/windows"

$identities = foreach ($relativePath in $release.Outputs.Keys) {
    Assert-ReleaseHash (Join-Path $output $relativePath) $release.Outputs[$relativePath]
}
$identities | Export-Csv -LiteralPath "$output/outputs.csv"
foreach ($platform in 'windows', 'android-frontend') {
    & $pwsh -NoProfile -File "$PSScriptRoot/Test-StudentAcousticField.ps1" -Baseline $baseline -PackagePath "$output/$platform/Kokoroku.dll" |
        Tee-Object -FilePath "$output/$platform-parity.log"
    if ($LASTEXITCODE) { throw "$platform parity failed." }
}
$identities
