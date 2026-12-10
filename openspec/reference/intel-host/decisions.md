# Decisions — Intel host support

Choices that span blocks. A choice about one block lives in that change's `design.md`.
A superseded entry is marked in place, not removed.

## D-fork — work in soylent-io forks

2026-12-09. Upstream does not take Intel support (F-upstream), so the work is in
`soylent-io/containerization` and `soylent-io/container`; `origin` is the fork,
`upstream` is Apple. Arch-neutral fixes may still be offered upstream (Q7).

## D-stay-on-vz — Virtualization.framework, not a new hypervisor backend

2026-12-09. VZ is closed source but its Linux-guest API exists on Intel and is what the code
already uses (F-vz-generic). QEMU with `hvf` would be heavier to ship (GPLv2 binary, its
own dependencies) and has no virtiofs on macOS, so bind mounts would fall back to 9p.
Revisit only if B0 shows VZ cannot boot or run our guest on Intel (Q1, Q6).

## D-no-nested-virt — no nested virtualization on Intel

2026-12-09. VZ cannot be patched, and on Intel it does not deliver nested virt: it reports
it as supported and accepts it, but the guest gets no VMX (F-nested-intel-noop; the first
version of this entry assumed the property was false, which the spike disproved).
Containerization therefore refuses nested virt on x86_64 hosts itself, with `.unsupported`,
instead of trusting the property (B1). Effect: no KVM, Kata, Firecracker or
Cloud Hypervisor inside guests; ordinary containers and Docker inside a container machine
do not need it.

## D-amd64-only — Intel hosts run linux/amd64 guests only

2026-12-09. There is no arm64 emulation on Intel, and Rosetta exists only on Apple silicon.
An arm64-only image on an Intel host is refused with a clear `.unsupported` error rather
than a failed boot. Rosetta flags and config are errors (CLI) or ignored defaults (builder)
on Intel, never `fatalError` (F-rosetta-fatal).

## D-guest-build — Linux pieces build with acola or Docker

2026-12-09. On macOS the Makefile builds `vminitd`, `vmexec` and the initfs inside a Linux
container started with Apple's `container` CLI (`linux_run`), which cannot run on Intel
before this work is done (F-guest-build-container). Two ways are kept, both producing the
same `vminitd/bin/` and `bin/initfs.ext4` / `bin/init.rootfs.tar.gz` for `make init-image`:

- **acola** (`soylent-io/acola`): the build runs on a remote Linux host against the local
  tree; `.acola` names the host and the build directories that stay remote. The host needs
  Swift (`vminitd/Makefile` `SWIFT_VERSION`) with the matching Static Linux SDK, and
  `e2fsprogs`; without root, `build-initfs.sh` uses `mke2fs -d`. Fastest.
- **Docker**, for those without acola: the dev image `images/linux-dev/Dockerfile` run
  with `docker` instead of `container`. Needs the image to build on amd64 (F-dev-image-zig).

Apple's `container` path stays selectable. The Makefile's `LINUX_RUNNER` picks one: `docker`
(default), `acola` (with `ACOLA_HOST`) or `container`. The acola host setup is in
`README.x86_64.md`.

## D-macos-15 — macOS 26 and 15; not 14 or earlier

2026-12-09. macOS 26 runs on four Intel models only; macOS 15 on most 2018+ Intel Macs
(F-macos15-min). Both packages already target macOS 15, with `#available(macOS 26)`
fallbacks, so 15 costs testing, not code: it is supported within upstream's documented
macOS 15 limits, once an Intel Mac with 15 has run the checks (B8, Q8). macOS 14 and earlier
would need a lower package minimum and fallbacks for macOS 15 APIs, kept in the fork for
good, against upstream; out of scope.
