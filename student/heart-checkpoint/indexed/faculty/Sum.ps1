using namespace System.Linq.Expressions
function New-SumKernel {
 $y=[Expression]::Parameter([float[]],'output')
 $v=[Expression]::Parameter([float[]],'vector')
 $m=[Expression]::Parameter([int],'stride')
 $i=[Expression]::Parameter([int],'index')
 $j=[Expression]::Variable([int],'channel')
 $stop=[Expression]::Label()
 $body=[Expression]::Block([ParameterExpression[]]@($j),[Expression[]]@(
  [Expression]::Assign($j,[Expression]::Constant(0)),
  [Expression]::Loop([Expression]::Block([Expression[]]@(
   [Expression]::IfThen([Expression]::GreaterThanOrEqual($j,[Expression]::Constant(512)),[Expression]::Break($stop)),
   [Expression]::AddAssign([Expression]::ArrayAccess($y,$i),[Expression]::ArrayIndex($v,$j)),
   [Expression]::AddAssign($i,$m),
   [Expression]::PostIncrementAssign($j)
  )),$stop)
 ))
 [Expression]::Lambda([Action[float[],float[],int,int]],$body,[ParameterExpression[]]@($y,$v,$m,$i)).Compile()
}
$sumKernel=New-SumKernel
