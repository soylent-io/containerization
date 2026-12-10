## Why

The spike (B0, archived `2026-12-09-intel-vz-spike`) showed that containers run on an Intel
Mac, and found what still assumes Apple silicon or misleads on Intel: Rosetta paths that
crash, nested virtualization that VZ accepts but does not deliver (F-nested-intel-noop), an
ELF kernel that fails with a generic VZ error (F-boot-bzimage), an arm64 kata kernel
(F-kata-arm64), `cctl` and integration tests fixed to arm64 (F-suite-arm64), and a test
cleanup that breaks on macOS with `-m 1` (F-suite-reap-macos). This change is block B1 of
`openspec/reference/intel-host/README.md`; all of it lands in containerization.

## What Changes

- Rosetta on a non-arm64 host is a thrown `unsupported` error, not `fatalError` (D-amd64-only).
- Nested virtualization on an x86_64 host is refused with `unsupported`, whatever
  `isNestedVirtualizationSupported` reports (D-no-nested-virt).
- On an x86_64 host an ELF kernel is refused before the VM is built, with an error that asks
  for a bzImage.
- `make fetch-default-kernel` installs the host's kata kernel: the arm64 tarball and
  `vmlinux.container` on arm64, the amd64 tarball and `vmlinuz.container` as
  `bin/vmlinuz-x86_64` on x86_64 (Q5).
- `cctl run` uses the host platform for the kernel and the image config; `cctl` throws
  instead of crashing on an unknown kernel platform.
- Integration suite: the pod rootfs test unpacks for the host platform; the `-m 1` cleanup
  compares names, not paths.
- The guest build without Apple's `container` (D-guest-build) was done with the spike
  (commit 4fbb617); its Docker path is checked here.

No change on Apple silicon: every new branch is `#if arch(x86_64)` or keeps the arm64 value.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `intel-host`: adds what is refused on an Intel Mac and which kernel it boots.

## Impact

- containerization: `VZVirtualMachineInstance.swift`, `Makefile`, `Sources/cctl/`,
  `Sources/Integration/Suite.swift`, `Sources/Integration/PodTests.swift`.
- container: none.
