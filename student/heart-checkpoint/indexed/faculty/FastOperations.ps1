# PowerShell-authored expression kernels; no external compiled source.
using namespace System.Linq.Expressions
using namespace System.Collections.Generic
# key = category (0..9), phase, first code unit, second code unit or signed bin.
function Open-IndexedOperations($bank) {
 $map=[Dictionary[long,CompactOperation]]::new()
 foreach($entry in $bank.GetEnumerator()) {
  $k=$entry.Key;$kind='PTLRNFABCD'.IndexOf($k[0]);$phase=[int]$k[1]-48
  if($kind -lt 0 -or $phase -notin 0,1){throw "Unexpected operation key $k"}
  $a=0;$b=0
  if($kind -in 4,5){$v=$k.Substring(2);$a=if($v -ceq '-0'){65535}else{([int]$v+32768)};if($a -lt 0 -or $a -ge 65535 -and $v -cne '-0'){throw 'Bin outside index range'}}
  else{$a=[int]$k[2];if($kind -in 1,6,7){$b=[int]$k[3]-48}elseif($kind -in 8,9){$b=[int]$k[3]}}
  $id=([long]($kind*2+$phase) -shl 32) -bor ([long]$a -shl 16) -bor [long]$b
  $map.Add($id,$entry.Value)
 }
 return ,$map
}
# Compact builders for the expression tree. All loops and arithmetic execute in the delegate.
function ENew($ctor,[Expression[]]$args2){[Expression].GetMethod('New',[type[]]@([Reflection.ConstructorInfo],[Expression[]])).Invoke($null,[object[]]@($ctor,(,$args2)[0]))}
function EConst($v){[Expression]::Constant($v)}
function EVar([type]$t,[string]$n){[Expression]::Variable($t,$n)}
function ESet($a,$b){[Expression]::Assign($a,$b)}
function EIdx($a,$b){[Expression]::ArrayAccess($a,$b)}
function EOp([string]$op,$a,$b){[Expression]::MakeBinary([ExpressionType]::$op,$a,$b)}
function ECast($a,[type]$t){[Expression]::Convert($a,$t)}
function EBlock([Expression[]]$v){[Expression]::Block($v)}
function ELoop($i,$bound,[Expression[]]$body){$stop=[Expression]::Label(); EBlock @((ESet $i (EConst 0)),[Expression]::Loop((EBlock (@([Expression]::IfThen((EOp GreaterThanOrEqual $i $bound),[Expression]::Break($stop)))+$body+@([Expression]::PostIncrementAssign($i)))),$stop))}
function EMath([string]$name,[type[]]$types,[Expression[]]$args2){[Expression]::Call([math].GetMethod($name,$types),$args2)}
function New-IndexedFieldKernel([switch]$PackCroutons) {
 $s=EVar ([char[]]) s;$d=EVar ([int[]]) d;$f=EVar ([float[]]) f;$n=EVar ([float[]]) n;$bank=EVar ([Dictionary[long,CompactOperation]]) bank;$coverage=EVar ([Dictionary[long,CompactOperation]]) coverage
 $chosen=EVar $bank.Type chosen;$missing=EVar ([List[string]]) missing
 $m=EVar int m;$i=EVar int i;$j=EVar int j;$t=EVar int t;$c=EVar int c;$len=EVar int len;$p=EVar int p;$l=EVar int l;$r=EVar int r;$a=EVar int a;$b=EVar int b;$phase=EVar int phase;$pos=EVar int pos;$eb=EVar int eb;$fb=EVar int fb;$round=EVar double round;$op=EVar ([CompactOperation]) op;$out=EVar $(if($PackCroutons){[byte[]]}else{[float[]]}) out;$row=EVar ([float[]]) row;$labels=EVar ([int[]]) labels
 $scales=EVar ([double[]]) scales;$ratio=EVar double ratio;$qv=EVar int qv;$at=EVar int at
 $count=[Expression]::ArrayLength($s);$zero=EConst 0;$one=EConst 1;$hash=EConst 35;$four=EConst 4
 function CharAt($index){ECast (EIdx $s $index) int}
 function Key($kind,$x,$y){EOp Or (EOp LeftShift (ECast (EOp Add (EConst ($kind*2)) $phase) long) (EConst 32)) (EOp Or (EOp LeftShift (ECast $x long) (EConst 16)) (ECast $y long))}
 function Bin($value,$div,$dst){ EBlock @((ESet $round (EMath Round @([double]) @((EOp Divide (ECast $value double) (EConst ([double]$div)))))),(ESet $dst ([Expression]::Condition((EOp AndAlso (EOp Equal $round (EConst 0.0)) (EOp LessThan ([Expression]::Call([BitConverter].GetMethod('DoubleToInt64Bits',[type[]]@([double])),[Expression[]]@($round))) (EConst ([long]0)))),(EConst 65535),(EOp Add (ECast $round int) (EConst 32768))))) )}
 $try=$bank.Type.GetMethod('TryGetValue');$contains=$bank.Type.GetMethod('ContainsKey')
 function Accum($key){$get=[Expression]::Call($chosen,$try,[Expression[]]@($key,$op));$codes=[Expression]::Property($op,'Codes');$scale=[Expression]::Property($op,'Scale');$add=[Expression]::AddAssign((EIdx $row $c),(EOp Multiply (ECast (EIdx $codes $c) float) $scale));[Expression]::IfThen($get,(ELoop $c (EConst 512) @($add)))}
 $baseKey=Key 0 $p $zero
 $throw=[Expression]::Throw((ENew ([InvalidOperationException].GetConstructor([type[]]@([string]))) @((EConst 'Unseen primary operation in coverage bank'))))
 $primaryCheck=[Expression]::IfThen([Expression]::Not([Expression]::Call($chosen,$contains,[Expression[]]@($baseKey))),$throw)
 $buildLabels=ELoop $i $count @((ESet $len (EOp Multiply (EIdx $d $i) (EConst 2))),(ESet $p (CharAt $i)),(ELoop $j $len @((ESet (EIdx $labels $t) $p),[Expression]::PostIncrementAssign($t))))
 # Every token has both phases. Check primary bank once per token, then choose a whole bank.
 $missingKey=EVar string missingKey
 $missingCtor=[string].GetConstructor([type[]]@([char],[int]))
 $concat=[string].GetMethod('Concat',[type[]]@([string],[string]))
 $missingLoop=ELoop $i $count @((ESet $p (CharAt $i)),(ELoop $phase (EConst 2) @([Expression]::IfThen([Expression]::Not([Expression]::Call($bank,$contains,[Expression[]]@($baseKey))),(EBlock @((ESet $missingKey ([Expression]::Call($concat,[Expression[]]@([Expression]::Condition((EOp Equal $phase $zero),(EConst 'P0'),(EConst 'P1')),(ENew $missingCtor @((ECast $p char),$one)))))),[Expression]::IfThen([Expression]::Not([Expression]::Call($missing,[List[string]].GetMethod('Contains'),[Expression[]]@($missingKey))),[Expression]::Call($missing,[List[string]].GetMethod('Add'),[Expression[]]@($missingKey))),(ESet $chosen $coverage)))))))
 $clear=[Expression]::Call([Array].GetMethod('Clear',[type[]]@([Array])),[Expression[]]@((ECast $row ([Array]))))
 # The two realizations share the same indexed row arithmetic. The packed path
 # never creates the channel-major FP32 field. Rounding follows the pinned repository kernel.
 if($PackCroutons){
  $alloc=EBlock @((ESet $out ([Expression]::NewArrayBounds([byte],[Expression[]]@((EOp Multiply (EOp RightShift (EOp Add $m (EConst 31)) (EConst 5)) (EConst 32768)))))),
    (ELoop $c (EOp RightShift ([Expression]::ArrayLength($out)) $one) @((ESet (EIdx $out (EOp Add (EOp LeftShift $c $one) $one)) (EConst ([byte]128))))))
  $tile=EOp RightShift $t (EConst 5);$block=EOp RightShift $c (EConst 5);$pair=EOp RightShift (EOp And $t (EConst 31)) $one
  $index=EOp Add (EOp Add (EOp Add (EOp Multiply (EOp Add (EOp Multiply $tile (EConst 16)) $block) (EConst 1024)) (EOp Multiply (EConst 64) $pair)) (EOp Multiply (EConst 2) (EOp And $c (EConst 31)))) (EOp And $t $one)
  $rangeError=[Expression]::Throw((ENew ([InvalidOperationException].GetConstructor([type[]]@([string]))) @((EConst 'Generator input exceeds calibrated range or is nonfinite'))))
  $finite=[Expression]::Call([double].GetMethod('IsFinite',[type[]]@([double])),[Expression[]]@($ratio))
  $emit=ELoop $c (EConst 512) @(
   (ESet $ratio (EOp Divide (ECast (EIdx $row $c) double) (EIdx $scales $c))),
   [Expression]::IfThen((EOp OrElse ([Expression]::Not($finite)) (EOp GreaterThanOrEqual (EMath Abs @([double]) @($ratio)) (EConst 32767.5))),$rangeError),
   (ESet $qv (EOp Add (ECast (EMath Round @([double]) @($ratio)) int) (EConst 32768))),(ESet $at (EOp LeftShift $index $one)),
   (ESet (EIdx $out $at) (ECast (EOp And $qv (EConst 255)) byte)),(ESet (EIdx $out (EOp Add $at $one)) (ECast (EOp RightShift $qv (EConst 8)) byte))
  )
 }else{
  $alloc=ESet $out ([Expression]::NewArrayBounds([float],[Expression[]]@((EOp Multiply (EConst 512) $m))))
  $emit=ELoop $c (EConst 512) @((ESet (EIdx $out (EOp Add (EOp Multiply $c $m) $t)) (EIdx $row $c)))
 }
 $tick=ELoop $j $len @(
  (ESet $phase (EOp And $t $one)),(ESet $pos (ECast (EMath Floor @([double]) @((EOp Divide (EOp Multiply (EConst 3.0) (EOp Add (ECast $j double) (EConst 0.5))) (ECast $len double)))) int)),
  (ESet $a ([Expression]::Condition((EOp GreaterThanOrEqual $t $four),(EIdx $labels (EOp Subtract $t $four)),$hash))),
  (ESet $b ([Expression]::Condition((EOp LessThan (EOp Add $t $four) $m),(EIdx $labels (EOp Add $t $four)),$hash))),
  (Bin (EIdx $n $t) 2 $eb),(Bin (EIdx $f $t) 40 $fb),$primaryCheck,$clear,
  (Accum $baseKey),(Accum (Key 1 $p $pos)),(Accum (Key 2 $a $zero)),(Accum (Key 3 $b $zero)),(Accum (Key 4 $eb $zero)),(Accum (Key 5 $fb $zero)),
  (Accum (Key 6 $l (EMath Min @([int],[int]) @((EConst 3),(EOp RightShift $j $one))))),(Accum (Key 7 $r (EMath Min @([int],[int]) @((EConst 3),(EOp RightShift (EOp Subtract (EOp Subtract $len $one) $j) $one))))),
  (Accum (Key 8 $l $p)),(Accum (Key 9 $p $r)),
  $emit,[Expression]::PostIncrementAssign($t)
 )
 $body=[Expression]::Block([ParameterExpression[]]@($chosen,$missingKey,$m,$i,$j,$t,$c,$len,$p,$l,$r,$a,$b,$phase,$pos,$eb,$fb,$round,$op,$out,$row,$labels,$ratio,$qv,$at),[Expression[]]@(
  (ESet $m ([Expression]::ArrayLength($f))),(ESet $labels ([Expression]::NewArrayBounds([int],[Expression[]]@($m)))),(ESet $t $zero),$buildLabels,
  (ESet $chosen $bank),$missingLoop,$alloc,(ESet $row ([Expression]::NewArrayBounds([float],[Expression[]]@((EConst 512))))),(ESet $t $zero),
  (ELoop $i $count @((ESet $len (EOp Multiply (EIdx $d $i) (EConst 2))),(ESet $p (CharAt $i)),(ESet $l ([Expression]::Condition((EOp GreaterThan $i $zero),(CharAt (EOp Subtract $i $one)),$hash))),(ESet $r ([Expression]::Condition((EOp LessThan (EOp Add $i $one) $count),(CharAt (EOp Add $i $one)),$hash))),$tick)), $out
 ))
 if($PackCroutons){
  [Expression]::Lambda([Func[char[],int[],float[],float[],Dictionary[long,CompactOperation],Dictionary[long,CompactOperation],List[string],double[],byte[]]],$body,[ParameterExpression[]]@($s,$d,$f,$n,$bank,$coverage,$missing,$scales)).Compile()
 }else{
  [Expression]::Lambda([Func[char[],int[],float[],float[],Dictionary[long,CompactOperation],Dictionary[long,CompactOperation],List[string],float[]]],$body,[ParameterExpression[]]@($s,$d,$f,$n,$bank,$coverage,$missing)).Compile()
 }
}
