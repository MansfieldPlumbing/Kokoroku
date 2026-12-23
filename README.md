# Kokoroku

**[Kokoro-82M](https://huggingface.co/hexgrad/Kokoro-82M) speech on a phone's Hexagon DSP, about 145 times faster than real time, written in PowerShell.**

Kokoroku reads the original Kokoro weights and writes the DSP's machine code itself. On the phone there is no PyTorch, ONNX Runtime, QNN or GPU. It runs offline.

| OnePlus 11 (Snapdragon 8 Gen 2) | Speed |
| --- | ---: |
| Text to sound, a 10-minute chapter, once warm | **about 145× real time** |
| The same, first pass, still loading | 105× |

[How these were measured](docs/Research-notes.md#phone-measurements-december-23), and how fast the sound generator is alone. This is a research preview: English, tuned for one voice (Heart).

## Hear it on your phone

You need:

- a **Snapdragon 8 Gen 2** (SM8550) phone and a USB cable
- a **Windows** PC with [Git](https://git-scm.com/downloads/win) and [PowerShell 7.7](https://github.com/PowerShell/PowerShell/releases)

**1. Turn on USB debugging.** On the phone, open Settings, About phone, and tap *Build number* seven times. Then open *Developer options* and turn on *USB debugging*.

**2. Plug the phone in, unlock it,** and paste this into PowerShell 7.7:

```powershell
git clone https://github.com/MansfieldPlumbing/Kokoroku.git
cd Kokoroku
./Speak-OnPhone.ps1
```

If the phone asks whether to allow USB debugging or an install, say yes. The first run downloads what it needs, builds the app (the APK), installs it, and speaks. Later runs go straight to speaking.

**3. Say what you like, or time it:**

```powershell
./Speak-OnPhone.ps1 -Text 'The little bird flew home.'
./Speak-OnPhone.ps1 -Benchmark
```

`-Benchmark` renders about ten minutes of speech five times without playing it, checks that every pass made exactly the same sound, and prints the speed of each. The first pass or two are slower while the phone warms up. Your figure depends on the text and on how cool the phone is.

The PC builds the app and hands over the text; the phone turns the text into sound.

**Only want the APK?** `./Build-PhoneApp.ps1` builds it and prints where it is. It is signed with a key made on your PC. The app does nothing on its own yet: `Speak-OnPhone.ps1` sends it the voice and the text.

## Hear it without a phone

This works on Windows and Linux, on the ordinary processor. Expect about one to two times real time here, not the phone's speed.

```powershell
git clone https://github.com/MansfieldPlumbing/Kokoroku.git
cd Kokoroku
./Restore-KokorokuAssets.ps1
./Kokoroku.ps1 -Mode Speak -Composition Preferred -Text 'The little bird flew home.' -Out hello.wav
```

## Check it

```powershell
./Kokoroku.ps1 -Mode Qualify
```

This takes a few minutes and should end with `0 failed` on Windows. On Linux, four checks that compare exact sound bytes with Windows fail; the rest pass.

## Which phones work

| Chip | |
| --- | --- |
| Snapdragon 8 Gen 2 (SM8550) | Works |
| Snapdragon 8s Gen 3 (SM8635) | Not yet. The generator needs 7.6 MiB of the DSP's fast memory, and this chip has 4 MiB |
| Anything else | Not tried |

## If something goes wrong

- **No phone found:** use a data cable, unlock the phone, and check that USB debugging is on.
- **The phone cannot be opened:** close Android Studio and anything else that uses `adb`.
- **Install failed with a signature message:** the phone has a Kokoroku app built on another PC. Remove it from the phone and run the command again.

## Learn more

- [Research notes](docs/Research-notes.md): how it works, every measurement, and what is still open
- [Kokoroku on the phone](student/HeartOnDevice.md) and [how the front end learns](student/Learning.md)
- [PSC](https://github.com/MansfieldPlumbing/PSC), the PowerShell compiler it is built with

Kokoroku is Apache-2.0. It is built on Kokoro-82M by hexgrad, also Apache-2.0; see [NOTICE](NOTICE) and the [third-party notices](THIRD_PARTY_NOTICES.md). It is not an official Qualcomm or Kokoro release.
