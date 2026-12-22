#requires -Version 7.7
<#
.SYNOPSIS
The learned reading rules and the marks, in the whole front end. Learned in one run, used in this one.
#>
param([Parameter(Mandatory)][string] $Package, [Parameter(Mandatory)][string] $KernelPath)
$ErrorActionPreference = 'Stop'; [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false); $script:failed = 0
function Assert-Case([string] $Name, [bool] $Pass, [string] $Seen = '') { if (!$Pass) { $script:failed++ }; "$($Pass ? 'PASS' : 'FAIL') $Name$($Seen ? ": $Seen" : '')" }
$type = [Reflection.Assembly]::LoadFrom((Resolve-Path -LiteralPath $KernelPath).Path).GetType('StudentLearner', $true); $lines = [IO.File]::ReadAllLines("$PSScriptRoot/reading-rules.txt")
$one = $type::new(); $count = $one.Load($lines); $two = $type::new(); $null = $two.Load($one.Write())
$sample = [string[]]@('chemist', 'neelix', 'tricorder', 'blorptastic', 'glimmerax', 'quillfeather', 'mizzenbright'); Assert-Case "$count rules, written and read again, read the same" (($one.ReadAll($sample) -join ' ') -ceq ($two.ReadAll($sample) -join ' '))
Assert-Case 'a rule can say why' ($one.Why('chemist').Count -eq 7)
Assert-Case 'a rule that is not understood changes nothing' ($one.Propose('x | origin=Greek => z').StartsWith('NotUnderstood') -and ($one.Write() -join "`n") -ceq ($two.Write() -join "`n"))
. "$PSScriptRoot/../Kokoroku.ps1"
$system = Open-Kokoroku "$PSScriptRoot/../Kokoroku.ps1" (Resolve-Path "$(Split-Path $Package)/../..").Path 'Preferred'; $front = Open-KokorokuPronunciation $system 'Objects'
$rows = @(
    , @('nested quotation', "He said $([char]0x201C)it is $([char]0x2018)fine$([char]0x2019) now.$([char]0x201D)", 'Quote')
    , @('letters left out', "$([char]0x2019)Tis the voice.", 'Elision')
    , @('possessive', "The girls$([char]0x2019) room was red.", 'Possessive')
    , @('brackets', '[later editions] continued here.', 'Aside')
    , @('shouting', 'GET OUT of here!', 'Emphasis')
)
foreach ($row in $rows) { $r = $front.Pronounce.Invoke($row[1]); Assert-Case "$($row[0]) is spoken and remembered" ($r.Complete -and $r.Marks.Kind -ccontains $row[2] -and $r.Written -ceq $row[1]) $r.KokoroPhones }
$r = $front.Pronounce.Invoke('GET OUT of here!'); Assert-Case 'emphasis is kept although no generator uses it' (!$r.Marks[0].Used -and $r.Marks[0].Written -ceq 'GET')
foreach ($pair in ("At five o'clock.", "o'clock"), ("B'Elanna left.", "B'Elanna"), ("O'Brien left.", "O'Brien")) { $t = @($front.Pronounce.Invoke($pair[0]).Tokens.Where({ $_.Word -ceq $pair[1] }))[0]; Assert-Case "$($pair[1]) is not spelled out" ($t.PronunciationSource -ceq 'Apostrophe') $t.Pron }
foreach ($pair in ('The toys broke.', 'toys', 'tˈYz'), ('The airlock shut.', 'airlock', 'ˈɛɹlˌɑk'), ('The houses burned.', 'houses', 'hˈWzɪz')) { $t = @($front.Pronounce.Invoke($pair[0]).Tokens.Where({ $_.Word -ceq $pair[1] }))[0]; Assert-Case "$($pair[1]) keeps the sound laws" ($t.Pron -cin $pair[2], $pair[2].Replace('zɪz', 'sɪz')) $t.Pron }
$r = $system.Voices['Heart'].Analyze("Wait$([char]0x2014)a casual vision$([char]0x2026)"); Assert-Case 'a dash, a trailing off and the sound in vision are spoken, not refused' ($r.Phones.Contains('ʒ') -and $r.Phones.Contains(',') -and $r.Phones.EndsWith('.')) $r.Phones
$r = $front.Pronounce.Invoke('The glimmerax slept.'); $t = @($r.Tokens.Where({ $_.Word -ceq 'glimmerax' }))[0]; Assert-Case 'a word nobody listed is read by rule, with its reasons' ($t.PronunciationSource -ceq 'Rules' -and @($r.WordParts)[0].Why.Count -eq 9) $t.Pron
$said = { param($text, $word) $t = @($front.Pronounce.Invoke($text).Tokens.Where({ $_.Word -ceq $word }))[0]; [string]$t.Pron }
foreach ($row in ('Tuvok left.', 'Tuvok', 'tˈuvˌɑk'), ('The holodeck was dark.', 'holodeck', 'hˈɑlədˌɛk'), ("B'Elanna left.", "B'Elanna", 'bəlˈɑnə'), ('Then Torres left.', 'Torres', 'tˈɔɹəs'), ('Kathryn left.', 'Kathryn', 'kˈæθəɹɪn'), ('He spoke irritably.', 'irritably', 'ˈɪɹəɾəbli'), ('It has some ability.', 'ability', 'əbˈɪləɾi'), ('It was inevitable.', 'inevitable', 'ɪnˈɛvɪɾəbəl'), ('A suitable day.', 'suitable', 'sˈuɾəbəl'), ('The treasure sank.', 'treasure', 'tɹˈɛʒəɹ'), ('We went toward it.', 'toward', 'tˈɔɹd'), ('They sat in a row.', 'row', 'ɹˈO'),
    ('We want freedom.', 'freedom', 'fɹˈidəm'), ('A better writer.', 'better', 'bˈɛɾəɹ'), ('She was tugging it.', 'tugging', 'tˈʌɡɪŋ'), ('He was putting it down.', 'putting', 'pˈʊɾɪŋ'), ('Lt. Paris left.', 'Lt', 'lutˈɛnənt'),
    ("It was five o'clock.", 'five', 'fˌIv'), ('He waited ten minutes.', 'ten', 'tˌɛn'), ('He left at five.', 'five', 'fˈIv'), ('Read chapter five.', 'five', 'fˈIv'), ('The one who left.', 'one', 'wˈʌn')) { $p = & $said $row[0] $row[1]; Assert-Case "$($row[1]) in '$($row[0])'" ($p -ceq $row[2]) $p }
