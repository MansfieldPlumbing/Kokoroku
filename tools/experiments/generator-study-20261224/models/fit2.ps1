# Study only: does a combine joined to the next stage's fill fit PSC's scheduler and 32 vector registers? Builds no generator.
param([string]$Case,[int]$Tries=1500,[int]$Max=24,[int]$Pairs=64)
$ErrorActionPreference='Stop'; [Diagnostics.Process]::GetCurrentProcess().PriorityClass='BelowNormal'
$path='C:/Dev/Kokoroku-Heart-release-assets/hexagon-sound/PacketIssue.dll'
if((Get-FileHash $path).Hash -cne 'D52026D08467D5762CE403D135C2FF0BC00763BD96B79F5374C5693E5DDCD83D'){ throw 'other dll' }
$L=[Reflection.Assembly]::LoadFrom($path); $F=$L.GetType('IssueForm');$O=$L.GetType('IssueOperation');$I=$L.GetType('PacketIssue');$R=$L.GetType('IssueReplay')
$forms=@{ load=$F::Create('load',3,[int[]]@(17,18,20,24)); loadJoined=$F::Create('load.tmp',3,[int[]]@(16)); store=$F::Create('store',1,[int[]]@(33,34,36,40))
  multiply=$F::Create('multiply',12,[int[]]@(3)); multiplyOne=$F::Create('multiply.one',12,[int[]]@(1,2)); shift=$F::Create('shift',15,[int[]]@(4)); alu=$F::Create('alu',15,[int[]]@(1,2,4,8)); permute=$F::Create('permute',15,[int[]]@(8)) }
foreach($n in 'load','loadJoined','store'){ $forms[$n].Memory=$true }
$parts=$Case.Split('-'); $kind=$parts[0]; $mirror=$parts -contains 'mirror'; $keep=$parts -contains 'perm'
$sh=if($keep){'permute'}else{'alu'}
$pre=switch($kind){
 'fill' { @('x|load|x||0','vxor|alu|a|x bias|') }
 'conv' { @('hi|load|hi||0','lo|load|lo||4','G0|load|G||6',"vshuffo-b|$sh|sv|hi lo|",'vxor|alu|cv|sv bias|','vadd-h-sat|alu|a|cv G|') }
 'resid' { @('hi|load|hi||0','lo|load|lo||4','G0|load|G||6',"vshuffo-b|$sh|sv|hi lo|",'vxor|alu|cv|sv bias|','vadd-h-sat|alu|v|cv G|','T0|load|T||7','vmpy-h-rnd-sat|multiplyOne|ov|v T|','res|load|rs||8','vxor|alu|ra|rs bias|','vadd-h-sat|alu|a|ra ov|','vxor|alu|rb|a bias|','keep|store||rb|11') } }
$kernel=$pre+@('S0|load|S||5','M0|load|M||3','K0|load|K0||1','K1|load|K1||2',
 'vshuffe-h|alu|b|a|same','vmpyo-w-h-rnd|multiply|p0|K0 b|','vmpyo-w-h-rnd|multiply|p1|K1 a|','vadd-w|alu|q0|p0 M|','vadd-w|alu|q1|p1 M|',
 'phase-pack|shift|f|q1 q0|','vabs-h-sat|alu|g|f|','vsub-h|alu|g3|g one|','vadd-h|alu|u|g3|same','vmpy-h-rnd-sat|multiplyOne|z|u|same',
 'vmpy-h-rnd-sat|multiplyOne|s4|h4 z|','vadd-h|alu|t4|s4 h3|','vmpy-h-rnd-sat|multiplyOne|s3|t4 z|','vadd-h|alu|t3|s3 h2|','vmpy-h-rnd-sat|multiplyOne|s2|t3 z|','vadd-h|alu|t2|s2 h1|',
 'vmpy-h-rnd-sat|multiplyOne|s1|t2 z|','vadd-h|alu|t1|s1 h0|','vmpy-h-rnd-sat|multiplyOne|s0|t1 u|','vadd-h-sat|alu|c0|s0 one|','vmpy-ww-h-h|multiply|w0 w1|c0 turn|pair',
 'vasr-w-acc|shift|o0|q0 w0|acc','vasr-w-acc|shift|o1|q1 w1|acc','vmpye-w-uh|multiply|m0|o0 S|','vmpyo-acc-w-h-rnd-sat-shift|multiply|n0|m0 o0 S|acc',
 'vmpye-w-uh|multiply|m1|o1 S|','vmpyo-acc-w-h-rnd-sat-shift|multiply|n1|m1 o1 S|acc','vsat-h-w|alu|r|n1 n0|','vadd-h-sat|alu|r1|r round|','vand|alu|y1|r1 mask|','vxor|alu|y|y1 bias|','out|store||y|9')
