param([string]$File='build/lit/feel.txt')
$ErrorActionPreference='Stop'; $src="$PWD/Kokoroku.ps1"; . $src; $all=Open-Kokoroku $src "C:/Dev/Kokoroku-Heart-release-assets" 'Related'
foreach($l in [IO.File]::ReadAllLines("$PWD/$File")){ $x=Invoke-KokorokuStages $all $l; $r=@($x.Related.Where({[int]$_.Kind -band 245760})); if(!$r){"  .                     $l";continue}; $k=$r[0]; $lean=$r.Where({$_.Hold -or $_.Lean})|select -first 1; $name=foreach($b in 'Loss','Wrong','Glad','Odd'){if($k.Kind.HasFlag([StudentDoing]$b)){$b}}
 '{0,-6} {1,5:n1} st x{2:n2} t{3:n2} on {4,-10} {5}' -f "$name",$k.Height,$k.Range,$k.Tempo,$(if($lean){$x.Contexts.Words[$lean.Word]}),$l }
