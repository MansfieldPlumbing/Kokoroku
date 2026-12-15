param([string]$Repo='/mnt/data/host-nov22/repo',[string]$Package='/mnt/data/phonics-direct')
$ErrorActionPreference='Stop'
$files=Get-ChildItem "$Repo/build/phonemizer/english/driver" -Recurse -Filter 'Dev.MansfieldPlumbing.English.Driver.*.dll'| Where-Object {$_.Name -match '5DF96F|B75823|4A12A9|3492FC'}
foreach($file in $files){
 try{
 $asm=[Reflection.Assembly]::LoadFrom($file.FullName)
 $method=$asm.GetType('CoreDriver',$true).GetMethod('Run').CreateDelegate([Func[string,object]])
 $rows=@(Get-Content "$Package/exam.txt");$matches=0
 for($i=0;$i -lt $rows.Count;$i++){$r=$method.Invoke($rows[$i]);$expected=(Get-Content "$Package/direct/$($i+1).txt");if($r.KokoroPhones -ceq $expected -and $r.Complete){$matches++}; "$($file.Name) $($i+1) $($r.Complete) $($r.KokoroPhones)"}
 "Matches $matches/6 $($file.Name) $((Get-FileHash $file).Hash)"
 }catch{"$($file.Name): $_"}
}