foreach ($row in ("I didn't understand.", "didn't", 'dˈɪdənt'), ('She kept waiting.', 'waiting', 'wˈAɾɪŋ'), ('She kept touching it.', 'touching', 'tˈʌʧɪŋ'), ('Their dealings ended.', 'dealings', 'dˈilɪŋz'), ('A graduate student.', 'graduate', 'ɡɹˈæʤuət'), ('There was none left.', 'none', 'nˈʌn'), ('Ask the cook.', 'cook', 'kˈʊk'), ('He left Canada.', 'Canada', 'kˈænədə'),
    ('Sort that out.', 'that', 'ðˈæt'), ('I want that.', 'that', 'ðˈæt'), ('I know that he left.', 'that', 'ðæt'), ('That is odd.', 'That', 'ðæt'), ('The courtship ended.', 'courtship', 'kˈɔɹtʃɪp')) { $p = & $said $row[0] $row[1]; Assert-Case "$($row[1]) in '$($row[0])'" ($p -ceq $row[2]) $p }
Assert-Case 'the point after Mr is not a rest' (!([string]$front.Pronounce.Invoke('Mr. Smith left at 5 p.m. for home.').KokoroPhones).TrimEnd('. '.ToCharArray()).Contains('.'))
# The rest between two spoken sounds, in milliseconds: everything timed on the marks and spaces between them.
$rest = { param($text, $after) $r = $system.Voices['Heart'].Analyze($text); $i = $r.Phones.IndexOf($after) + $after.Length; $ms = 0; while ($i -lt $r.Phones.Length -and " .,!?;:$([char]34)".IndexOf($r.Phones[$i]) -ge 0) { $ms += $r.Timing[$i + 1].Milliseconds; $i++ }; $ms }
$plain = & $rest 'He was in the airlock. No one came.' 'ˈɛɹlˌɑk'; $turn = & $rest "$([char]0x201C)He was in the airlock.$([char]0x201D) $([char]0x201C)No one came.$([char]0x201D)" 'ˈɛɹlˌɑk'; $word = & $rest 'He was in the airlock again.' 'ˈɛɹlˌɑk'
Assert-Case 'a sentence end rests, and a change of speaker rests longer' ($plain -ge 450 -and $turn -ge 650 -and $word -le 100) "$word, $plain, $turn ms"
# A quotation and who said it are one phrase, whatever mark is between them. A real sentence after a quotation is not one.
$o = [char]0x201C; $q = [char]0x201D
foreach ($row in ("${o}Where is the lamp?$q asked Tom.", 'lˈæmp', $true), ("${o}Bring the lamp!$q he cried softly.", 'lˈæmp', $true), ("${o}Here is the lamp,$q said Lt. Paris.", 'lˈæmp', $true), ("${o}Bring the lamp!$q The man said nothing.", 'lˈæmp', $false), ("${o}Where is the lamp?$q Tom looked for it.", 'lˈæmp', $false)) { $ms = & $rest $row[0] $row[1]; Assert-Case "$($row[0]) $($row[2] ? 'runs on' : 'stops')" ($row[2] ? $ms -le 175 : $ms -ge 600) "$ms ms" }
$types = @{}; $c = $system.Voices['Heart'].Analyze("${o}I can.$q ${o}GET OUT!$q said Lt. Paris. The lamp and the lamp fell.").Contexts; for ($i = 0; $i -lt $c.Words.Count; $i++) { $types["$i $($c.Words[$i])"] = [StudentContext]$c.Types[$i] }
Assert-Case 'a word carries its contexts' ($types['1 can'].HasFlag([StudentContext]'BeforeStop, Small, Quoted') -and $types['2 GET'].HasFlag([StudentContext]::Raised) -and $types['3 OUT'].HasFlag([StudentContext]'LeadsOut, BeforeCry') -and $types['4 said'].HasFlag([StudentContext]::Reports) -and $types['6 Paris'] -eq [StudentContext]'Speaker, BeforeStop' -and $types['11 lamp'].HasFlag([StudentContext]::Given)) (($types.GetEnumerator() | Sort-Object { [int]$_.Key.Split(' ')[0] } | ForEach-Object { "$($_.Key) [$($_.Value)]" }) -join '; ')
# What a comma is worth. The rules were learned from readers, and none of these lines was among them.
$comma = { param($line) $r = Invoke-KokorokuStages $system $line @{} $null $true; $script:heard = $r; @($r.Commas.ForEach({ "$($r.Contexts.Words[$_.Word]):$($_.Choice)" })) -join ' ' }
foreach ($case in @(
        @('She caught it and, with the feeling of safety, soon added, more composedly, that she was ready.', 'added:Ignore'), @('He said, irritably.', 'said:Ignore'), @('He said, after a long silence.', 'said:Lean'),
        @('The dog, a Labrador, barked.', 'dog:Lean Labrador:Lean'), @('The dog, frightened by thunder, barked.', 'dog:Lean thunder:Lean'), @('He bought carrots, potatoes and onions.', 'carrots:Lean'), @('He left, but she stayed.', 'left:Lean'),
        @('When the rain finally stopped, we walked home along the river, and nobody said anything until we reached the gate.', 'stopped:Breathe river:Breathe'))) { $got = & $comma $case[0]; Assert-Case "commas of '$($case[0])'" ($got.Contains($case[1])) $got }
