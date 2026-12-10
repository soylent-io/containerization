## 1. CI

- [x] 1.1 containerization `ci-intel.yml`: guest build, macOS build and unit tests on hosted runners
- [x] 1.2 Integration tests on the self-hosted Intel Mac; the hosted-runner VM job and probe removed (F-hosted-vz)
- [x] 1.3 container `ci-intel.yml` and `release-intel.yml` on `macos-15-intel`, shared setup action
- [x] 1.4 Incremental cached builds: `.build` keyed by runner image; same-image rebuild 948 s → 219 s [v: container run 48518708260 attempts 1, 2]
- [x] 1.5 Kernels built and published with `-multiarch` tags [v: soylent-io/containerization release 0.60.0-multiarch.2]; then moved to lima-driver-ac and removed here, with the 6.18.67 source pin
- [x] 1.6 Integration job kills test processes left by a cancelled run (they held vmnet networks)
- [x] 1.7 Results on `intel-host` 194768c: guest build, macOS build and unit tests pass; integration 196/219 passed, 23 skipped (runc tests: no `runc` in CI's initfs; nested virtualization: not on Intel), 208 s. The first attempt had one timeout ("container single file mount symlink", agent socket), which passed on rerun [v: containerization run 48553013195 attempts 1, 2]. container: build and unit tests pass [v: container run 48610423710]; release `1.7.1-multiarch.3` signed and notarized [v: run 48610520394]

## 2. Left

- [ ] 2.1 Release build overhead: SwiftPM plugins recompile (about 60 s) and package loading takes about 4 min before the build starts
- [x] 2.2 Run the runc integration tests in CI: the initfs has `runc`; the integration job also fetches the host copy (`bin/runc-x86_64`) that the tests check for. Integration 218/219 passed, 1 skipped (nested virtualization); the first attempt timed out once in "pod NBD volume persistence" (process exit within 3 s), which passed on rerun [v: containerization run 48632702236 attempts 1, 2]
