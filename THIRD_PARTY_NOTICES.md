# Third-party notices

Repository code is Apache-2.0; see `LICENSE` and `NOTICE`. A released APK must
carry notices for the exact components it contains.

| Component | License | Role |
| --- | --- | --- |
| Kokoro-82M source, weights and voices (hexgrad) | Apache-2.0 | Pinned stock model. The voice packs and the generator tensors derived from the weights are kept in parts under `assets/`. |
| Moby Pronunciator (Grady Ward) | Public domain | Readings in `student/percepts/pronunciation/readings.tsv`. |
| Open English WordNet 2025, derived from Princeton WordNet | CC BY 4.0 and the WordNet License | Readings, senses and words of definitions in the same table. Changed: selected, converted to Kokoro phones and counted. |
| Wikipedia Homograph Data (Google) | Apache-2.0 | Counts of neighbouring words in the same table. |
| Misaki `us_gold` and `us_silver` dictionaries (hexgrad) | Apache-2.0 | Corrected pronunciations in the same table and in `student/word-corrections.csv`. |
| Pwsh Android host (MansfieldPlumbing/Pwsh) | See `NOTICE` | Base APK and build functions, pinned by revision in `lib/manifest.json`. |
| PSLowering (MansfieldPlumbing) | Pinned by commit in `lib/manifest.json` | Lowers the encoder and numeric kernels to IL at build time. |
| Hexagon SDK toolchain (Qualcomm) | Qualcomm terms | Optional independent assembly check of emitted instructions during development. Not a build or runtime dependency. |
