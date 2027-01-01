# Intel host support — reference

Goal: run `container` and Containerization on an Intel (x86_64) Mac with macOS 26, and with
macOS 15 within upstream's macOS 15 limits (D-macos-15),
guests `linux/amd64`, on Virtualization.framework. Upstream supports Apple silicon only
(`findings.md`, F-upstream). It is not a spec: what is built is in `openspec/specs/`, and the
block in progress is its change in `openspec/changes/`.

| File | What it is | Source of truth for |
|---|---|---|
| `README.md` | this page: rules, blocks in order of work, open questions | the order and the scope |
| `findings.md` | what the code and upstream say today, with how each point was checked | the starting state |
| `decisions.md` | choices that span blocks | the choices |
| `upstream.md` | fork changes and their upstream PRs, in both repositories | upstream status |

Marks: **[v]** checked, with how; **[i]** inferred; **[?]** to check.

## Rules

- **Two repositories, one plan.** `soylent-io/containerization` (here) and
  `soylent-io/container` (sibling clone `../container`). A block's change lives here and
  names the repository of each task; the code lands where the task says.
- **Apple silicon stays as it is.** No block changes behaviour on arm64 hosts unless its
  proposal says so and why.
- **Intel claims need an Intel Mac.** A task that boots a VM on x86_64 is done only when
  run on one (macOS 26, see Q3). Building for x86_64 on Apple silicon checks compilation only.
- **Ids are slugs**, not sequence numbers: findings `F-<slug>`, decisions `D-<slug>`, open
  questions `Q<n>` (fixed list below; a new question takes the next free number in the
  same commit that adds it).
- **No status column.** Progress is a change's `tasks.md`. A row links its change while open
  and the archive once merged.
- **Upstream.** Keep `main` mergeable with `upstream/main`; prefer small, arch-neutral
  patches (e.g. `.linuxArm` → host platform) that could be offered upstream on their own.

## Blocks, in order of work

| # | Block | Repo | Needs | Change |
|---|---|---|---|---|
| B0 | Spike: boot an amd64 guest with `cctl` on an Intel Mac; answers Q1, Q6 | containerization | Q3 | [`intel-vz-spike`](../../changes/archive/2026-12-09-intel-vz-spike/) (archived) |
| B1 | Host-arch defaults: kernel fetch, initfs/init image, `cctl`, Rosetta errors instead of `fatalError`; refuse nested virt on x86_64 (D-no-nested-virt); bzImage as the Intel kernel (F-boot-bzimage); integration suite on Intel (F-suite-arm64, F-suite-reap-macos); guest build without Apple's `container` (D-guest-build) | containerization | B0 | [`intel-host-defaults`](../../changes/archive/2026-12-09-intel-host-defaults/) (archived) |
| B2 | Multi-arch init image (`vminit`) published with an amd64 variant | containerization | B1 | [`vminit-multiarch`](../../changes/archive/2026-12-09-vminit-multiarch/) (archived) |
| B3 | CLI host-arch defaults: kernel install/default, kernel URL, `defaultRosetta`, machine platform, test fixtures | container | B1, B2 | [`cli-host-defaults`](../../changes/archive/2026-12-09-cli-host-defaults/) (archived) |
| B4 | Builder on Intel: amd64 builder image, no Rosetta | container, container-builder-shim | B3, Q2 | [`builder-amd64`](../../changes/archive/2026-12-09-builder-amd64/) (archived) |
| B5 | Packaging: universal (or x86_64) binaries and installer with the amd64 kernel | container | B3 | [`intel-packaging`](../../changes/archive/2026-12-10-intel-packaging/) (archived) |
| B6 | CI: x86_64 macOS build job; VM tests on Intel hardware where a runner exists; incremental cached builds (F-release-rebuild) | both | B1, Q4 | [`intel-ci`](../../changes/archive/2026-12-10-intel-ci/) (archived) |
| B7 | Docs: requirements, Intel limits (no Rosetta, no nested virt, amd64 images only) | both | B3 | [`intel-docs`](../../changes/archive/2026-12-10-intel-docs/) (archived) |
| B8 | macOS 15 on Intel: rerun B0/B1's checks, the integration suite and B3's `container run` on an Intel Mac with macOS 15; record what differs | both | B3, Q8 | [`macos15-check`](../../changes/archive/2026-12-11-macos15-check/) (archived) |

Why this order:

- **B0 first.** Everything else assumes VZ boots our x86_64 kernel and `vminitd` on Intel.
  If it does not (Q1), the plan changes (see D-stay-on-vz).
- **B1 before B3.** The CLI takes its platform types and init image from Containerization.
- **B4 apart from B3.** It depends on an image outside both repos (Q2); `container run`
  works without it.

Out of scope: nested virtualization on Intel (D-no-nested-virt), Rosetta on Intel (no such
thing), arm64 guests on Intel (no emulation; D-amd64-only), macOS 14 and earlier (D-macos-15).

## Open questions

| Q | Question | Blocks | How to answer |
|---|---|---|---|
| Q1 | Does `VZLinuxBootLoader` on Intel boot `kernel/vmlinuz-x86_64` (bzImage), or does it need an uncompressed `vmlinux`? | B0 | **Answered:** the bzImage boots; the ELF `vmlinux` does not (F-boot-bzimage) |
| Q2 | Does `ghcr.io/apple/container-builder-shim/builder` publish `linux/amd64`? If not, can the fork build one? | B4 | **Answered:** no, arm64 only, and its Dockerfile always built an arm64 shim; the fork builds and publishes both (F-builder-arm64-only) |
| Q3 | Which Intel Mac runs macOS 26 for the spike and tests? | B0, B6 | **Answered:** MacBookPro16,2 (13" 2020), Core i5-1038NG7 (4C/8T), 16 GB, macOS 26.7.3 (25G342), `kern.hv_support` 1 [v: `sysctl`, `sw_vers`] |
| Q4 | Is there a CI runner that is an Intel Mac with macOS 26 and can start VZ VMs? | B6 | **Answered:** this MacBook Pro, self-hosted for soylent-io (F-runner); GitHub's `macos-15-intel` for builds only |
| Q5 | Does the kata `amd64` kernel (default kernel URL, arch swapped) boot under VZ on Intel, or do we ship `kernel/config-x86_64`'s build? | B1, B3 | **Answered:** kata's `vmlinuz.container` boots (F-kata-amd64); `make fetch-default-kernel` installs it |
| Q6 | Do networking (vmnet), virtiofs and vsock behave on Intel as on Apple silicon? | B0 | **Answered:** yes: NAT networking, virtiofs read/write, exec over vsock (F-spike-run) |
| Q7 | Offer any of this upstream, given F-upstream? | — | after B3; arch-neutral patches only. Opened: apple/containerization#1042 (host platform), #1043 (multi-arch `vminit`) |
| Q8 | Is there an Intel Mac with macOS 15 to test on? | B8 | **Answered:** MacBookPro15,2, macOS 15.8.3, `kern.hv_support` 1 (macOS VMs on VZ need Apple silicon) |
