$KokoroPscCommit = '233ff1ba043e3ca22b70c2e89958aa43b1391711'
$KokoroPscHash = '533FCC799773D02BE3197E7C56A620B008D72846A1825788B836811D2DB89367'

function Get-KokoroPscCompiler {
    param([Parameter(Mandatory)][string] $Root)

    if ([version]$PSVersionTable.PSVersion -lt [version]'7.7.0') {
        throw 'Compiling Kokoro front-end kernels requires PowerShell 7.7.'
    }
    $compiler = Join-Path $Root "build/psc/compiler/$KokoroPscHash/PSC.ps1"
    if (-not [IO.File]::Exists($compiler)) {
        $bytes = (Invoke-WebRequest -Uri "https://raw.githubusercontent.com/MansfieldPlumbing/PSC/$KokoroPscCommit/PSC.ps1" -UseBasicParsing).RawContentStream.ToArray()
        if ([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)) -cne $KokoroPscHash) {
            throw 'Pinned PSC download hash mismatch.'
        }
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($compiler))
        $temporary = $compiler + '.' + [guid]::NewGuid().ToString('N')
        try {
            [IO.File]::WriteAllBytes($temporary, $bytes)
            [IO.File]::Move($temporary, $compiler, $true)
        } finally {
            [IO.File]::Delete($temporary)
        }
    }
    if ((Get-FileHash -LiteralPath $compiler).Hash -cne $KokoroPscHash) {
        throw 'Pinned PSC compiler integrity mismatch.'
    }
    $compiler
}
