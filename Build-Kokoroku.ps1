#requires -Version 7.7
<#
.SYNOPSIS
Packs Kokoroku into one script and one assembly: Kokoroku.ps1 and Kokoroku.dll in -OutputDirectory.
.DESCRIPTION
The assembly holds everything the released package holds, byte for byte, with the resources Kokoroku.psd1 marks Pack, any named
in -Include, and the manifest itself. Voice packs stay separate files: put them beside the pair. The same inputs give the same
assembly. PSC cannot put resources into an assembly, so this writes the metadata the way Build-HeartPercepts.ps1 does.
#>
param([Parameter(Mandatory)][string] $OutputDirectory, [string[]] $Include = @(), [string] $Assets)
$ErrorActionPreference = 'Stop'
$kokoroku = & "$PSScriptRoot/Kokoroku.ps1" -Mode Api -Assets $Assets; $all = $kokoroku.Manifest.Resources
if ($kokoroku.Check('Package') -cne 'Here') { throw "The released package is $($kokoroku.Check('Package'))." }
foreach ($name in $Include) { if (!$all.ContainsKey($name) -or $name -ceq 'Package') { throw "Kokoroku.psd1 names no resource $name to include." } }
$parts = [Collections.Generic.List[object]]::new(); $released = [Reflection.Assembly]::LoadFile($kokoroku.Where('Package'))
foreach ($name in $released.GetManifestResourceNames()) { $stream = $released.GetManifestResourceStream($name); $bytes = [byte[]]::new($stream.Length); $stream.ReadExactly($bytes, 0, $bytes.Length); $stream.Dispose(); $parts.Add(@($name, $bytes)) }
foreach ($name in $all.Keys | Sort-Object -CaseSensitive) {
    if (!$all[$name].Pack -and $name -cnotin $Include) { continue }
    if ($kokoroku.Check($name) -cne 'Here') { throw "$name is $($kokoroku.Check($name))." }; $parts.Add(@($name, [IO.File]::ReadAllBytes($kokoroku.Where($name))))
}
$parts.Add(@('Kokoroku.psd1', [IO.File]::ReadAllBytes("$PSScriptRoot/Kokoroku.psd1")))
if (@(@($parts).ForEach({ $_[0] }) | Sort-Object -Unique -CaseSensitive).Count -ne $parts.Count) { throw 'Two resources have one name.' }

# The digest of every name and payload is the assembly's identity, so it also fixes the PE timestamp.
$sum = [Security.Cryptography.IncrementalHash]::CreateHash('SHA256'); foreach ($part in $parts) { $sum.AppendData([Text.Encoding]::UTF8.GetBytes("$($part[0]):$($part[1].Length):")); $sum.AppendData([byte[]]$part[1]) }
$identity = [Reflection.Metadata.BlobContentId]::FromHash($sum.GetHashAndReset())
$metadata = [Reflection.Metadata.Ecma335.MetadataBuilder]::new(); $payload = [Reflection.Metadata.BlobBuilder]::new(); $noText = [Reflection.Metadata.StringHandle]::new(); $noGuid = [Reflection.Metadata.GuidHandle]::new(); $none = [Reflection.Metadata.EntityHandle]::new()
$null = $metadata.AddModule(0, $metadata.GetOrAddString('Kokoroku.dll'), $metadata.GetOrAddGuid($identity.Guid), $noGuid, $noGuid)
$null = $metadata.AddAssembly($metadata.GetOrAddString('Kokoroku'), [Version]'1.0.0.0', $noText, [Reflection.Metadata.BlobHandle]::new(), [Reflection.AssemblyFlags]0, [Reflection.AssemblyHashAlgorithm]::Sha256)
$null = $metadata.AddTypeDefinition([Reflection.TypeAttributes]::NotPublic, $noText, $metadata.GetOrAddString('<Module>'), $none, [Reflection.Metadata.Ecma335.MetadataTokens]::FieldDefinitionHandle(1), [Reflection.Metadata.Ecma335.MetadataTokens]::MethodDefinitionHandle(1))
foreach ($part in $parts) { $payload.Align(8); $null = $metadata.AddManifestResource([Reflection.ManifestResourceAttributes]::Public, $metadata.GetOrAddString($part[0]), $none, [uint32]$payload.Count); $payload.WriteInt32($part[1].Length); $payload.WriteBytes([byte[]]$part[1]) }
$image = [Reflection.Metadata.BlobBuilder]::new()
$null = [Reflection.PortableExecutable.ManagedPEBuilder]::new([Reflection.PortableExecutable.PEHeaderBuilder]::CreateLibraryHeader(), [Reflection.Metadata.Ecma335.MetadataRootBuilder]::new($metadata), [Reflection.Metadata.BlobBuilder]::new(), $null, $payload, $null, $null, 0, [Reflection.Metadata.MethodDefinitionHandle]::new(), [Reflection.PortableExecutable.CorFlags]::ILOnly, [Func[Collections.Generic.IEnumerable[Reflection.Metadata.Blob], Reflection.Metadata.BlobContentId]] { $identity }.GetNewClosure()).Serialize($image)
$to = [IO.Directory]::CreateDirectory($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory)).FullName
if ([IO.File]::Exists("$to/Kokoroku.psd1")) { throw "$to holds a Kokoroku.psd1, so it would open as a checkout. Choose another folder." }
$file = [IO.File]::Create("$to/Kokoroku.dll.new"); try { $image.WriteContentTo($file) } finally { $file.Dispose() }
[IO.File]::Move("$to/Kokoroku.dll.new", "$to/Kokoroku.dll", $true); [IO.File]::Copy("$PSScriptRoot/Kokoroku.ps1", "$to/Kokoroku.ps1", $true)
foreach ($name in 'Kokoroku.ps1', 'Kokoroku.dll') { [pscustomobject]@{ File = "$to/$name"; Bytes = [IO.FileInfo]::new("$to/$name").Length; SHA256 = (Get-FileHash -LiteralPath "$to/$name").Hash } }
