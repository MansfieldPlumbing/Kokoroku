# Matched speaker observations

This is an acquisition corpus for ProceduralLearning and Columns. The stock numerical teacher produces the observations using the accepted Heart, Michael and Bella packs. Acquisition uses the embedded phonemizer from the verified Windows package, the qualified CLR stock renderer, and the existing PowerShell tensor observer.

The bounded plan has six linguistic inputs, with two inputs in each of train, development and withheld. The paired ship and cup families stay within their assigned partitions. There are short statements, questions, contrastive emphasis, punctuation, a vowel contrast and a longer sentence. Membership is assigned before capture. It applies to the input and all its arms. Keep lexical and paraphrase families in the same group when extending the plan.

## Run and resume

```powershell
./student/Invoke-SpeakerObservation.ps1 -Root $corpus -InputRepository C:/Dev/Kokoroku `
    -HeartPackage "$assets/native-voices/windows/Kokoroku.dll" `
    -Renderer "$assets/renderer-provenance/Kokoro.OfflineRender.dll"
./student/Invoke-SpeakerObservation.ps1 -Root $corpus -Mode Verify
```

Use PowerShell 7.7.1 with the release assets and the original cached model revision. `-Plan` selects a CSV with the fields in [SpeakerObservationPlan.csv](SpeakerObservationPlan.csv). `-Limit` counts newly published observations. Restart with the same recipe and plan to validate and reuse finished work. Plans can add cases to the same recipe. The bounded runner defaults to a 1 GiB blob cap. A writer lease excludes simultaneous writes. Within that lease, uncommitted `.partial` files from a previous process are removed on startup. Completed blobs are reusable even if their owning observation was interrupted.

## Observation contract

All hashes are uppercase SHA-256. Root `recipe.ref`, `inputs/<original-text-UTF8-SHA256>.ref` and `records/<observation-id>.ref` contain exactly 64 ASCII hex characters. Each points to `metadata/<SHA256>.json`, a UTF-8, no-BOM JSON payload hashed as stored. An observation ID hashes the compact, ordered UTF-8 `Request` JSON object. Property order is preserved in the record. A record becomes visible when its pointer is atomically moved into `records`, after the blobs, data sanity checks and metadata are complete. The observation digest covers the record itself. Runtime measurements live in logs outside those identities.

| Payload | Fields and relationships |
| --- | --- |
| `Kokoroku.SpeakerRecipe/1` | `ModelRevision`, `CheckpointSHA256`, `HeartPackageSHA256`, `RendererSHA256`, `VoiceSHA256` by named pack, `Sources` by relative path, `ConfigSHA256`, `PowerShell`, `CLR`, `Architecture`, `Seed`, `Speed`, `Threads`, `Dense`, `Convolution`. |
| `Kokoroku.SpeakerInput/1` | `RecipeSHA256`, `Case`, `Split`, `Group`, `Components`, `OriginalText`, `NormalizedText`, nullable `DriverProjectedText`, `Phonemes`, `StyleRow`, `Tokens`, `Lexical`. Normalization before pronunciation is NFC, trim and collapse whitespace runs to one space. `Tokens` rows are `Index`, vocabulary `Id`, and zero-based `PhoneUtf16` offset in `Phonemes`. The two boundary IDs are zero with null offsets. `Lexical` rows retain driver `Identity`, `Word`, half-open `TextStart` and `TextEnd` in normalized-text UTF-16, `Phones`, and nullable `EmissionStart` and `EmissionEnd` in the driver's phone coordinates. |
| `Kokoroku.SpeakerObservation/1` | `Request` and `Tensors`. In order, the request fields are `RecipeSHA256`, `InputSHA256`, `Kind`, `ProsodyVoice`, `AcousticVoice`, `ProsodyPackSHA256`, `AcousticPackSHA256`, `StyleRow`, nullable `ClockParent`, and nullable `ClockDurationSHA256`. Style halves both use the phoneme-count-minus-one row of their respective packs. |
| Tensor descriptor | `Stage`, `Axes`, `Extent`, `Count`, `TypeCode`, `SHA256`, `Retained`. Type codes match the stock execution store. 1 is little-endian IEEE FP32, 2 is FP64, 3 is signed Int32. `SHA256` covers the exact uncompressed bytes. Retained data is one GZip stream at `stock-activation-buffers/<SHA256>.gz`. Axes and clock belong to the consumer's descriptor, so blobs can be shared across records without losing those relationships. |

The arms have these semantics.

| Kind | Duration applied | Style halves and controls |
| --- | --- | --- |
| `Natural` | The selected speaker's own predicted 40 Hz durations | Both halves from that speaker. No clock parent. |
| `FixedClock` | Heart natural's durations for the same input | Both halves from the alternate. The predictor still runs and its natural proposals are retained. F0 and signed N are recomputed on the fixed clock. |
| `AcousticOnly` | Same Heart duration | Heart prosody with the alternate acoustic half. The retained decoder entry, F0 and signed N must match Heart. |
| `ProsodyOnly` | Same Heart duration | Alternate prosody with Heart acoustic style. The retained decoder entry, F0 and signed N must match that alternate's fixed-clock observation. |