if($mirror){ $kernel+='guard|store||y|10' }
if($kind -in 'cconv','cresid'){ $reg=$parts -contains 'reg'
 $kernel=@('hi|load|hi||0','lo|load|lo||4')+$(if($reg){@()}else{@('G0|load|G||6')})+@("vshuffo-b|$sh|sv|hi lo|",'vxor|alu|cv|sv bias|','vadd-h-sat|alu|v|cv G|')
 if($kind -eq 'cresid'){ $kernel+=$(if($reg){@()}else{@('T0|load|T||7')})+@('vmpy-h-rnd-sat|multiplyOne|ov|v T|','res|load|rs||8','vxor|alu|ra|rs bias|','vadd-h-sat|alu|a|ra ov|','vxor|alu|rb|a bias|','keep|store||rb|11') }
 else { $kernel+=@('vxor|alu|rb|v bias|','keep|store||rb|11') } }
if($kind -in 'front','noise'){ $kernel=@('a1|load|a1||0','a2|load|a2||1','b1|load|b1||2','b2|load|b2||3','lo|load|l3||4','vshuffo-b|alu|sa|a1 a2|','vshuffo-b|alu|sb|b1 b2|','vxor|alu|xa|sa bias|','vxor|alu|xb|sb bias|','vasr-hv|shift|c|l3 G|','vadd-h-sat|alu|v|xa xb|','vadd-h-sat|alu|w|v c|')
 if($kind -eq 'noise'){ $kernel+='vmpy-h-rnd-sat|multiplyOne|o|w T|','vxor|alu|y|o bias|' } else { $kernel+='vxor|alu|y|w bias|' }; $kernel+='out|store||y|9' }
$constants='bias','one','h0','h1','h2','h3','h4','turn','mask','round'
if($kind -in 'cconv','cresid'){ $constants=@('bias')+$(if($reg){'G';if($kind -eq 'cresid'){'T'}}) }
if($kind -in 'front','noise'){ $constants=@('bias','G')+$(if($kind -eq 'noise'){'T'}) }
$ids=[Collections.Generic.Dictionary[string,int]]::new([StringComparer]::Ordinal); foreach($n in $constants){ $ids.Add($n,$ids.Count) }
$ops=[Array]::CreateInstance($O,$kernel.Count)
for($n=0;$n -lt $kernel.Count;$n++){ $p=$kernel[$n].Split('|'); $op=$O::new(); $op.Name=$p[0]; $op.Form=$forms[$p[1]]
 $w=@($p[2].Split(' ',[StringSplitOptions]::RemoveEmptyEntries)); foreach($x in $w){ $ids.Add($x,$ids.Count) }
 $op.Writes=[int[]]@($w|%{$ids[$_]}); $op.Reads=[int[]]@($p[3].Split(' ',[StringSplitOptions]::RemoveEmptyEntries)|%{$ids[$_]}); $op.Gaps=[int[]]::new($op.Reads.Length)
 if($p[1] -in 'multiply','multiplyOne','shift'){ [Array]::Fill($op.Gaps,1) }
 if($p[4] -eq 'pair'){ $op.Pair=$true } elseif($p[4] -eq 'acc'){ $op.Accumulate=0; $op.Gaps[0]=0 } elseif($p[1] -in 'load','store'){ $op.Stream=[int]$p[4]; $op.Store=$p[1] -eq 'store'; if(-not $op.Store){ $op.Joined=$forms.loadJoined } }
 $ops.SetValue($op,$n) }
$fixed=[int[]]::new($ids.Count); [Array]::Fill($fixed,-1); for($n=0;$n -lt $constants.Count;$n++){ $fixed[$n]=$n }
$t=[Diagnostics.Stopwatch]::StartNew(); $sc=$I::Pipeline($ops,$ids.Count,4,32,$fixed,$Tries,$Max)
if($null -eq $sc){ "$Case : no schedule up to $Max packets, $([int]$t.Elapsed.TotalSeconds) s"; return }
$pr=$I::Expand($ops,$sc,$Pairs,4); $c=$R::Check($ops,$ids.Count,$fixed,$pr,$Pairs,4,32)
"$Case : ops $($kernel.Count) interval $($sc.Interval) unroll $($sc.Unroll) packets/$Pairs pairs $($c.Packets) = $([math]::Round($c.Packets/$Pairs,2)) a pair; check: $(($c.PSObject.Properties|%{"$($_.Name)=$($_.Value)"}) -join ' '); $([int]$t.Elapsed.TotalSeconds) s"
