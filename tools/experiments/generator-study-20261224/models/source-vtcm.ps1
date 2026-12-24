$ErrorActionPreference='Stop'; Set-Location C:/Dev/Kokoroku-generator-speed
. ./Invoke-HexagonDevelopment.ps1; . ./src/jobs/Kokoro.HarmonicStft16Run.ps1; . ./src/jobs/Kokoro.HarmonicSource16Run.ps1
foreach($c in 16,32,64,96,128){ try{ $l=Get-KokoroHarmonicSource16Layout -Frames 169561 -BatchTiles 16 -ChunkTiles $c; "chunk $c tiles: $($l.VtcmBytes) bytes"; if($c -eq 16){ $l.Regions.GetEnumerator() | % { "  $($_.Key) $($_.Value.Offset) $($_.Value.Bytes)" } } }catch{ "chunk ${c}: $_" } }
