# Choosing a voice

An app lists the voices and picks one with the system it already has open:

```powershell
$system = ./Kokoroku.ps1 -Mode Api -Composition Preferred
$system.Choices()                        # Name, Label, GainDb, InUse
$alloy = $system.With(@{ Voice = 'af_alloy' })
```

- Show `Label`, keep `Name`. Heart comes first and is the default.
- `Choices` offers a voice only when it is calibrated, accepted by ear (`Heard` in `Kokoroku.psd1`) and its pack is here. In a packed system the pack, for example `af_alloy.pt`, lies beside `Kokoroku.ps1` and `Kokoroku.dll`. The calibration is inside the assembly.
- `GainDb` belongs on the phone generator's sound: multiply the PCM of that voice's passages by 10^(GainDb/20). Nothing here applies it. Without it Alloy is 1.7 dB louder than the original. The CPU generator measures its own levels, so its sound takes no gain.
- Pitch height and generator levels need nothing from the app. The height is applied where the text is read. `Get-KokorokuGeneratorCoefficients` knows the voice by its row, so levels follow it from passage to passage.

## What a calibration is

The model behind `heart-levels.f32` never sees the voice, so every voice used to get Heart's levels and most came out muffled, tinny or too quiet. A calibrated voice has one entry under `VoicePacks.Calibrated`:

| Field | What it is |
|---|---|
| `Label` | The name to show |
| `Height` | Its middle pitch over Heart's 194.3 Hz |
| `File`, `SHA256` | Its own constant for the levels model, 78 KB |
| `GainDb` | What brings the phone's sound to the original's loudness |
| `Heard` | Who accepted it by ear, when and on what. Leave it out until then: the voice can be selected for a test, and `Choices` does not offer it |
| `Open` | What is still unknown |

## Adding one

1. Measure its levels and height on the PC with `Measure-VoiceLevels.ps1` (assets, `voices-eq`), about two and a half minutes a voice.
2. `./student/Export-VoiceLevels.ps1 -Voice af_nova -Measured <assets>/voices-eq` writes `student/voices/af_nova.f32` and prints its digest. `*.f32` is ignored by git, so add it with `git add -f`.
3. Add the entry, without `Heard`. Make a clip on the phone and match its loudness for `GainDb`.
4. Once it is accepted by ear, add `Heard`.

`tools/Test-Voices.ps1` checks every entry.

## What is known

- Alloy, 2026-12-23: the export reproduces the constants of the accepted clip bit for bit, and all six of its passages get the same coefficients as in that phone run.
- That run set levels once per passage. The live generator sets them every 1.6 s from the pitch around, and Alloy has not been heard that way.
- Only Alloy has shown that this recipe is enough. Timing and melody are Heart's for every voice.
