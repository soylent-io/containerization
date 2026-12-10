## Context

Findings from the spike (`openspec/reference/intel-host/findings.md`): F-rosetta-fatal,
F-nested-intel-noop, F-boot-bzimage, F-kata-arm64, F-suite-arm64, F-suite-reap-macos.
`ContainerManager` already uses `SystemPlatform.linuxHost` for the init block; `cctl run`
did not.

## Goals / Non-Goals

**Goals:** Intel hosts get clear errors instead of crashes or silent no-ops, the kata
default kernel works on Intel, and the integration suite runs there.

**Non-Goals:** the `container` CLI (B3); publishing a multi-arch init image (B2); the Linux
host build problems seen while cross-checking (F-linux-glibc-2604, F-suite-rlimit-musl).

## Decisions

- **D1 — refuse nested virt by architecture.** `isNestedVirtualizationSupported` is true on
  Intel but the guest gets no VMX (F-nested-intel-noop), so on x86_64 Containerization
  treats it as false. If Apple fixes it, the guard is one `#if` to drop.
- **D2 — check the kernel's first bytes, refuse only ELF.** Anything else goes to VZ as
  before: a bzImage boots, and other formats keep VZ's own error. Only ELF has a known,
  common mistake behind it (upstream ships `vmlinux` for arm64). A file that cannot be read
  is left to VZ too.
- **D3 — one error for Rosetta.** `rosetta is only supported on arm64 hosts`, `.unsupported`,
  thrown from the three places that called `fatalError`. `installRosetta()` throws it
  outside its `do`, so it is not wrapped as "failed to install rosetta".
- **D4 — kata kernel name follows what VZ boots.** x86_64 installs kata's
  `vmlinuz.container` as `bin/vmlinuz-x86_64`, the first of `KERNEL_CANDIDATES`; arm64 is
  unchanged. `tar -xf` instead of `-zxf`: the package is xz, which `-z` names wrongly
  (bsdtar ignores it, GNU tar does not).
- **D5 — cleanup by name.** The `-m 1` reaper keeps the shared rootfs by comparing its last
  path component; the directory listing can spell the test directory differently from
  `testDir` on macOS.

## Risks / Trade-offs

- [A future VZ delivers nested virt on Intel] → it stays refused until D1 is revisited;
  found by `F-nested-intel-noop`'s check (vmx in `/proc/cpuinfo`).
