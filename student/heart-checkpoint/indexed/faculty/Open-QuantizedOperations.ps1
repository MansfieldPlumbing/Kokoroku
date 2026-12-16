#requires -Version 7.7
# Experimental import adapter for the existing Operations.ps1 dictionary contract.
# Not executed under PowerShell in the audit environment. Do not admit to production.
function Open-QuantizedOperations {
    param([Parameter(Mandatory)][string]$File,[ValidateSet(8,16)][int]$Bits=8)
    $ops=[Collections.Generic.Dictionary[string,float[]]]::new([StringComparer]::Ordinal)
    $rd=[IO.BinaryReader]::new([IO.File]::OpenRead($File))
    try {
        while($rd.BaseStream.Position -lt $rd.BaseStream.Length){
            $key=$rd.ReadString()
            $scale=$rd.ReadSingle()
            if(![float]::IsFinite($scale) -or $scale -lt 0){throw 'Invalid scale'}
            $v=[float[]]::new(512)
            for($c=0;$c -lt 512;$c++){
                $q=if($Bits -eq 8){$rd.ReadSByte()}else{$rd.ReadInt16()}
                if(($Bits -eq 8 -and $q -eq -128) -or ($Bits -eq 16 -and $q -eq -32768)){throw 'Invalid code'}
                $v[$c]=[float]($q*$scale)
            }
            $ops.Add($key,$v)
        }
    } finally {$rd.Dispose()}
    return ,$ops
}