Heart natural is the fixed reference without a duplicate Heart render. `predictor.durations` is the duration proposal. `clock.duration` is the realized clock. `clock.token_tick_edges` is the half-open prefix sum in 80 Hz ticks, including the final extent. `clock.tick_token` is the inverse mapping. Source waveforms are mono FP32 at 24 kHz, with 300 samples per tick.

| Capture seam | Stage names and geometry |
| --- | --- |
| Shared linguistic state | `albert.token_ids` [tokens], `context.albert` [tokens,768], `context.predictor_pre_style` [tokens,512], `context.text_encoder` [512,tokens]. The same bytes are linked by all arms. |
| Style entry and learned adaptation | `speech.style` and `speech.prosody_style` [128]. `predictor.initial_style_input` [tokens,640] reconstructs the exact first concatenation using stock `AppendStyle`. `predictor.module.text_encoder.lstms.{0,2,4}` captures [tokens,512] immediately before adaptive layer normalization. The corresponding `{1,3,5}.fc` vectors are the projected affines. `predictor.text_encoder.{0,1,2}.post_norm` captures [tokens,512] after adaptation. `predictor.duration_features` holds [tokens,640] after the final concatenation. |
| Predictor and decoder | Duration head and projection, `predictor.aligned` [640,40 Hz frames], `predictor.shared_channels` [512,40 Hz frames], `predictor.module.F0_proj` and `predictor.module.N_proj` [1,80 Hz ticks], `text_encoder.aligned` [512,40 Hz frames], decimated `decoder.module.F0_conv` and `N_conv`, decoder entry `decoder.module.encode.norm1.input` [514,40 Hz frames], first residual sum, and `decoder.generator_input` [512,80 Hz ticks]. |
| Normalization and generator | All 12 predictor, 10 decoder and 48 generator AdaIN parameter vectors. The eleven contiguous channel blocks are mean, variance, standard deviation, epsilon-adjusted standard deviation, projected gamma, beta, gamma with the identity offset, learned normalization weight, learned normalization bias, ideal scale and ideal offset. Also retained are source F0, seeded uniform draws, source excitation and waveform. Large harmonic and extra draw streams retain their exact type, geometry and digest. Recreate those two streams with stock `New-OfflineDraws`, recipe seed and the record's valid sample count. |

The allowlist targets handoffs, normalization and output consequences. It omits full attention, recurrent gate traces and generator convolution intermediates. The stock observer remains able to recapture those for targeted queries. GZip compression is lossless. No evidence is quantized.

## Independent access

The existing Providence stock dispatch requires a source-owned teacher execution with native clocks. This corpus has its own explicit input and clock parent because it does not own a human or Zira pair. `Read-SpeakerTensor` uses the same typed `StudentStockActivation.Read()` and GZip contract. Its rows and coordinates can be projected for Columns without inventing an alignment. The `Export-Columns.ps1` experiment reads exact channels before deriving its own token projections. A consumer of this corpus can make that projection from the retained text tensor and tick edges and keep the input, observation and tensor digests as its source references.

```powershell
Import-Module ./student/SpeakerObservation.psm1
$id = (Get-ChildItem "$corpus/records" -Filter '*.ref' | Select-Object -First 1).BaseName
$observation = Open-SpeakerObservation $corpus $id
[float[]] $field = Read-SpeakerTensor $corpus $observation.Tensors['decoder.generator_input']
[int[]] $edges = Read-SpeakerTensor $corpus $observation.Tensors['clock.token_tick_edges']
$metadata = Read-SpeakerMetadata $corpus "$corpus/records/$id.ref"
```

## Pilot receipt

The [durable corpus](C:/Dev/Kokoroku-Heart-release-assets/speaker-observations/corpus) contains 34 observations over six inputs. There are 18 natural, 12 fixed-clock and four single-component observations. Its recipe digest is `D686DB2BFB339D82C4CA70F22DA6FEE17F81708A47970E71B01AAA5CBA540505`. The [input index](C:/Dev/Kokoroku-Heart-release-assets/speaker-observations/inputs.csv), [token coordinates](C:/Dev/Kokoroku-Heart-release-assets/speaker-observations/tokens.csv), [observation index](C:/Dev/Kokoroku-Heart-release-assets/speaker-observations/observations.csv) and [tensor links](C:/Dev/Kokoroku-Heart-release-assets/speaker-observations/tensors.csv) are flat views over the corpus, with the original digests intact.

