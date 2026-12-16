using namespace System.Linq.Expressions
using namespace System.Collections.Generic
class HeartFastScore {
 [int[]]$D
 [float[]]$F
 [float[]]$N
}
# This kernel is specialized to the three choices pinned by HeartScore/1.
# Identical order of operations, including division before weighted residuals.
function New-HeartScoreKernel {
 $keys=EVar ([string[][]]) keys;$base=EVar ([Dictionary[string,double[]]]) base;$res=EVar $base.Type res;$out=EVar ([HeartFastScore]) out
 $i=EVar int i;$j=EVar int j;$k=EVar int k;$h=EVar int h;$m=EVar int m;$at=EVar int at;$total=EVar int total;$count=[Expression]::ArrayLength($keys)
 $a=EVar ([double[]]) a;$b=EVar ([double[]]) b;$v=EVar ([double[]]) v;$vv=EVar ([double[][]]) vv;$w=EVar double w;$p=EVar double p;$dur=[Expression]::Property($out,'D');$f=[Expression]::Property($out,'F');$n=[Expression]::Property($out,'N')
 $zero=EConst 0;$one=EConst 1;$try=$base.Type.GetMethod('TryGetValue');$av=EIdx $a $j;$bv=EIdx $b $j;$vj=EIdx $v $j;$ac=EIdx $a (EConst 17);$bc=EIdx $b (EConst 17)
 function Lookup($map,$slot,$dest){[Expression]::Call($map,$try,[Expression[]]@((EIdx (EIdx $keys $i) (EConst $slot)),$dest))}
 function Weight($den,$factor){ESet $w (EOp Divide (EOp Multiply (EConst ([double]$factor)) $bc) (EOp Add $bc (EConst ([double]$den))))}
 function AddContext($slot){[Expression]::IfThen((Lookup $base $slot $b),(EBlock @((Weight 2 0.9),(ELoop $j (EConst 17) @([Expression]::AddAssign($vj,(EOp Multiply $w (EOp Subtract (EOp Divide $bv $bc) (EOp Divide $av $ac)))))))))}
 $bad=[Expression]::Throw((ENew ([InvalidOperationException].GetConstructor([type[]]@([string]))) @((EConst 'Unobserved phone in Heart score'))))
 $scoreOne=ELoop $i $count @(
  [Expression]::IfThen([Expression]::Not((Lookup $base 0 $a)),$bad),
  (ESet $v ([Expression]::NewArrayBounds([double],[Expression[]]@((EConst 17))))),
  (ELoop $j (EConst 17) @((ESet $vj (EOp Divide $av $ac)))),(AddContext 1),(AddContext 2),
  [Expression]::IfThen((EOp AndAlso (Lookup $base 3 $b) (EOp GreaterThanOrEqual $bc (EConst 3.0))),(EBlock @((Weight 5 1),(ELoop $j (EConst 17) @((ESet $vj (EOp Add (EOp Multiply (EOp Subtract (EConst 1.0) $w) $vj) (EOp Divide (EOp Multiply $w $bv) $bc)))))))),
  [Expression]::IfThen((Lookup $res 5 $b),[Expression]::AddAssign((EIdx $v $zero),(EOp Divide (EIdx $b $zero) (EOp Add $bc (EConst 10.0))))),
  [Expression]::IfThen((Lookup $res 15 $b),(EBlock @((ESet $j $one), (ELoop $j (EConst 17) @([Expression]::IfThen((EOp GreaterThan $j $zero),[Expression]::AddAssign($vj,(EOp Divide $bv (EOp Add $bc (EConst 2.0)))))))))),
  (ESet (EIdx $dur $i) (ECast (EMath Max @([double],[double]) @((EConst 1.0),(EMath Round @([double]) @((EIdx $v $zero))))) int)),
  [Expression]::AddAssign($total,(EOp Multiply (EConst 2) (EIdx $dur $i))),(ESet (EIdx $vv $i) $v)
 )
 function Interp($offset){ECast (EOp Add (EOp Multiply (EOp Subtract (EConst 1.0) $w) (EIdx $v (EOp Add (EConst $offset) $k))) (EOp Multiply $w (EIdx $v (EOp Add (EConst $offset) $h)))) float}
 $render=ELoop $i $count @((ESet $v (EIdx $vv $i)),(ESet $m (EOp Multiply (EConst 2) (EIdx $dur $i))),
  (ELoop $j $m @(
    (ESet $p (EMath Max @([double],[double]) @((EConst 0.0),(EMath Min @([double],[double]) @((EConst 7.0),(EOp Subtract (EOp Divide (EOp Multiply (EConst 8.0) (EOp Add (ECast $j double) (EConst 0.5))) (ECast $m double)) (EConst 0.5))))))),
    (ESet $k (ECast (EMath Floor @([double]) @($p)) int)),(ESet $h (EMath Min @([int],[int]) @((EConst 7),(EOp Add $k $one)))),(ESet $w (EOp Subtract $p (ECast $k double))),
    (ESet (EIdx $f (EOp Add $at $j)) (Interp 1)),(ESet (EIdx $n (EOp Add $at $j)) (Interp 9))
  )),[Expression]::AddAssign($at,$m))
 $body=[Expression]::Block([ParameterExpression[]]@($i,$j,$k,$h,$m,$at,$total,$a,$b,$v,$vv,$w,$p),[Expression[]]@(
  (ESet $dur ([Expression]::NewArrayBounds([int],[Expression[]]@($count)))),(ESet $vv ([Expression]::NewArrayBounds([double[]],[Expression[]]@($count)))),(ESet $total $zero),$scoreOne,
  (ESet $f ([Expression]::NewArrayBounds([float],[Expression[]]@($total)))),(ESet $n ([Expression]::NewArrayBounds([float],[Expression[]]@($total)))),(ESet $at $zero),$render,[Expression]::Empty()
 ))
 [Expression]::Lambda([Action[string[][],Dictionary[string,double[]],Dictionary[string,double[]],HeartFastScore]],$body,[ParameterExpression[]]@($keys,$base,$res,$out)).Compile()
}
function Invoke-FastHeartScore($retained,[string]$Phones){
 $row=[ScoreRow]::new(('^'+$Phones+'$'),$null,$null,$null);$out=[HeartFastScore]::new();$heartScoreKernel.Invoke($row.Keys,$retained.Model.Base,$retained.Model.Residual,$out);return $out
}
