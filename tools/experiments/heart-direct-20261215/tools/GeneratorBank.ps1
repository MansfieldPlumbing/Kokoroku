# GeneratorBank/1: original FP32 tensors only, names and shape followed by raw little-endian bytes.
# Offline acquisition and runtime loading remain separate.
function Export-GeneratorBank([string]$CheckpointPath,[string]$ReaderModule,[string]$BankPath){
 $ErrorActionPreference='Stop'
 if((Get-FileHash -LiteralPath $CheckpointPath).Hash -cne '496DBA118D1A58F5F3DB2EFC88DBDC216E0483FC89FE6E47EE1F2C53F18AD1E4'){throw 'Source pin mismatch'}
 $torch=Import-Module $ReaderModule -PassThru
 $reader=$torch.Invoke({[pscustomobject]@{Read=$read;Bytes=$bytes}})[0]
 $ck=& $reader.Read $CheckpointPath
 $names=[string[]]@($ck.Tensors.Keys|Where-Object {$_.StartsWith('decoder.module.generator.',[StringComparison]::Ordinal)})
 [Array]::Sort($names,[StringComparer]::Ordinal)
 $wr=[IO.BinaryWriter]::new([IO.File]::Open($BankPath,'CreateNew'))
 $total=0L
 try{
 $wr.Write('GeneratorBank/1');$wr.Write((Get-FileHash -LiteralPath $CheckpointPath).Hash);$wr.Write($names.Length)
 foreach($name in $names){
  $t=$ck.Tensors[$name];if($t.DType -cne 'float32'){throw "Not FP32: $name"}
  $stride=1L;for($j=$t.Shape.Length-1;$j -ge 0;$j--){if($stride -ne $t.Stride[$j]){throw "Noncontiguous: $name"};$stride*=$t.Shape[$j]}
  $data=& $reader.Bytes $ck $name
  if($data.Length -ne 4*$t.Count){throw "Extent: $name"}
  $wr.Write($name);$wr.Write([int]$t.Shape.Length);foreach($dim in $t.Shape){$wr.Write([int]$dim)}
  $wr.Write($data);$total+=$t.Count
 }
 }finally{$wr.Dispose()}
 [pscustomobject]@{Tensors=$names.Length;Parameters=$total;PayloadBytes=4*$total;BankBytes=(Get-Item $BankPath).Length;BankSHA256=(Get-FileHash $BankPath).Hash}
}
function Open-GeneratorBank([string]$BankPath,[string]$ExpectedSHA256){
 if((Get-FileHash -LiteralPath $BankPath).Hash -cne $ExpectedSHA256){throw 'Generator bank integrity mismatch'}
 $map=[Collections.Specialized.OrderedDictionary]::new([StringComparer]::Ordinal)
 $rd=[IO.BinaryReader]::new([IO.File]::OpenRead($BankPath))
 try{
  if($rd.ReadString() -cne 'GeneratorBank/1'){throw 'Magic'}
  $source=$rd.ReadString();if($source -cne '496DBA118D1A58F5F3DB2EFC88DBDC216E0483FC89FE6E47EE1F2C53F18AD1E4'){throw 'Unrecognized teacher'}
  $n=$rd.ReadInt32();if($n -lt 1 -or $n -gt 1000){throw 'Tensor count'}
  for($i=0;$i -lt $n;$i++){
   $name=$rd.ReadString();if(!$name.StartsWith('decoder.module.generator.',[StringComparison]::Ordinal)){throw 'Unexpected faculty'}
   $rank=$rd.ReadInt32();if($rank -lt 1 -or $rank -gt 8){throw 'Rank'}
   $shape=[int[]]::new($rank);$stride=[long[]]::new($rank);$count=1L
   for($j=0;$j -lt $rank;$j++){$shape[$j]=$rd.ReadInt32();if($shape[$j] -le 0 -or $shape[$j] -gt 10000000){throw 'Dimension'};if($count -gt 16777216L/$shape[$j]){throw 'Tensor extent'};$count*=$shape[$j]}
   $s=1L;for($j=$rank-1;$j -ge 0;$j--){$stride[$j]=$s;$s*=$shape[$j]}
   $at=$rd.BaseStream.Position;$end=$at+4L*$count;if($end -gt $rd.BaseStream.Length){throw 'Truncated tensor'}
   $map.Add($name,[pscustomobject]@{Name=$name;DType='float32';ItemBytes=4;Shape=$shape;Stride=$stride;Count=$count;Offset=$at})
   $rd.BaseStream.Position=$end
  }
  if($rd.BaseStream.Position -ne $rd.BaseStream.Length){throw 'Trailing data'}
 }finally{$rd.Dispose()}
 [pscustomobject]@{Path=[IO.Path]::GetFullPath($BankPath);Tensors=$map;SourceSHA256=$source}
}
function Read-GeneratorBankBytes($bank,[string]$name){
 $t=$bank.Tensors[$name];if($null -eq $t){throw "Missing generator tensor $name"}
 $v=[byte[]]::new(4*$t.Count);$s=[IO.File]::OpenRead($bank.Path)
 try{$s.Position=$t.Offset;$s.ReadExactly($v,0,$v.Length)}finally{$s.Dispose()}
 return ,$v
}
