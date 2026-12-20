#requires -Version 7.7
<#
.SYNOPSIS
Every check Kokoroku has, and what they do not settle. Run it as ./Kokoroku.ps1 -Mode Qualify
.DESCRIPTION
Resources against their digests, the entry point against the launcher it replaces, each stage changed alone, refusals, a replay,
and the older checks Kokoroku.psd1 names. Ends with what is still open. Exit code 1 when anything failed.
#>
param([Parameter(Mandatory)] $System, [switch] $Quick)
$ErrorActionPreference = 'Stop'; $script:failed = 0; $pwsh = Join-Path $PSHOME 'pwsh.exe'; $manifest = $System.Manifest
function Assert-Case([string] $Name, [bool] $Pass, [string] $Seen = '') { if (!$Pass) { $script:failed++ }; "$($Pass ? 'PASS' : 'FAIL') $Name$($Seen ? ": $Seen" : '')" }
function Get-Refusal([scriptblock] $Act) { try { $null = & $Act; 'nothing refused' } catch { $e = $_.Exception; while ($e.InnerException) { $e = $e.InnerException }; $e.Message } }

$bad = @(foreach ($name in $manifest.Resources.Keys) { $about = $manifest.Resources[$name]; $path = [IO.Path]::Combine(($about.In -ceq 'Repository' ? $System.Root : $System.Assets), $about.File); if (![IO.File]::Exists($path)) { "$name missing" } elseif ((Get-FileHash -LiteralPath $path).Hash -cne $about.SHA256) { "$name altered" } })
Assert-Case "$($manifest.Resources.Count) resources match their digests" (!$bad.Count) ($bad -join ', ')
$bad = @(foreach ($c in $manifest.Compositions.Keys) { foreach ($s in $manifest.Compositions[$c].Keys) { $n = $manifest.Compositions[$c][$s]; if (!($s -ceq 'Voice' ? $manifest.Voices.ContainsKey($n) : $manifest.Stages[$s].ContainsKey($n))) { "$c $s $n" } } }) + @(foreach ($s in $manifest.Stages.Keys) { foreach ($n in $manifest.Stages[$s].Keys) { $a = $manifest.Stages[$s][$n]; if ($a.Status -cnotin 'Production', 'Candidate', 'Reference') { "$s $n status" }; foreach ($r in $a.Needs) { if (!$manifest.Resources.ContainsKey($r)) { "$s $n needs $r" } } } })
Assert-Case 'every composition and resource named in the manifest exists in it' (!$bad.Count) ($bad -join ', ')

foreach ($r in $manifest.References) { $made = $System.With($r.Composition).Voices[$r.Voice].Speak($r.Text); Assert-Case "$($r.Composition) sounds exactly as the old launcher" ($made.Provenance.Audio -ceq $r.Audio) $r.Text }
$again = $System.Replay($made.Provenance); Assert-Case 'a replay from provenance is the same sound' ($again.SameField -and $again.SameAudio -and $again.SameSource)

# One stage changed alone leaves what comes before it as it was.
$base = $System.With('Baseline'); $text = 'Yes, I think so.'
foreach ($name in $manifest.Stages.Field.Keys | Sort-Object) { if ($name -ceq 'Split') { continue }; $c = $base.Compare('Field', 'Split', $name, $text); Assert-Case "Field $name leaves phones, timing and pitch alone" ($c.SamePhones -and $c.SameTiming -and $c.SamePitch) ('{0:p3} off Split' -f $c.FieldOff) }
$c = $base.Compare('Field', 'Split', 'Shipping', $text); Assert-Case 'Field Split is the Shipping sum' ($c.FieldOff -lt 0.0001)
$c = $base.Compare('Pitch', 'Steady', 'Shipping', $text); Assert-Case 'Pitch leaves phones and timing alone' ($c.SamePhones -and $c.SameTiming -and !$c.SamePitch) ('{0:n0} cents' -f $c.PitchCents)
$c = $base.Compare('Timing', 'Context', 'Shipping', $text); Assert-Case 'Timing leaves phones alone' ($c.SamePhones -and !$c.SameTiming)
$c = $base.Compare('Voice', 'Heart', 'am_michael', $text); Assert-Case 'Voice leaves the field alone' $c.SameField
$c = $base.Compare('Gestures', 'None', 'Laughs', $text); Assert-Case 'Gestures leave a sentence without one alone' $c.SameField