$null = & $comma 'When the rain finally stopped, we walked home along the river, and nobody said anything until we reached the gate.'; $c = $heard.Commas[1]
Assert-Case 'a breath is as long as its rule says, and the choice names the rule' (($heard.Durations[($at = $heard.Phones.IndexOf(',', $heard.Contexts.To[$c.Word]))..($at + 2)] | Measure-Object -Sum).Sum -eq 12 -and $c.Rest -eq 300 -and $c.Second -ceq 'Lean' -and $c.Rule -ceq 'c16' -and $system.Manifest.Resources.CommaRules.SHA256.StartsWith($c.Rules)) "$c"
$null = & $comma 'He said, irritably.'; Assert-Case 'an ignored comma leaves the phones' (!$heard.Phones.Contains(',')) $heard.Phones
$null = & $comma "${o}I'm ready,$q said Tom."; Assert-Case 'a comma beside a quotation mark is not asked about' (!$heard.Commas) $heard.Phones
# Breaths where nothing is written, also learned from readers. A short run has none, and what was written stays.
foreach ($case in @(@('It was a theory that nobody questioned until the war was over and the men came home.', 'questioned'), @('The gas you need to survive is a byproduct.', ''), @("Why don't you come in?", ''), @('You will take cold out there.', ''), @('I think about that particular time with my mother because she was there and we were young.', 'mother'))) {
    $null = & $comma $case[0]; $got = @($heard.Commas.ForEach({ $heard.Contexts.Words[$_.Word] })) -join ' '; Assert-Case "breaths of '$($case[0])'" ($got -ceq $case[1]) $got }
