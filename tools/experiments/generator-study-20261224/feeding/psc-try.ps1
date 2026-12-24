$ErrorActionPreference='Stop'; $e=$null;$t=$null; $ast=[Management.Automation.Language.Parser]::ParseFile('C:/Dev/Kokoroku-generator-live-state/src/runspace/Kokoro.LiveInput.ps1',[ref]$t,[ref]$e)
$null=New-Item -ItemType Directory -Force C:/Dev/tmp/live-generator-check/psc-9102c31; $w=[Diagnostics.Stopwatch]::StartNew()
$null=& C:/Dev/tmp/psc-main/PSC.ps1 -SourceAst $ast -ClassName KokoroLiveInput -DeclarationsOnly -OutputPath C:/Dev/tmp/live-generator-check/psc-9102c31/KokoroLiveInput.dll -Deterministic
"$([int]$w.Elapsed.TotalSeconds) s"; (Get-FileHash C:/Dev/tmp/live-generator-check/psc-9102c31/KokoroLiveInput.dll).Hash; (Get-Item C:/Dev/tmp/live-generator-check/psc-9102c31/KokoroLiveInput.dll).Length