Assert-Case 'an unknown stage is refused' ((Get-Refusal { $System.With(@{ Colour = 'Red' }) }) -clike 'No stage Colour*')
Assert-Case 'an unknown realization is refused' ((Get-Refusal { $System.With(@{ Field = 'Bigger' }) }) -clike 'Field has no Bigger*')
$about = $manifest.Resources['WordStress']; $was = $about.SHA256; $null = $System.Cache.Remove('WordStress'); $null = $System.Cache.Remove('Pronunciation:Objects'); $about.SHA256 = '0' * 64
try { Assert-Case 'an altered resource is refused' ((Get-Refusal { $System.With(@{ Pronunciation = 'Objects' }).Voices['Heart'].Analyze($text) }) -clike 'FAIL_ALTERED_RESOURCE*') } finally { $about.SHA256 = $was }
Assert-Case 'nothing to say is refused' ((Get-Refusal { $System.Voices['Heart'].Analyze(' ') }) -clike 'FAIL_*')
$s = $System.With('Preferred').Voices['Heart'].Analyze('What does lol mean?'); Assert-Case 'lol as a word stays InsufficientEvidence' ($s.Gestures.Count -eq 1 -and $s.Gestures[0].Status -ceq 'InsufficientEvidence')
$s = $System.With('Preferred').Voices['Heart'].Analyze('Major Read read the report.'); Assert-Case 'Read the name and read the verb are two objects' ($s.Words[1].IsProperName() -and !$s.Words[2].IsProperName() -and $s.Words[2].Types -ccontains 'Past')

if (!$Quick) {
    foreach ($check in $manifest.Checks) {
        $more = @(foreach ($a in $check.Arguments.Keys) { "-$a"; [IO.Path]::Combine($System.Assets, $manifest.Resources[$check.Arguments[$a]].File) })
        $out = @(& $pwsh -NoProfile -File (Join-Path $System.Root $check.File) @more 2>&1); Assert-Case "$($check.Name) ($($check.Covers))" ($LASTEXITCODE -eq 0) "$($out[-1])"
    }
    foreach ($name in 'Shipping', 'Baseline', 'Preferred') {
        $c = $System.With($name).Voices['Heart']; $null = $c.Speak($text); $m = foreach ($i in 1..3) { $s = $c.Speak('The photographer left her camera by the door.'); $front = 0.0; foreach ($n in 'Pronunciation', 'Timing', 'Pitch', 'Field') { $front += $s.Milliseconds[$n] }; [pscustomobject]@{ Front = $front; All = $front + $s.Milliseconds.Generator } }
        $f = ($m.Front | Sort-Object)[1]; $a = ($m.All | Sort-Object)[1]; '{0}: {1:n2} s of speech, front end {2:n0} ms, text to sound {3:n0} ms, {4:n2} times real time on this processor, warm' -f $name, $s.Seconds, $f, $a, (1000 * $s.Seconds / $a)
    }
}
''; 'Still open:'
foreach ($p in $System.Parts()) { if ($p.Open -and ($p.Stage -cne 'Voice' -or $p.Name -clike '*Recovered')) { "  $($p.Stage) $($p.Name) [$($p.Status)]: $($p.Open)" } }
foreach ($n in $manifest.Elsewhere.Keys | Sort-Object) { $e = $manifest.Elsewhere[$n]; "  $n [$($e.Status)], $($e.Where): $($e.Open)" }
''; "$script:failed failed"; if ($script:failed) { exit 1 }
