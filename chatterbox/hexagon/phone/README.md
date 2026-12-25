# Chatterbox's vocoder on the phone's Hexagon chip

This makes 5.1 seconds of speech on the phone's Hexagon chip from the numbers that Chatterbox's text part left for one sentence. It checks every number against the simulator's and measures the time. The voice is Chatterbox's own built-in one.

The program asks for the chip's fast memory in pages of 4 MB, and no matrix read crosses one. The first phone test, `Chatterbox-phone-test.zip` with no number, didn't ask. Don't run that one: it can crash as the first Demucs test did.

## What you need

- The phone with the Snapdragon 8 Gen 2 (SM8550), on USB, with the Kokoro app on it
- A checkout of this repository on the PC
- PowerShell 7.4 or later

## Run it

```powershell
./Test-ChatterboxOnPhone.ps1 -Kokoroku C:\src\PowerML
```

Put your own checkout in place of `C:\src\PowerML`. The first run copies about 44 MB to the phone. Nothing plays and nothing is installed: the repository's own test runner borrows the Kokoro app for a minute or two and puts its files back afterwards.

## What comes back

- `phone-chatterbox-result.txt`: whether the numbers are right, and the times. Send back this one.
- `phone-chatterbox.wav`: the sentence as the phone made it

It runs twice: first everything in turn on one thread, then with six threads side by side. `-Jobs one` runs only the first part.

## What isn't known yet

These numbers were checked in a simulator that has no matrix unit. A stand-in did its arithmetic, modelled on Kokoro's kernels that did run on the phone. If the numbers differ on the phone, that is the first place to look. The sound carries no watermark.