On all six inputs, padded token IDs, PL-BERT, the projected predictor input and unaligned text encoding were byte-identical across the three voices. The natural durations, F0, signed N, decoder field and waveform differed from Heart for both alternates on every prompt. Michael took more ticks and had lower mean F0 than Heart on all six. Every natural observation contained both negative and positive N. On the longest input, Heart, Michael and Bella took 516, 592 and 558 ticks respectively. Their mean raw F0 values were 139.90, 77.35 and 144.54 Hz. Across the 12 fixed-clock comparisons, duration and aligned text stayed identical while both curves, the field and the waveform changed. Field RMSE ranged from 0.797 to 1.307.

On the development cup prompt, both acoustic-only runs preserved Heart's predictor state, F0, signed N and decoder entry byte for byte. The generator input still changed. With the Heart clock held for both interventions, the field differences from Heart were as follows. [Paired differences for all six inputs](C:/Dev/Kokoroku-Heart-release-assets/speaker-observations/paired-differences.csv)

| Intervention | Alternate | F0 RMSE, Hz | Signed N RMSE | Generator field RMSE |
| --- | --- | ---: | ---: | ---: |
| Acoustic only | Michael | 0 | 0 | 0.937 |
| Acoustic only | Bella | 0 | 0 | 0.636 |
| Prosody only | Michael | 79.662 | 2.052 | 0.793 |
| Prosody only | Bella | 43.239 | 2.799 | 0.907 |

Verification reopened all 34 records and checked 3,041 distinct retained buffers. An independent stock replay reproduced all three random draw hashes for all 34 observations at 17 distinct sample counts. The interruption receipt records a terminated process during Michael's observation, after the GZip count rose from 107 to 113 and before the second observation was published. Restart acquired the remaining 33 and preserved the first record reference. A subsequent run reused all 34 and created zero records. Isolated fault copies rejected a well-formed GZip with wrong payload bytes, a valid metadata pointer swapped between observations, and an attempted partition change. The faults left the sealed corpus untouched. [Interruption and restart](C:/Dev/Kokoroku-Heart-release-assets/speaker-observations/interruption.txt) · [Verification](C:/Dev/Kokoroku-Heart-release-assets/speaker-observations/verify.log) · [Reuse](C:/Dev/Kokoroku-Heart-release-assets/speaker-observations/reuse.log) · [Faults](C:/Dev/Kokoroku-Heart-release-assets/speaker-observations/faults.log) · [Draw replay](C:/Dev/Kokoroku-Heart-release-assets/speaker-observations/draws-replay.log)

The corpus occupies 113,625,891 bytes of file content including its recipe. The 3,706 tensor references include 68 digest-only draw references. Before compression, retained logical payloads sum to 152,974,160 bytes. Deduplicated raw payloads sum to 125,532,548 bytes. Selecting the 109 observed stages per record retained the required seams without carrying the full historical 731-stage trace. In this pilot the two large draw arrays alone would add 90,816,000 logical bytes before deduplication and compression.

The shipping sources and package retained their accepted identities. A fresh run passed the six Student reference cases and all 30 tensor comparisons. Both established Heart prompts also reproduced their full WAV hashes. [Heart tensor receipt](C:/Dev/Kokoroku-Heart-release-assets/speaker-observations/heart-regression.log) · [Heart WAV receipt](C:/Dev/Kokoroku-Heart-release-assets/speaker-observations/heart-wavs.log)

### Measured cost and scaling

The Windows x64 host was an Intel i7-1185G7 with PowerShell 7.7.1, the accepted `e613146` numerical source, the pinned CLR renderer, four threads, seed 17 and Direct convolution. Per-observation time includes traced stock inference, tensor capture, validation and publication. The 262.47 s sum excludes process launch, stock module initialization, the interrupted attempt, and post-run verification. It covers 94.60 s of generated audio. The resumed operation reported 256.83 s wall time including module initialization, reuse and validation. It restarted after the first Heart record. A fresh verification took 4.63 s, and reusing the whole plan in acquisition mode took 3.57 s after the input and asset checks.

| Acquisition policy | Observations/min | Stored bytes/observation | Stored bytes/matched input | 1,000 inputs, GB / capture hours | 10,000 inputs, GB / capture hours |
| --- | ---: | ---: | ---: | ---: | ---: |
| Three natural arms | 6.93 | 4,005,278 | 12,015,833 | 12.02 / 7.21 | 120.16 / 72.14 |
| Pilot mix with fixed clock and sampled components | 7.77 | 3,341,891 | 18,937,382 | 18.94 / 12.15 | 189.37 / 121.51 |

Storage estimates sum referenced GZip and index bytes using decimal GB. Capture-hour estimates extrapolate the measured serial per-observation time. Both assume this six-input length mix, the same intervention rate, the measured deduplication and the same host. They exclude free-space headroom, staging, filesystems and backups. No larger acquisition was started. [Scaling data](C:/Dev/Kokoroku-Heart-release-assets/speaker-observations/scaling.csv)
