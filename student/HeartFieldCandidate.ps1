# Acquisition-side candidate. Arrays are channel-major on the native 80 Hz clock.
class HeartFieldCandidate {
    static [float[]] Coordinates([int[]] $duration, [int] $ticks) {
        [float[]] $out = [float[]]::new(2*$ticks)
        [int] $offset = 0
        for ($i=0; $i -lt $duration.Length; $i++) {
            [int] $n=2*$duration[$i]
            if ($n -lt 2 -or $offset+$n -gt $ticks) { throw [ArgumentException]::new('Invalid field clock.') }
            for ($j=0; $j -lt $n; $j++) {
                $out[$offset+$j]=[float](($j+0.5)/$n-0.5)
            }
            $out[$ticks+$offset]=-1
            $out[$ticks+$offset+$n-1]=1
            $offset+=$n
        }
        if ($offset -ne $ticks) { throw [ArgumentException]::new('Field clock extent mismatch.') }
        return $out
    }

    static [float[]] Groups([float[]] $field,[int] $ticks) {
        [float[]] $out=[float[]]::new(5*$ticks+512)
        for ($c=0;$c -lt 512;$c++) {
            [int] $g=$c -shr 7
            [double] $sum=0
            for ($t=0;$t -lt $ticks;$t++) {
                [float] $x=$field[$c*$ticks+$t]
                $out[$g*$ticks+$t]+=$x
                $out[4*$ticks+$t]+=$x
                $sum+=$x
            }
            $out[5*$ticks+$c]=[float]($sum/$ticks)
        }
        return $out
    }

    static [void] Row([float[]] $field,[float[]] $f0,[float[]] $n,[float[]] $coord,[float[]] $group,
        [int] $c,[int] $t,[double[]] $row) {
        [int] $ticks=$f0.Length
        [int] $offset=$c*$ticks
        [double] $x=$field[$offset+$t]
        $row[0]=1
        $row[1]=$x
        if ($row.Length -eq 2) { return }
        [int] $pair=$t -bxor 1
        $row[2]=2*($t%2)-1
        $row[3]=[double]$field[$offset+$pair]-$x
        $row[4]=[double]$field[$offset+[Math]::Min($ticks-1,$t+2)]-[double]$field[$offset+[Math]::Max(0,$t-2)]
        $row[5]=$coord[$t]
        $row[6]=$coord[$ticks+$t]
        $row[7]=[double]$n[$t]/10
        $row[8]=[double]$f0[$t]/300
        $row[9]=$x*$row[7]
        if ($row.Length -eq 10) { return }
        [int] $g=$c -shr 7
        $row[10]=$group[5*$ticks+$c]
        $row[11]=[double]$group[$g*$ticks+$t]/128
        $row[12]=[double]$group[(($g+3)%4)*$ticks+$t]/128
        $row[13]=[double]$group[4*$ticks+$t]/512
    }

    static [void] Accumulate([float[]] $field,[float[]] $target,[int[]] $duration,[float[]] $f0,[float[]] $n,
        [double[]] $normal,[int] $width) {
        [int] $ticks=$f0.Length
        [float[]] $coord=[HeartFieldCandidate]::Coordinates($duration,$ticks)
        [float[]] $group=[float[]]::new(0)
        if ($width -gt 10) { $group=[HeartFieldCandidate]::Groups($field,$ticks) }
        [double[]] $row=[double[]]::new($width)
        for ($c=0;$c -lt 512;$c++) {
            [int] $base=$c*$width*($width+1)
            for ($t=0;$t -lt $ticks;$t++) {
                [HeartFieldCandidate]::Row($field,$f0,$n,$coord,$group,$c,$t,$row)
                [double] $y=[double]$target[$c*$ticks+$t]-[double]$field[$c*$ticks+$t]
                for ($i=0;$i -lt $width;$i++) {
                    [int] $offset=$base+$i*($width+1)
                    for ($j=0;$j -lt $width;$j++) { $normal[$offset+$j]+=$row[$i]*$row[$j] }
                    $normal[$offset+$width]+=$row[$i]*$y
                }
            }
        }
    }

    static [float[]] Solve([double[]] $normal,[int] $width) {
        [float[]] $out=[float[]]::new(512*$width)
        [int] $stride=$width+1
        for ($c=0;$c -lt 512;$c++) {
            [int] $base=$c*$width*$stride
            for ($i=0;$i -lt $width;$i++) {
                [int] $diag=$base+$i*$stride+$i
                $normal[$diag]+=1+0.01*$normal[$diag]
            }
            for ($i=0;$i -lt $width;$i++) {
                [int] $pivot=$base+$i*$stride
                [double] $div=$normal[$pivot+$i]
                for ($j=$i;$j -le $width;$j++) { $normal[$pivot+$j]/=$div }
                for ($k=0;$k -lt $width;$k++) {
                    if ($k -eq $i) { continue }
                    [int] $offset=$base+$k*$stride
                    [double] $a=$normal[$offset+$i]
                    for ($j=$i;$j -le $width;$j++) { $normal[$offset+$j]-=$a*$normal[$pivot+$j] }
                }
            }
            for ($i=0;$i -lt $width;$i++) { $out[$c*$width+$i]=[float]$normal[$base+$i*$stride+$width] }
        }
        return $out
    }

    static [float[]] Apply([float[]] $field,[int[]] $duration,[float[]] $f0,[float[]] $n,[float[]] $weight,[int] $width) {
        [int] $ticks=$f0.Length
        if ($ticks -lt 2 -or $n.Length -ne $ticks -or $field.Length -ne 512*$ticks -or
            $weight.Length -ne 512*$width -or ($width -ne 2 -and $width -ne 10 -and $width -ne 14)) {
            throw [ArgumentException]::new('Invalid field candidate operands.')
        }
        [float[]] $coord=[HeartFieldCandidate]::Coordinates($duration,$ticks)
        [float[]] $group=[float[]]::new(0)
        if ($width -gt 10) { $group=[HeartFieldCandidate]::Groups($field,$ticks) }
        [double[]] $row=[double[]]::new($width)
        [float[]] $out=[float[]]::new($field.Length)
        for ($c=0;$c -lt 512;$c++) {
            for ($t=0;$t -lt $ticks;$t++) {
                [HeartFieldCandidate]::Row($field,$f0,$n,$coord,$group,$c,$t,$row)
                [double] $sum=$field[$c*$ticks+$t]
                for ($i=0;$i -lt $width;$i++) { $sum+=[double]$weight[$c*$width+$i]*$row[$i] }
                $out[$c*$ticks+$t]=[float]$sum
            }
        }
        return $out
    }
}
