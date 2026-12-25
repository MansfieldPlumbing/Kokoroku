# Builds every kernel of the model that is not built yet: vector kernels once, matrix kernels by a list (name:input blocks:groups:halves:plane stride:taps...).
param([string]$Out,[string]$Specs='',[switch]$All,[string]$PscRoot=($env:PSC_ROOT ?? (Join-Path $PSScriptRoot '../../../../PSC')))
$ErrorActionPreference='Stop'; if(!$env:KOKOROKU_PSC){ $env:KOKOROKU_PSC="$PscRoot/PSC.ps1" }
. "$PSScriptRoot/../../../Invoke-HexagonDevelopment.ps1"; foreach($part in 'Kernels','Layouts','Norms','Matrix'){ . "$PscRoot/transfer/hexagon-kernels/$part.ps1" }     # the kernels are PSC's
$encoder=[HexagonEncoder]::Create($script:Hexagon); $none=[Collections.Generic.Dictionary[string,long]]::new()
function Write-Code([HexagonStep[]]$list,[string]$File){ $layout=[HexagonLayout]::Create($script:Hexagon,$list); $image=[byte[]]::new($layout.Size); [HexagonEncoder]::Encode($encoder,$list,$layout,0L,$none,$image,0); [IO.File]::WriteAllBytes("$Out/$File.packed.bin",$image); "$File $($image.Length)" }
function Write-Vector($steps,[string]$File){ try{ Write-Code ([HexagonPackets]::Group($script:Hexagon,[HexagonStep]::FromTables($script:Hexagon,[object[]]$steps),[HexagonPacketOptions]::Create(4,15,$true))) $File }catch{ "FAILED $File $($_.Exception.InnerException.Message)$($_.Exception.Message)" } }
if($All){
    foreach($n in 'Fill','BlankLines','BlankOdd','Zeros','MoveHalves','SplitPhases','JoinPhases','LinesIn','Pcm'){ Write-Vector ([LayoutKernels]::$n($n.ToLower())) $n.ToLower() }
    Write-Vector ([LayoutKernels]::StereoIn('soundin')) soundin; Write-Vector ([LayoutKernels]::FramesIn('framesin',4096,1024)) framesin; Write-Vector ([LayoutKernels]::FramesOut('framesout',4096,1024)) framesout; Write-Vector ([VectorKernels]::GeluScaled('geluscaled')) geluscaled
    foreach($n in 'BackNumbers','ShiftRecord','LinePeaks'){ Write-Vector ([NormKernels]::$n($n.ToLower())) $n.ToLower() }
    Write-Vector ([NormKernels]::NormNumbers('normnumbers',$false)) normnumbers; Write-Vector ([NormKernels]::NormNumbers('normagain',$true)) normagain; [IO.File]::WriteAllBytes("$Out/gelu.bin",[VectorKernels]::GeluScaledTable())
    Write-Vector ([LayoutKernels]::LinesOut('lineout',12)) lineout; foreach($n in 0,4,8){ Write-Vector ([LayoutKernels]::LinesOut("linesout$n",4,$n,$true)) "linesout$n" }; Write-Vector ([LayoutKernels]::LinesIn('linesdown',$true)) linesdown; Write-Vector ([LayoutKernels]::PhasesOut('soundout8',8)) soundout8; Write-Vector ([LayoutKernels]::PhasesOut('soundout4',4)) soundout4
    Write-Vector ([MatrixKernels]::JoinPlanes('join',$false)) join; Write-Vector ([MatrixKernels]::JoinPlanes('joinall',$false,$true)) joinall; Write-Vector ([MatrixKernels]::JoinPlanes('joinscale',$true)) joinscale; foreach($n in 'LiveWeights','LiveTables','ShareNumbers'){ Write-Vector ([MatrixKernels]::$n($n.ToLower())) $n.ToLower() }
    Write-Vector ([VectorKernels]::RealFft('rfft4096',4096,$true)) rfft4096; Write-Vector ([VectorKernels]::RealFft('irfft4096',4096,$false)) irfft4096
    [IO.File]::WriteAllBytes("$Out/rfft4096.tables.bin",[VectorKernels]::RealFftTable(4096,$true)); [IO.File]::WriteAllBytes("$Out/irfft4096.tables.bin",[VectorKernels]::RealFftTable(4096,$false)); [IO.File]::WriteAllBytes("$Out/sigmoid.bin",[VectorKernels]::SigmoidTable())
    foreach($n in 'LayerNorm','Transpose','ScaleAdd'){ Write-Vector ([VectorKernels]::$n($n.ToLower())) $n.ToLower() }
    foreach($n in 0..2){ Write-Vector ([VectorKernels]::SoftmaxDown("softmaxdown$n",$n)) "softmaxdown$n" }
    foreach($b in 2,3,6,12){ Write-Vector ([VectorKernels]::NormGlu("normglu$b",$b)) "normglu$b" }
    Write-Vector ([VectorKernels]::ScaleAdd('partadd',$true)) partadd; foreach($b in 2,3,6,12){ Write-Vector ([VectorKernels]::NormGlu("partglu$b",$b,$true)) "partglu$b" }
    foreach($b in 1,2,4,6,12,24){ Write-Vector ([NormKernels]::Moments("moments$b",$b)) "moments$b" }
}
if($Specs){ foreach($one in [IO.File]::ReadAllLines($Specs)){ if(!$one){ continue }; $f=$one.Split(':'); if([IO.File]::Exists("$Out/$($f[0]).packed.bin")){ continue }
    $taps=switch($f[5]){ 'image'{ [HexagonTap]::Image($f[6],$f[7],$f[8]) } 'line'{ [HexagonTap]::Line($f[6],$f[7],$f[8]) } }
    Write-Code ([HexagonMatrixBuilder]::Build($script:Hexagon,$f[0],([MatrixNumbers]::Kernel([HexagonStep].Assembly,$f[1],$f[2],$taps,$f[4],$f[3])))) $f[0] } }
