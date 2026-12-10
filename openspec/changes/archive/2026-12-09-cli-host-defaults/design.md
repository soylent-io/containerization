## Decisions

- **D1 — depend on the fork's release tag.** `container` built against the fork with no source
  change (debug, 591 s), so `scVersion` is the fork's `0.59.0-multiarch.1`. `CZ_VERSION` is that
  string, which is why the init image tag and the fork's release tag are the same.
- **D2 — kernel defaults by `#if arch`.** `KernelConfig` keeps one URL, path and digest per arch;
  x86_64 takes the `-debug` bzImage, the counterpart of upstream's arm64 `-debug` vmlinux.
  Digest of `kata-static-4.3.1-amd64.tar.zst`:
  `sha256:1463a2b86845f4d3d8e87f2f764ec59856fc0fee3520967a79ade32762be2e97` [v: sha256sum].
- **D3 — images from the forks on every arch.** The fork's dependency version names its own
  images; Apple publishes no `0.59.0-multiarch.1`. Same for the builder (B4).
