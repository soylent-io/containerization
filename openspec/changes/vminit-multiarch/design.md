## Decisions

- **D1 — GitHub-hosted Linux only.** Creating and pushing the image boots no VM, and `cctl`
  builds on Linux; so no Mac runner is needed.
- **D2 — `cctl` alone.** `cctl rootfs create` takes one `--platform-string` per rootfs and
  makes one index (the commit of upstream PR apple/containerization#1043, cherry-picked), so
  the workflow creates and pushes the multi-arch tag with `cctl`; no Docker, no helper tags.
- **D3 — tags.** `<version>` is the only tag. Fork versions carry a suffix (e.g. `0.59.0-multiarch.1`) so
  they never collide with upstream's.
- **D4 — no runc**, as upstream's published image.
- **D5 — caches on the default branch.** `intel-host` is the fork's default branch; a push to
  it builds without publishing and saves the SwiftPM caches (`vminitd/.build` per arch, `.build`
  for `cctl`), keyed by Swift version and `Package.resolved`, then sources. Tag runs can only
  restore caches from their own ref or the default branch. `cctl` builds in its own job, beside
  the guest builds.
