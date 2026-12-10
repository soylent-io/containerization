## Decisions

- **D1 — x86_64, not universal.** Universal binaries would need the arm64 and x86_64
  `cluster-shim` and init image in one package, and Apple already ships arm64. An x86_64
  package keeps upstream's arm64 release as it is.
- **D2 — package on GitHub's `macos-15-intel`.** All builds run on GitHub-hosted runners; the
  self-hosted Intel Mac only runs VMs (B6). The image's newest Xcode (26.3) has an older Swift,
  so the job installs the swift.org toolchain (6.3.3, as upstream) and uses Xcode's SDK;
  toolchain and `.build` are cached, with mtimes restored. A first try on the self-hosted runner
  found no valid signing identity as `ghrunner` (F-runner-ca).
- **D3 — version `<upstream>-multiarch.N`.** Same scheme as the images (B2 D3); `RELEASE_VERSION`
  sets the CLI's version string.
