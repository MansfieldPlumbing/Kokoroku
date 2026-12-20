# Recovering Heart's acoustic field

The Windows stock generator and shipping Student were held at `b386fd5`. The [entrance](Invoke-HeartFieldInvestigation.ps1) evaluates both a PSC-compiled compact correction and a recovered stock decoder driven by Student's text state. Neither is wired into the shipping launcher.

## Independent evidence

The [qualification text](HeartFieldQualification.csv) was written and hashed before fitting. Its SHA-256 is `79EDFE0062D2ED32F82D740F3EEF348DA2B31552F61A48BEC4148F23F290FAA9`. The three inputs cover a short statement, a question and a longer list with internal pauses. Three new Heart observations were captured with the existing stock acquisition. Only the three earlier short substitution cases supplied the 486 training ticks. The previous harbor prompt and the three new prompts supplied no fitting arrays. The experiment preserves all 512 channels at every 80 Hz tick, as well as each control and style operand. The stock renderer checks the three retained stock PCM identities. [Acquisition receipt](C:/Dev/Kokoroku-Heart-release-assets/heart-field-investigation/acquire.log)

## What Student's field leaves out

Student uses a sparse per-output affine sum over an already rich input row. It includes token context, cubic phase, parity, F0 and signed N, curve differences at ±1 and ±4 ticks, and text-state differences at ±4 ticks. Those terms enter a single affine mapping.

The original decoder first learns two separate stride-2 filters for F0 and N. It joins them with the aligned 40 Hz text channels. An encode block and four decode blocks mix channels and adjacent frames. Each block uses two live style-conditioned normalization sites, leaky activations, two time convolutions and a residual path. The decode stack repeatedly receives the projected text skip and both conditioned controls. The final block combines a depthwise transposed convolution and a nearest-neighbor shortcut to reach 80 Hz. This provides repeated nonlinear interactions, channel mixing and data-dependent utterance normalization upstream of the field. Student's one-stage affine projection has no equivalent cascade or live normalization feedback.

Two controls distinguish temporal support from utterance scope. In the fresh garden list, the same small perturbation changed the first 128 text channels of frame 8. Duration, both controls and style stayed fixed. Replaying the original ten AdaIN levels first reproduced the unperturbed decoder exactly. With those levels frozen, the perturbation affected ticks 0–35 and no elements in the tail from tick 80. With live levels it affected ticks 0–357, including 142,336 tail elements with RMSE 0.377. This demonstrates scope for that intervention. Its contribution cannot be inferred from a local time-window feature alone. [Perturbation receipt](C:/Dev/Kokoroku-Heart-release-assets/heart-field-investigation/final/scope.csv)

Within-pair differences account for 42.6–45.6% of the baseline's full squared field residual across the three prompts. Token starts and ends have higher RMSE on the two short prompts and slightly lower RMSE on the list. The original [Columns kernel](C:/Dev/ProceduralLearning/student/StudentColumnKernel.ps1) projected the same full-resolution residual into global, phase/parity, token and joint token–phase groups. Joint grouping reduced RMSE on both short prompts and raised it on the list from 1.580 to 1.715, with 101 ticks in unseen groups. Token phase carries information, but the group means failed to transfer consistently. These projections leave the underlying fields and coordinate ownership intact. [Pair and transition measures](C:/Dev/Kokoroku-Heart-release-assets/heart-field-investigation/final/coordinates.csv) · [Columns results](C:/Dev/Kokoroku-Heart-release-assets/heart-field-investigation/evaluation/columns.csv) · [Columns probe](C:/Dev/Kokoroku-Heart-release-assets/heart-field-investigation/Probe-Columns.ps1)

## Working candidates

- **Compact correction.** The two-term affine control tests a channel's level and gain. Ten terms add local paired-tick contrast, a same-parity neighbor contrast, phase, transition, F0, signed N and one field–N interaction. Four further terms add utterance mean and cross-channel summaries. The groups are exploratory contiguous channel bands. Ridge fitting uses FP64 accumulation and saves FP32 coefficients. The full correction adds 28,672 bytes of coefficients and a 6,144-byte PSC assembly. The [compiled parity check](C:/Dev/Kokoroku-Heart-release-assets/heart-field-investigation/compiled-parity.log) compared the accumulator, solve and emitted field byte-for-byte against the typed PowerShell class on a controlled fixture.
- **Recovered decoder.** Align the first 512 channels of Student's encoded state on the chosen duration clock and run the original decoder with live normalization. It uses shared stock weights and retains the original generator. This exercises the combined decoder relationship. The intervention does not assign the recovered accuracy to a single convolution or normalization site. It needs 72 stock decoder tensors totaling 134,434,720 raw bytes of checkpoint coefficients, excluding the already shared generator and runtime workspace. [Coefficient inventory](C:/Dev/Kokoroku-Heart-release-assets/heart-field-investigation/final/decoder-storage.csv)

