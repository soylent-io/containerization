## Decisions

- **D1 — GitHub-hosted Linux only.** Creating and pushing the image boots no VM, and `cctl`
  builds on Linux; so no Mac runner is needed.
- **D2 — `cctl` alone.** `cctl rootfs create` takes one `--platform-string` per rootfs and
  makes one index (the commit of upstream PR apple/containerization#1043, cherry-picked), so
  the workflow creates and pushes the multi-arch tag with `cctl`; no Docker, no helper tags.
- **D3 — tags.** `<version>` is the only tag. Fork releases are `<upstream version>-multiarch.N`
  (e.g. `0.59.0-multiarch.1`), for the git tag and the image: the fork already has upstream's
  plain git tags. Chosen for now (2026-12-09); `-soylent.N`, the usual vendor-suffix form, was
  the alternative.
- **D4 — no runc**, as upstream's published image.
- **D5 — caches on the default branch.** `intel-host` is the fork's default branch; a push to
  it builds without publishing and saves the SwiftPM caches (`vminitd/.build` per arch, `.build`
  for `cctl`), keyed by Swift version and `Package.resolved`, then sources. Tag runs can only
  restore caches from their own ref or the default branch. `cctl` builds in its own job, beside
  the guest builds. The Static Linux SDK is cached per arch at a fixed path
  (`SWIFT_SDKS_PATH`) and `git restore-mtime` resets sources to their last-commit time, so
  the restored builds stay valid (F-cache-sdk-mtime).
