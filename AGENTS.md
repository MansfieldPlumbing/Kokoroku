# Kokoroku

- Listen to Scott. Follow applicable NIST standards.
- PowerShell is our SDK and runtime. Author shipping logic in typed PowerShell and compile through PSC. Preserve STS contracts. Do not add C#, Python, PyTorch or a second compiler to the shipping path.
- Ship speech from arbitrary text. The target is one `Kokoroku.ps1` and one managed `Kokoroku.dll` per platform. Preserve the working Heart audio while closing gaps. A target is not a claim that we already meet it.

## The generator

- The Hexagon generator stays depth-first and is the same generator on every device. Do not change its schedule, arithmetic or layout to make room for a smaller chip, and do not swap in a layer-first or approximate generator.
- Open work, 4 MiB VTCM phones such as the SM8635 (Hexagon v75, moto razr 2024+): the program loads, but the generator asks for 7.6 MiB of VTCM and the smallest layout from existing settings is 5.4 MiB. Support needs a 4 MiB layout of the same generator with identical audio, qualified against the PC, and only with Scott's go-ahead. `tools/Invoke-GeneratorTailProbe.ps1 -Soc SM8635` and `student/Invoke-HeartUtterance.ps1 -Soc SM8635` already target that chip.

## Testing the generator

- Judge a candidate on text Scott can choose, end to end: `student/Invoke-HeartUtterance.ps1 -Text ... -GeneratorAssembly ...` with a Kokoroku pair built from the current `Kokoroku.ps1`. A whole chapter covers every window length. Check its PCM against the control's before timing counts.
- The lighthouse fixture is retired. Do not test against it or play it.
- `tools/Invoke-GeneratorTailProbe.ps1` plays its PCM unless given `-Silent`. Pass `-Silent`, and `-ExpectedPcmSHA256` for anything that may change output, so wrong audio never reaches the speaker.
- Keep experiments as patches in `tools/experiments/generator-throughput-20261119/` with `parents.json`. Do not promote one to the default without Scott. Bank every gain that stacks; keep an either/or as a preserved specimen.
- The packer, scheduler and emitter are shared infrastructure, meant for other models on Hexagon. Fix them there, not in one kernel.
- A vector load or store also occupies one of the four HVX units. The shipping generator has 180 packets that break this; restore an independent assembler check (the pinned `hexagon-llvm-mc`) before a release.
- Results so far: `docs/results/generator-150x-study-sm8550-20261221.md`.

## Start with the actual checkout

1. Check `git status --short --branch`, `git rev-parse --show-toplevel HEAD` and `git worktree list --porcelain`. Identify the requested branch, uncommitted work and existing assets before editing. Never assume the current directory, main and the latest working candidate coincide.
2. For Heart, check for `codex/heart-preview` and `student/HeartOnDevice.md`. The candidate has lived in a separate worktree with uncommitted source. If absent, identify the revision you can verify. Never overwrite local work, switch someone else's branch or silently substitute an older implementation.
3. Follow the requested operation from its caller to the code and resources it actually uses. Read the nearest existing test and result first. If Scott recalls a faster or working path, check history and artifact identity before rebuilding or benchmarking.

## Where to look

| Responsibility | Start here |
|---|---|
| Desktop release | `student/HeartConsole.ps1` and `student/Export-HeartConsole.ps1`. Edit renderer and preview operations in `Kokoroku.ps1`, then regenerate the console. The older decoder imports the shared operations. |
| Student | `Kokoroku.ps1` owns the shared frontend and typed numerical kernels. `student/Build-StudentAcousticField.ps1` shows PSC integration. |
| Model and packaging | `student/percepts/Heart.psd1` and `Build-HeartPercepts.ps1`. Preserve acquired coefficients, witness data, hashes and reference audio. Never assume ignored build assets are disposable. |
| Android candidate | `student/HeartOnDevice.md`, `student/Invoke-HeartUtterance.ps1` and `student/Test-HeartOnDevice.ps1` when present. Trace through `tools/Invoke-GeneratorTailProbe.ps1` into `src/runspace/KokoroGeneratorTailProbe.ps1`. |
| Resident generator | `docs/results/generator-coreclr-residency-sm8550-20261120.md`. Verify the managed generator, resident payloads and shared workspace in the receipt. A warm session still invokes FastRPC. |

## Use PSC economically

Use a clean PowerShell 7.7 session and the matching PSC revision. For relationships start with one file, reuse the retained project and refresh after edits. Example from the Heart root with PSC beside the checkout (adjust its path as needed).

```powershell
$psc = & ../PSC/PSC.ps1 -Mode Api
try {
    $project = $psc.EnterProject((Resolve-Path ./Kokoroku.ps1).Path)
    $unit = $psc.SelectUnit('ConvertTo-StudentHeartInput')
    $unit.Callees() | Select-Object To, Resolution, Reason
} finally { $psc.CloseSession() }
```

Follow bound edges. Check unresolved calls against generated bindings, delegates and loading sites before declaring code unused. Respect PSC's own AGENTS.md when inspecting PSC. Report compiler friction with the smallest reproducer to Scott for PSC Astra. Continue independent product work.

## What counts as done

- Extend the existing path. Keep acquisition and qualification outside deployment. Avoid parallel implementations, new harnesses and broad cleanup unless the task requires them. Preserve a reference until its replacement passes.
- Share arithmetic and layout contracts across targets. Preserve wide FP32, signed N, accumulation order and explicit insufficient-data behavior. For changes to precision, excitation, style, padding or rounding, state which outputs may change. Keep exact and approximate results separate.
- For frontend changes run `student/Test-StudentAcousticField.ps1` against the uncalibrated baseline when available. For a generator comparison, regenerate inputs from text and check packed bytes, style coefficients, noise draws and valid sample counts. Matching inputs alone cannot establish PCM or listening parity.
- Label timings by device, revision, input, cold/warm state and measured boundary. Separate DSP, host invocation and text-to-PCM. Never add nested times or present prepared inputs, hybrid estimates or historical receipts as live end-to-end results.
- Verify the requested path. State what ran, what remains blocked and the next concrete action. Update the existing handoff for material changes. Keep reports short. Do not publish without Scott's authorization.
