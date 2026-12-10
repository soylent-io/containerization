## Decisions

- **D1 — VMs only on the self-hosted Intel Mac.** GitHub's `macos-15-intel` exposes VT-x and
  boots a Linux VM, but running the integration suite there got Actions disabled for the
  repository (F-hosted-vz). Hosted runners build and run unit tests; the self-hosted runner
  runs the integration suite.
- **D2 — `.build` cache key includes the runner image.** The `macos-15-intel` pool mixes image
  versions with different SDKs, and a cache built on one image recompiles everything on another
  (F-release-rebuild). Keyed by `$ImageVersion`, a release rebuild on the same image takes 219 s
  instead of 948 s.
- **D3 — kernels outside the forks.** `0.60.0-multiarch.2` published kernels built from
  `kernel/config-*` (with `CONFIG_INET_DIAG`), and container `1.7.1-multiarch.3` defaults to
  them. Apple keeps Kata's kernel (apple/containerization#1046, apple/container#2632 declined),
  so the kernel moved to lima-driver-ac, which needs it; the forks went back to Kata's.
