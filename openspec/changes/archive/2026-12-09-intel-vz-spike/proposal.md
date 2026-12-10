## Why

Every later block of Intel host support assumes that Virtualization.framework on an
Intel Mac boots our x86_64 kernel and `vminitd` and runs a `linux/amd64` container
(`openspec/reference/intel-host/README.md`, D-stay-on-vz). Nothing has checked it: upstream
builds and tests on Apple silicon only (F-upstream). This change is block B0; it answers
Q1 (kernel format) and Q6 (vmnet, virtiofs, vsock), and gives the first input to Q5.

## What Changes

- Build `cctl` for x86_64 macOS, and `vminitd`/`vmexec` and the initfs for x86_64
  (repository: containerization).
- Boot `kernel/vmlinuz-x86_64` (bzImage) and an uncompressed `vmlinux` built from
  `kernel/config-x86_64` with `cctl run` on an Intel Mac with macOS 26; record which boots.
- Run a `linux/amd64` image with networking, a virtiofs bind mount and exec over vsock.
- Fix only what blocks the boot; anything else found goes to `findings.md` for B1.
- Record the outcome in `findings.md` and the open-question table of the reference README.

No change to behaviour on Apple silicon.

## Capabilities

### New Capabilities

- `intel-host`: what holds when Containerization runs on an x86_64 macOS host.

### Modified Capabilities

None.

## Impact

- containerization: build of `cctl`, `vminitd`, initfs for x86_64; possibly `Makefile`.
- container: none in this block.
- Needs an Intel Mac with macOS 26 (Q3).
