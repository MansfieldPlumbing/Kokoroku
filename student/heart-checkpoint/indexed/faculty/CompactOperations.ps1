#requires -Version 7.7
# Retain the learned INT8 coefficients without expanding the bank to FP32.
# The existing Get-Bearings and ordered residual arithmetic remain authoritative.
using namespace System.Linq.Expressions
class CompactOperation {
    [float]$Scale
    [sbyte[]]$Codes
    CompactOperation([float]$scale,[sbyte[]]$codes){$this.Scale=$scale;$this.Codes=$codes}
}
function Open-CompactOperations([string]$Path){
    $bank=[Collections.Generic.Dictionary[string,CompactOperation]]::new([StringComparer]::Ordinal)
    $rd=[IO.BinaryReader]::new([IO.File]::OpenRead($Path))
    try {
        while($rd.BaseStream.Position -lt $rd.BaseStream.Length){
            $key=$rd.ReadString();$scale=$rd.ReadSingle()
            if(![float]::IsFinite($scale) -or $scale -lt 0){throw "Invalid scale $key"}
            $raw=$rd.ReadBytes(512);if($raw.Length -ne 512 -or [Array]::IndexOf[byte]($raw,[byte]128) -ge 0){throw "Invalid vector $key"}
            $codes=[sbyte[]]::new(512);[Buffer]::BlockCopy($raw,0,$codes,0,512)
            $bank.Add($key,[CompactOperation]::new($scale,$codes))
        }
    }finally{$rd.Dispose()}
    return ,$bank
}
function New-CompactSumKernel {
    $y=[Expression]::Parameter([float[]],'output');$v=[Expression]::Parameter([sbyte[]],'codes')
    $s=[Expression]::Parameter([float],'scale');$m=[Expression]::Parameter([int],'stride');$i=[Expression]::Parameter([int],'index')
    $j=[Expression]::Variable([int],'channel');$stop=[Expression]::Label()
    $body=[Expression]::Block([ParameterExpression[]]@($j),[Expression[]]@(
        [Expression]::Assign($j,[Expression]::Constant(0)),
        [Expression]::Loop([Expression]::Block([Expression[]]@(
            [Expression]::IfThen([Expression]::GreaterThanOrEqual($j,[Expression]::Constant(512)),[Expression]::Break($stop)),
            [Expression]::AddAssign([Expression]::ArrayAccess($y,$i),[Expression]::Multiply([Expression]::Convert([Expression]::ArrayIndex($v,$j),[float]),$s)),
            [Expression]::AddAssign($i,$m),[Expression]::PostIncrementAssign($j)
        )),$stop)
    ))
    return [Expression]::Lambda([Action[float[],sbyte[],float,int,int]],$body,[ParameterExpression[]]@($y,$v,$s,$m,$i)).Compile()
}
$compactSumKernel=New-CompactSumKernel
function New-CompactField($bank,[string]$phones,$score,[ValidateRange(1,10)][int]$depth=10,$Bearings=$null){
    $keys=if($null -ne $Bearings){$Bearings}else{Get-Bearings $phones $score};$m=$keys.Count;$result=[float[]]::new(512*$m)
    for($t=0;$t -lt $m;$t++){
        if(!$bank.ContainsKey($keys[$t][0])){throw "unseen $($keys[$t][0])"}
        for($k=0;$k -lt $depth;$k++){
            $op=$bank[$keys[$t][$k]];if($null -eq $op){continue}
            $compactSumKernel.Invoke($result,$op.Codes,$op.Scale,$m,$t)
        }
    }
    return ,$result
}
