#requires -Version 7.4
<#
.SYNOPSIS
Gets the pinned Pwsh sources the app and the phone need: the app host (pwshUpstream) and the PowerShell ADB client (pwshAdb).
#>

$script:Root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))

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

Export-ModuleMember -Function Get-KokoroPwshSource, Get-KokoroAdbClient
