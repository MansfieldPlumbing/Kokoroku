# The commit a checkout is at, and whether its files are that commit's, with none changed or added.
function Get-KokoroSourceState {
    param([Parameter(Mandatory)][string]$Root)
    $commit = [string](& git -C $Root rev-parse HEAD); if ($LASTEXITCODE -or $commit -cnotmatch '^[0-9a-f]{40}$') { throw "$Root is not a git checkout." }
    $changed = @(& git -C $Root status --porcelain); if ($LASTEXITCODE) { throw 'git status failed.' }
    [ordered]@{ Commit = $commit; Clean = $changed.Count -eq 0 }
}
