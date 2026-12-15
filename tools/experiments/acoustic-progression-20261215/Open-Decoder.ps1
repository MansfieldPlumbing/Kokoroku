$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath("$PSScriptRoot/../../..")
$lab="$repo/build/progression"
$render=(Get-Item "$repo/build/syllabus-20261126T211848/syllabus/*/Kokoro.OfflineRender.dll").FullName
$driverPath=(Get-Item "$repo/build/phonemizer/english/driver/5DF96F16*-library-dll/*.dll").FullName
function Assert-Artifact($path,$pin){if((Get-FileHash -LiteralPath $path).Hash -cne $pin){throw "Unexpected bytes $path"}}
Assert-Artifact $render 'B7E8E8F8B770650BF4C5E091206FC434504FD75E1978FCF0FE536B69F6B53097'
Assert-Artifact $driverPath '0E42E746E5B076874CFD2BB1D79DC1BE694633901B39D12C8D393B46AFA6781B'
$pronounce=[Reflection.Assembly]::LoadFrom($driverPath).GetType('CoreDriver').GetMethod('Run').CreateDelegate([Func[string,object]])
. "$repo/tools/Invoke-KokoroPrecomputedDecoder.ps1" -Mode Library -CompiledAssembly $render -Threads 8 -VectorLstmProjection -VectorLstmRecurrence -AlbertFusedFfn -AlbertWideAttention -AlbertParallelGelu
