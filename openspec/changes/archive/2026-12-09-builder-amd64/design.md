## Decisions

- **D1 — Buildx on GitHub-hosted Ubuntu, QEMU for the final stage.** Only `apk add` runs per
  platform; Go cross-compiles natively. Provenance off, so the index lists just the two images.
- **D2 — Rosetta is decided at runtime.** `useRosetta = config && Platform.current == arm64`,
  not `#if`: a constant `false` makes the compiler reject the Rosetta branch as never executed
  (warnings are errors). `BuildConfig.defaultRosetta` is `false` off arm64.