$null = & $comma 'It was a theory that nobody questioned until the war was over and the men came home.'; $c = $heard.Commas[0]
Assert-Case 'a breath says what it was chosen over, and why' ($c.Choice -ceq 'Breathe' -and $c.Second -ceq 'Run on' -and $c.Rule -ceq 'before until' -and $c.Rest -eq 300 -and $system.Manifest.Resources.BreathRules.SHA256.StartsWith($c.Rules)) "$c"
# What StudentDiscovery found by itself: "as black as" is one thing, and a joining word said twice is a list.
$null = & $comma 'They sang and danced and laughed and shouted until the lamps went out.'; $c = $heard.Commas[0]; Assert-Case 'a breath can come from what she found herself, and says so' ($heard.Contexts.Words[$c.Word] -ceq 'danced' -and $c.Rule -ceq 'before and, words since the same next word at most 2') "$c"
$breaths = [StudentBreaths]::new([IO.File]::ReadAllText("$PSScriptRoot/breath-rules.txt"), 'x', (Open-StudentContexts ([IO.File]::ReadAllText("$PSScriptRoot/context-types.txt")))); $breaths.Mark = '.'
$as = [string[]]('the', 'night', 'was', 'as', 'black', 'as', 'the', 'coal', 'below'); $so = [string[]]('the', 'night', 'was', 'so', 'black', 'as', 'the', 'coal', 'below'); Assert-Case 'nobody breathes inside as black as' ($breaths.Odds($as, 0, 5, 9) -lt 0.4 * $breaths.Odds($so, 0, 5, 9)) ('{0:n4} against {1:n4}' -f $breaths.Odds($as, 0, 5, 9), $breaths.Odds($so, 0, 5, 9))
# The learned melody moves pitch and energy and nothing else, and says the same from this script as from its compiled kernel.
$line = "${o}Will you wait?$q said Anna. ${o}I can.$q They walked along the river, past the old mill, and said no more."
$steady = Invoke-KokorokuStages ($system.With(@{ Pitch = 'Steady' })) $line; $learned = Invoke-KokorokuStages ($system.With(@{ Pitch = 'Learned' })) $line; $lively = Invoke-KokorokuStages ($system.With(@{ Pitch = 'Lively' })) $line
$voiced = @(for ($t = 0; $t -lt $learned.F0.Length; $t++) { if ($learned.F0[$t] -ge 40) { $t } }); $spread = { param($p) $m = ($p[$voiced] | Measure-Object -Average).Average; [Math]::Sqrt(($p[$voiced].ForEach({ ($_ - $m) * ($_ - $m) }) | Measure-Object -Average).Average) }
Assert-Case 'the learned melody leaves sounds and lengths alone, and never turns the voice on' ($learned.Phones -ceq $steady.Phones -and ($learned.Durations -join ' ') -ceq ($steady.Durations -join ' ') -and !@(for ($t = 0; $t -lt $steady.F0.Length; $t++) { if ($steady.F0[$t] -lt 40 -and $learned.F0[$t] -ge 40) { $t } }).Count)
Assert-Case 'the learned melody is a voice''s, and Lively moves more' ((($learned.F0[$voiced] | Measure-Object -Minimum).Minimum -gt 80) -and (($lively.F0[$voiced] | Measure-Object -Maximum).Maximum -lt 420) -and (& $spread $lively.F0) -gt (& $spread $learned.F0)) ('{0:n0} and {1:n0} Hz' -f (& $spread $learned.F0), (& $spread $lively.F0))
$melody = Open-StudentMelody $system; $c = $learned.Contexts; $rows = $melody.Kernel::Ask($learned.Phones, $c.From, $c.To, $c.Types); Assert-Case 'the compiled melody asks what the script asks' (($rows -join ' ') -ceq ([StudentMelody]::Ask($learned.Phones, $c.From, $c.To, $c.Types) -join ' '))
$own = [StudentMelody]::new(); $null = $own.Read((Read-KokorokuResource $system 'Melody'), 8); $at = $learned.Phones.IndexOf('ɹˈɪvəɹ') + 2; $said = [float[]]::new(4); $heard = [float[]]::new(4); $own.Say($rows, $at * 30, $said, 0); $melody.Pitch.Say($rows, $at * 30, $heard, 0); Assert-Case 'and answers what the script answers' ($rows[$at * 30] -gt 0 -and !@(0..3 | Where-Object { [Math]::Abs($said[$_] - $heard[$_]) -gt 0.0001 }).Count) ($heard.ForEach({ '{0:n2}' -f $_ }) -join ' ')
# A th is quiet breath. The energy sinks into it, 5 steps before its place, and in a long one before a rest the voice is off.
$r = Invoke-KokorokuStages $system 'People from Earth come here, and he told the truth.'; $starts = 2 * $r.Durations[0]; $low = [Collections.Generic.List[double]]::new(); $offs = 0
for ($i = 0; $i -lt $r.Phones.Length; $i++) { $d = 2 * $r.Durations[$i + 1]; if ($r.Phones[$i] -ceq 'θ') { $low.Add(($r.N[($starts - 5)..($starts + $d - 6)] | Measure-Object -Minimum).Minimum); $offs = @($r.F0[$starts..($starts + $d - 1)].Where({ $_ -lt 40 })).Count }; $starts += $d }
Assert-Case 'the energy sinks into a th, and the voice is off in the last one' ($low.Count -eq 2 -and ($low | Measure-Object -Maximum).Maximum -lt 2.5 -and $offs -gt 0) "$(@($low).ForEach({ '{0:n1}' -f $_ }) -join ', '); $offs steps off"
$voicing = [StudentVoicing]::new([IO.File]::ReadAllText("$PSScriptRoot/voice-rules.txt")); $line2 = 'ə sˈit ænd ə bˈOθ,'; $even = [int[]]@(4) + [int[]]@(2) * $line2.Length + [int[]]@(4)
Assert-Case 'the voice goes off before a rest and not before a stressed vowel' ($voicing.Points($line2, $even, $line2.IndexOf('θ')) -gt 0 -and $voicing.Points($line2, $even, $line2.IndexOf('s')) -lt 0)
# What one reading remembers. The same seed reads the same way again, another seed another way, and no word is said differently.
$once = { param($seed) $r = $system.Reading($seed); $made = @(1..3 | ForEach-Object { Invoke-KokorokuStages $system $line @{} $null $false $r }); [pscustomobject]@{ Said = ($made.ForEach({ $_.Phones -replace '[ ,]' }) -join '|'); All = ($made.ForEach({ "$($_.Phones) $($_.Durations) $($_.F0)" }) -join '|'); Sentences = $r.Sentence; Notes = $r.Notes.Count } }
$a = & $once 1; $b = & $once 1; $c = & $once 2; $still = Invoke-KokorokuStages $system $line
Assert-Case 'the same seed gives the same reading, and another seed another' ($a.All -ceq $b.All -and $a.All -cne $c.All) "$($a.Sentences) sentences, $($a.Notes) notes"
Assert-Case 'a reading never changes how a word is said' ($a.Said -ceq $c.Said -and $a.Said -ceq ((@($learned.Phones -replace '[ ,]') * 3) -join '|'))
Assert-Case 'without a reading nothing varies' (($still.F0 -join ' ') -ceq ($learned.F0 -join ' ') -and ($still.Durations -join ' ') -ceq ($learned.Durations -join ' '))
# The rest is on the mark. The space before the next word holds the start of that word, so nothing is added there.
$r = $system.Voices['Heart'].Analyze("$([char]0x201C)Run.$([char]0x201D) $([char]0x201C)Is it safe?$([char]0x201D)"); $i = $r.Phones.IndexOf('.') + 1; Assert-Case 'the rest is on the mark and not on the next word' ($r.Timing[$i].Ticks -ge 15 -and $r.Timing[$r.Phones.IndexOf('ɪz')].Ticks -le 4) "$($r.Timing[$i].Ticks), $($r.Timing[$r.Phones.IndexOf('ɪz')].Ticks) ticks"
foreach ($row in ('Is it safe?', 'Rises'), ('You left it there?', 'Rises'), ('No?', 'Rises'), ('She said no, did she?', 'Rises'), ('Where is it?', 'Falls'), ("Who's there?", 'Falls'), ('Is it red or blue?', 'Falls'), ('And where is Mr. Smith?', 'Falls'),
    ("She went on, $([char]0x201C)and how do you know?$([char]0x201D)", 'Falls'), ("$([char]0x201C)Would you tell me,$([char]0x201D) said Alice, $([char]0x201C)why your cat grins?$([char]0x201D)", 'Rises')) { $q = @(Find-StudentQuestions ($front.Pronounce.Invoke($row[0]))); Assert-Case "$($row[0]) $($row[1])" ($q.Count -eq 1 -and $q[0].Ends -ceq $row[1]) $q.Because }
