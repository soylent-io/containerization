## 1. macOS 15 checks (MacBookPro15,2, macOS 15.8.3, `kern.hv_support` 1)

- [x] 1.1 B0: `cctl run` boots the x86_64 kernel and `vminitd`; `uname -m` prints `x86_64` [v: containerization run 48666784698 binaries, B8 log 2026-12-11]
- [x] 1.2 B1: `--rosetta` refused ("rosetta is only supported on arm64 hosts"); `--virtualization` refused ("nested virtualization is not supported on the platform")
- [x] 1.3 Integration suite passes, with init image, default kernel and runc staged as in CI
- [x] 1.4 B3: `container` `1.7.1-multiarch.4` installs; `system start`, `run`, `build`, the built image and `build --arch arm64` (QEMU) work; `system status` reports commit `07319bd`
- [x] 1.5 Upstream's macOS 15 limits hold: `container network create` is refused (unknown command 'network'); two containers on the default network do not reach each other (ping: 100% loss)
- [x] 1.6 CI's binaries needed `libswiftCompatibilitySpan.dylib` (F-macos15-span); `ci-intel.yml` uploads it
