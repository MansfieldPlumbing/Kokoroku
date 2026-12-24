#requires -Version 7.4
<#
.SYNOPSIS
Gets the pinned sources Kokoroku builds with: the app host (pwshUpstream) and the PowerShell ADB client (pwshAdb), both from
Subsystem (formerly Pwsh), and the PSC compiler.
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
        Expand-Archive -LiteralPath $archivePath -DestinationPath (Split-Path $sourceRoot)
        # Pwsh is now Subsystem. GitHub still serves the archive by the old name, but names the folder inside it by the new one.
        $renamed = Join-Path (Split-Path $sourceRoot) "Subsystem-$($source.commit)"
        if (-not (Test-Path -LiteralPath $sourceRoot) -and (Test-Path -LiteralPath $renamed)) { Move-Item -LiteralPath $renamed -Destination $sourceRoot }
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

# The PSC that Kokoroku compiles with: the one file PSC.ps1 at a pinned commit, checked by length and SHA-256. A PSC checkout
# beside this one is used when its PSC.ps1 is that file; otherwise the file is fetched once into build/upstream. 5e24e6f is PSC
# main before its settings contract (PR 64). Move the pin on purpose only, all three values together, after compiling the
# kernels in Kokoroku.psd1 with the new one (student/Build-StudentAcousticField.ps1) and comparing their bytes.
$script:KokorokuPsc = [ordered]@{ Commit = '5e24e6fc5e5bcef4ab75374af3f7a6546d257b2c'; Bytes = 4102865
    SHA256 = 'A0A574284794912CD2F32406DB94966C3C12AEA3BC56E480261CB70A449EEABB' }
function Get-KokoroPsc {
    $pin = $script:KokorokuPsc
    $beside = [IO.Path]::GetFullPath((Join-Path $script:Root '../PSC/PSC.ps1'))
    $cached = Join-Path $script:Root "build/upstream/PSC-$($pin.Commit)/PSC.ps1"
    foreach ($path in $beside, $cached) {
        if ((Test-Path -LiteralPath $path) -and (Get-Item -LiteralPath $path).Length -eq $pin.Bytes -and
            (Get-FileHash -LiteralPath $path).Hash -ceq $pin.SHA256) { return $path }
    }
    $client = [Net.Http.HttpClient]::new()
    try { $bytes = $client.GetByteArrayAsync("https://raw.githubusercontent.com/MansfieldPlumbing/PSC/$($pin.Commit)/PSC.ps1").GetAwaiter().GetResult() }
    finally { $client.Dispose() }
    if ($bytes.Length -ne $pin.Bytes -or [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)) -cne $pin.SHA256) {
        throw "PSC at $($pin.Commit) does not match its pinned length and SHA-256."
    }
    [void][IO.Directory]::CreateDirectory((Split-Path $cached)); [IO.File]::WriteAllBytes($cached, $bytes)
    $cached
}

Export-ModuleMember -Function Get-KokoroPwshSource, Get-KokoroAdbClient, Get-KokoroPsc
