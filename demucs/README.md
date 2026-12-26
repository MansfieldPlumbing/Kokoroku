# Six-stem Demucs v4 in PowerShell

Splits a song into drums, bass, other, vocals, guitar and piano. PowerShell 7.5 or later is all it needs: no Python, no ONNX, no runtime to install.

```powershell
./Make-Demucs.ps1            # downloads the authors' weights (55 MB) and writes demucs-6s.safetensors (111 MB)
./Split-Song.ps1 song.wav    # writes six WAV files into a folder beside the song
```

`Split-Song.ps1` reads 44.1 kHz stereo WAV files by itself. For anything else it uses ffmpeg, if you have it.

The model is Hybrid Transformer Demucs by Simon Rouard, Francisco Massa and Alexandre Défossez at Meta. They designed it and trained it. Only the PowerShell is new.

**The weights are not free for every use.** The authors [write](https://github.com/adefossez/demucs#license) that the licence of the weights is not clear, and that this six-stem model "was trained only on Meta internal dataset, which likely means CC-NC-BY license", so non-commercial. That covers `demucs-6s.safetensors` too, because it is made of those weights. Neither file is in this folder. You make yours yourself.

## Everything that went in

| What | Version | Fingerprint (SHA-256) | Licence | Used for |
|---|---|---|---|---|
| [Weights, `5c90dfd2.safetensors`](https://huggingface.co/adefossez/HTDemucs-6s) | revision `3c5ee47`, 2026-08-31 | `d2a1745f0744721f6b8ca5bf469b67c651ea5ed1b52998cab033b2158609d411` | Not clear, likely non-commercial | Downloaded by `Make-Demucs.ps1` |
| [Demucs source](https://github.com/adefossez/demucs), files below | commit `829d21890023800713e5dd231c67e43ecc06069b` | below | MIT, Copyright (c) Meta Platforms, Inc. and affiliates | Read, for the layer sizes and their order. No code copied |
| [The paper](https://arxiv.org/abs/2211.08553) | arXiv 2211.08553 | | | Credit and background |
| PowerShell and the .NET inside it | 7.5 or later | | MIT | Runs it |

| Source file read | Fingerprint (SHA-256) |
|---|---|
| `demucs/htdemucs.py` | `3722fcb79f4f9e44b0435131be03490e5ae21729a70d0c2af491b85be648d951` |
| `demucs/hdemucs.py` | `74dd438c505fafcfa514785d3c2c4d5f9ff638bfd490f5e150811657b5572b0c` |
| `demucs/demucs.py` | `7dc4bb8dd632079a459ad53d287a4a3505e55365142fee1b4b30c4247b920974` |
| `demucs/transformer.py` | `d99b3706f590397382abed1da384c539805c8fc3a0abb6f6ac79e711649c6f8d` |
| `demucs/spec.py` | `b9cde97eda415aa026bc3120adca356492e6a338133103a1ef4ebeecb12b16fe` |
| `demucs/apply.py` | `5a7a379ff5a554537ac32aa6f5af558ae137ee745ada2fbef843008b914eda8f` |

General methods, written out here from their formulas: the Hann window, the Stockham form of the fast Fourier transform, overlap-add, exp by a power of two and a short series. The curve used for GELU is fitted by `Make-Demucs.ps1` itself, so there is no table of numbers from elsewhere.

Written by Claude, an AI, for [MansfieldPlumbing](https://github.com/MansfieldPlumbing). Two earlier, unpublished PowerShell versions of this model from the same author were read first. This one is new code, and nothing was copied from them.

## Check it yourself

**The same file every time.** Put `Make-Demucs.ps1` alone in an empty folder and run it. It checks the download against the fingerprint above, and then checks what it made. The result must be, byte for byte,

```
demucs-6s.safetensors  91dc89cbe2dfe1b2de4b1f64e4717d33edfe4a465d71bd2b0a4b76d33a490d67
```

If it isn't, the script stops with an error. Sines and exponentials are worked out with plain arithmetic, because the ones in an operating system can differ in the last digit.

**The right arithmetic.** `./Test-Demucs.ps1` works out every kind of layer a second time from the authors' own file, with the textbook formula in 64-bit numbers and slow, plain PowerShell, and compares. It takes under a minute.

**What this does not show.** The result has not been compared with the authors' own program, because that needs Python. The order in which the layers are joined follows their source as read, and the test doesn't cover it.

One known difference: the authors' command line shifts the song by a random amount before splitting, so its output changes from run to run. This doesn't, so the same song gives the same stems.

## Acknowledgement

Thanks to the [Mixxx](https://mixxx.org) project for making me realize any model's graph can be fused.

This version uses a different method and none of their code. It goes between sound and spectrogram with an ordinary fast Fourier transform, where theirs uses large convolutions with sine and cosine tables. Their code was not opened for this. Claude had seen a short description of it beforehand, so this isn't called a clean-room version.