Both candidates were rendered with exact stock controls and from normalized text using Student's own controls. The latter uses a clock-matched stock decoder driven by the stock text state as its numerical field reference. Independent stock-natural audio remains available for comparison.

| Text | Exact stock controls | Student's own controls |
| --- | --- | --- |
| The glass is beside the lamp. | [Play](C:/Dev/Kokoroku-Heart-release-assets/heart-field-investigation/final/glass/listen-stock.wav) | [Play](C:/Dev/Kokoroku-Heart-release-assets/heart-field-investigation/final/glass/listen-student.wav) |
| Did you leave the keys by the door? | [Play](C:/Dev/Kokoroku-Heart-release-assets/heart-field-investigation/final/keys/listen-stock.wav) | [Play](C:/Dev/Kokoroku-Heart-release-assets/heart-field-investigation/final/keys/listen-student.wav) |
| After lunch, we washed the dishes, swept the floor, and went outside. | [Play](C:/Dev/Kokoroku-Heart-release-assets/heart-field-investigation/final/garden/listen-stock.wav) | [Play](C:/Dev/Kokoroku-Heart-release-assets/heart-field-investigation/final/garden/listen-student.wav) |

The order is stock natural, baseline on the listed clock, 14-term correction, and recovered decoder. All four clips keep FP32 samples. The playlists insert 600 ms between clips. Audio playback was unavailable in this review channel, so audible preference remains to be judged.

### Held-out results and cost

| Prompt | Exact stock controls, Student → compact → recovered RMSE | Student controls, Student → compact → recovered RMSE |
| --- | --- | --- |
| Glass | 1.616 → 1.533 → 0.645 | 1.617 → 1.539 → 0.554 |
| Keys | 1.565 → 1.517 → 0.702 | 1.562 → 1.516 → 0.767 |
| Garden | 1.580 → 1.609 → 0.818 | 1.586 → 1.610 → 0.852 |

The recovered relationship reduces field RMSE by 48–60% with exact stock controls and 46–66% with Student controls. The compact version improves the short cases slightly and regresses on the long case. The smaller affine and ten-term controls also fail to improve all three. This pilot found no material, consistent improvement within the Student field budget.

On the Windows i7-1185G7 host with PowerShell 7.7.1, the nine-call warm medians for Student's field projection were 52.3, 74.4 and 148.1 ms for glass, keys and garden. The additional compact correction took 7.3, 12.4 and 24.9 ms. The recovered decoder took 234.0, 308.8 and 347.9 ms in single exact-stock-clock measurements, including alignment and decoder invocation. Those decoder timings were captured separately from the projection medians. [Warm benchmark](C:/Dev/Kokoroku-Heart-release-assets/heart-field-investigation/final/benchmark.csv)

The text-to-PCM timings for shipping Student on its own controls were 2.99, 6.84 and 7.93 s. The recovered path took 6.02, 7.54 and 6.82 s. These single warm-session measurements include pronunciation, Student controls and the same generator, and exclude WAV writes. The recovered prototype also computes the original Student field before replacing it. Host variation obscures the incremental costs in these end-to-end samples. The separate field measurements and exact coefficient inventory establish the budget difference.

The smallest next recovery experiment is to preserve the live-normalization and temporal channel-mixing relationship in a bounded decoder subgraph. Use the frozen-level intervention to check scope and compare against the recovered decoder with the same Student text state. The current compact correction and coordinate-group offsets give cheaper controls for that test.

## Reproduce

Under Windows PowerShell 7.7.1, use the qualified PSC `8b172f98` and the pinned original renderer and Heart package.

```powershell
& $psc -SourcePath ./student/HeartFieldCandidate.ps1 -ClassName HeartFieldCandidate `
    -DeclarationsOnly -Deterministic -OutputPath $candidateDll
./student/Invoke-SpeakerObservation.ps1 -Root $freshCorpus -Plan ./student/HeartFieldQualification.csv `
    -Voices af_heart -NaturalOnly -InputRepository $inputs -HeartPackage $heartDll -Renderer $rendererDll
./student/Invoke-HeartFieldInvestigation.ps1 -Root $newEvidence -CandidateAssembly $candidateDll `
    -TrainingEvidence $priorSubstitutions -FreshCorpus $freshCorpus -FrozenPlan ./student/HeartFieldQualification.csv `
    -HeartPackage $heartDll -Renderer $rendererDll -InputRepository $inputs
```

The [full metric table](C:/Dev/Kokoroku-Heart-release-assets/heart-field-investigation/final/metrics.csv), [operand hashes](C:/Dev/Kokoroku-Heart-release-assets/heart-field-investigation/final/evidence-sha256.csv), [training input hashes](C:/Dev/Kokoroku-Heart-release-assets/heart-field-investigation/final/training-sha256.csv) and [artifact identities](C:/Dev/Kokoroku-Heart-release-assets/heart-field-investigation/final/artifacts.csv) preserve the measurements. The [existing Student gate](C:/Dev/Kokoroku-Heart-release-assets/heart-field-investigation/regression.log) passed all 30 reference comparisons.