$r = $system.Voices['Heart'].Analyze('Is it safe?'); $q = $r.Questions[0]; $t = 0; for ($i = 0; $i -le $q.From; $i++) { $t += 2 * $r.Timing[$i].Ticks }; $n = 2 * ($r.Timing[$q.From + 1].Ticks + $r.Timing[$q.From + 2].Ticks) - 1; Assert-Case 'a yes or no question turns up while it can still be heard' ($r.Pitch[$t + $n - 2] -gt 1.3 * $r.Pitch[$t + 2] -and $r.Energy[$t + $n - 2] -gt 3) "$([int]$r.Pitch[$t + 2]) to $([int]$r.Pitch[$t + $n - 2]) Hz"
Assert-Case 'a statement has no question' (!$system.Voices['Heart'].Analyze('It is safe.').Questions.Count)
$story = "The door was open. Mr. Smith went in, slowly, and looked about him for the lamp he had left there. $([char]0x201C)Who is there?$([char]0x201D) he said. $([char]0x201C)Nobody,$([char]0x201D) said a voice.`n`nHe ran down the long dark stair and out into the garden and over the wall and away across the fields without once looking behind him until he had come to the river."
$parts = $system.Passages($story, 420); $squash = { param($t) $t -replace '\s+', '' }
Assert-Case 'long text is cut into passages that fit, rests counted, and loses nothing' ($parts.Count -gt 2 -and !$parts.Where({ $_.Ticks -gt 420 }).Count -and (& $squash ($parts.Text -join '')) -ceq (& $squash $story)) "$($parts.Ticks -join ', ')"
Assert-Case 'a cut after a sentence rests as a sentence end does, and Mr. ends nothing' (!$parts.Where({ ($_.Ends -ceq 'Sentence' -and $_.Rest -lt 36) -or $_.Text.EndsWith('Mr.') }).Count) "$($parts.Rest -join ', ')"
if ($script:failed) { "$($script:failed) failed"; exit 1 }
