## Why

`container` hard-codes Apple silicon: the default kernel is kata's arm64 package, kernel
defaults use `.linuxArm`, the dependency and init image are Apple's arm64-only ones
(F-cli-kernel-default, F-cli-kernel-url, F-cli-test-fixture, F-vminit-arm64-only). Block B3 of
`openspec/reference/intel-host/README.md`: make `container run` work on an Intel Mac.

## What Changes

- `Package.swift`: depend on `soylent-io/containerization` `0.59.0-multiarch.1` (B1, B2,
  #1043); the init image default follows it: `ghcr.io/soylent-io/containerization/vminit:<version>`.
- Default kernel per arch: on x86_64 kata 4.3.1's amd64 package and its bzImage
  `vmlinuz-6.18.56-208-debug` (digest pinned); arm64 unchanged.
- `KernelService` defaults to the host platform; the kernel test fixture and the kernel-set
  integration test accept the host's kernel name (`vmlinuz-` on x86_64).
- `cluster-shim` builds for the host architecture by default (was `aarch64`).

**Apple silicon:** the kernel, Rosetta and platform behaviour stay; the init image now comes
from the fork (multi-arch, same arm64 manifest content), because the dependency is the fork.

## Capabilities

### Modified Capabilities

- `intel-host`: `container run` works on an Intel Mac.

## Impact

- container: `Package.swift`, `Package.resolved`, `ContainerSystemConfig.swift`, `KernelService.swift`,
  `KernelFixture.swift`, `TestCLIKernelSetSerial.swift`, `cluster-shim/Makefile`, `.acola`.
- containerization: none.
