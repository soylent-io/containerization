## 1. Code (container)

- [x] 1.1 `Package.swift`: `soylent-io/containerization` `0.59.0-multiarch.1`; vminit default from the fork
- [x] 1.2 `KernelConfig`: kata 4.3.1 amd64 bzImage default on x86_64 (D2)
- [x] 1.3 `KernelService`: `.linuxHost` defaults; `KernelFixture`, `TestCLIKernelSetSerial` follow the host
- [x] 1.4 `cluster-shim/Makefile`: `ARCH` from the host

## 2. Checks (Intel Mac)

- [x] 2.1 `container system start --enable-kernel-install` installs the amd64 default kernel (digest verified)
- [x] 2.2 `container run alpine:3.20`: `uname -m` x86_64, kernel 6.18.56, outbound HTTP works
- [x] 2.3 Unit tests with Swift 6.3.3 from swiftly (F-swift-testing-clt): 1122 pass after expecting the per-arch Rosetta default; `killsAHungPlugin` is timing-sensitive under load (passes alone)
- [x] 2.4 `cluster-shim` builds for x86_64 (acola, Swift 6.4.3): static x86-64 ELF
