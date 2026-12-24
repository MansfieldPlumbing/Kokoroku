param([string]$Class='StudentMatch',[string]$Out='build/match/StudentMatch.dll')
$ErrorActionPreference='Stop'; [Diagnostics.Process]::GetCurrentProcess().PriorityClass='BelowNormal'
$t=$null;$e=$null; $all=[Management.Automation.Language.Parser]::ParseFile("$PWD/Kokoroku.ps1",[ref]$t,[ref]$e); if($e.Count){$e|%{"$($_.Extent.StartLineNumber): $($_.Message)"}; exit 1}
$c=$all.Find({param($a) $a -is [Management.Automation.Language.TypeDefinitionAst] -and $a.Name -ceq $Class},$true); $text=$c.Extent.Text; if($Class -ceq 'StudentCurves'){$text+="`n"+$all.Find({param($a) $a -is [Management.Automation.Language.TypeDefinitionAst] -and $a.Name -ceq 'StudentSpoken'},$true).Extent.Text}
$ast=[Management.Automation.Language.Parser]::ParseInput($text,[ref]$t,[ref]$e); if([IO.File]::Exists("$PWD/$Out")){[IO.File]::Delete("$PWD/$Out")}
$sw=[Diagnostics.Stopwatch]::StartNew(); & C:/Dev/PSC/PSC.ps1 -SourceAst $ast -ClassName $Class -DeclarationsOnly -OutputPath "$PWD/$Out" -Deterministic; "compiled in $($sw.Elapsed.TotalSeconds) s"; (Get-FileHash "$PWD/$Out").Hash
