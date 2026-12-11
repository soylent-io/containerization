# Findings — the state before the blocks

Read on 2026-12-09: containerization `7f1c3b9`, container `ff21cb38` (both `main`).
Marks as in `README.md`.

## Upstream

- **F-upstream** — Apple supports Apple silicon only. README "Requirements": "Mac with Apple
  silicon", "macOS 26" [v: `README.md:54-55`, container `README.md:18`, `BUILDING.md:5`].
  Maintainers closed Intel reports with "We only support Apple Silicon macs" ([container#114](https://github.com/apple/container/issues/114))
  and "We only support Apple Silicon (aarch64) and not Intel machines" ([container#1313](https://github.com/apple/container/issues/1313)); a
  README PR about it was closed ([container#337](https://github.com/apple/container/pull/337)) [v: `gh issue view`]. No open issue, PR or
  discussion asks for Intel host support; one discussion ([container#2305](https://github.com/apple/container/discussions/2305)) asks about VZ on
  Intel Monterey [v: `gh search`, GraphQL discussion search].
- **F-macos26-last** — macOS 26 is the last macOS for Intel Macs, on a few 2019–2020 models [i:
  Apple's announcement; not checked here].

## Already arch-neutral in containerization

- **F-linux-x86** — x86_64 exists for *Linux* hosts (Cloud Hypervisor): `make dist-x86_64`,
  `docs/x86_64-build.md`, `scripts/build-*-x86_64*.sh` [v: read].
- **F-host-platform** — `SystemPlatform.linuxHost` picks `.linuxAmd` on x86_64; comment
  "Guests run the host architecture; there is no cross-architecture emulation"
  [v: `Sources/Containerization/SystemPlatform.swift`].
- **F-kernel-config** — `kernel/config-x86_64` and `kernel/build.sh` build `vmlinuz-x86_64`
  (bzImage) with `TARGET_ARCH=x86_64` [v: `kernel/build.sh:18-36`]. PR [containerization#950](https://github.com/apple/containerization/pull/950)
  added paravirt guest, AMD CPU and haltpoll options to it [v: `gh search`].
- **F-vminitd-arch** — `vminitd/Makefile` takes `MUSL_ARCH` (default from `uname -m`, so
  `x86_64` on an Intel Mac) [v: `vminitd/Makefile:21-38`].
- **F-init-host-arch** — `ContainerManager` unpacks "the init image for the host
  architecture" [v: `Sources/Containerization/ContainerManager.swift:94`]; whether the
  published image has amd64 is [?] (B2).

## Guest build

- **F-guest-build-container** — on macOS, `init` and `vminitd` run inside a Linux dev container
  started with `container run` (`linux_run`), and `linux-image` builds it with
  `container build` [v: `Makefile:138-160, 174-184, 375-420`].
- **F-dev-image-zig** — the dev image downloads Zig for aarch64 only, with a fixed checksum, for
  the x86_64 cross tooling [v: `images/linux-dev/Dockerfile:75-79`]; on an amd64 Docker host
  that step fails [i].
- **F-swift-pins** — `vminitd/Makefile` pins Swift 6.4.3 and its Static Linux SDK (URL,
  checksum) [v: read]. Apple's Command Line Tools on the Intel Mac have Swift 6.3.3 [v:
  `swift --version`], so a native macOS guest build needs the swift.org toolchain.

## VZ path

- **F-vz-generic** — `VZVirtualMachineInstance.toVZ()` uses `VZLinuxBootLoader`, virtio
  console/entropy/vsock/net/block, virtiofs with `VZMultipleDirectoryShare` and
  `VZGenericPlatformConfiguration`; nothing Apple-silicon-only besides Rosetta and nested
  virt [v: `Sources/Containerization/VZVirtualMachineInstance.swift:413-535`]. These classes
  exist on Intel [i: Apple docs; Q1, Q6 check it in practice].
- **F-nested-guarded** — nested virt throws `.unsupported` when
  `VZGenericPlatformConfiguration.isNestedVirtualizationSupported` is false (on Intel it is true but does nothing: F-nested-intel-noop)
  [v: `VZVirtualMachineInstance.swift:517-526`].
- **F-rosetta-fatal** — Rosetta on a non-arm64 build is `fatalError("rosetta is only supported
  on arm64")` in three places instead of a thrown error
  [v: `VZVirtualMachineInstance.swift:369-377, 383-389, 436-461`].

## Arm64 hard-coded in containerization

- **F-kata-arm64** — `KATA_BINARY_PACKAGE` is the `-arm64` tarball, used by
  `fetch-default-kernel` [v: `Makefile:78, 476-479`]. `KERNEL_ARCH` follows `uname -m`
  [v: `Makefile:33`].
- `CLOUD_HYPERVISOR_URL` is aarch64 only; it serves the Linux dev container, not the macOS
  host path [v: `Makefile:81`].

## Arm64 hard-coded in container (CLI)

- **F-cli-kernel-default** — `KernelService.installKernel(… platform: SystemPlatform = .linuxArm …)`
  and `getDefaultKernel(platform: SystemPlatform = .linuxArm)`
  [v: `Sources/Services/ContainerAPIService/Server/Kernel/KernelService.swift:46, 253`].
- **F-cli-kernel-url** — default kernel URL is `kata-static-4.3.1-arm64.tar.zst`
  [v: `Sources/ContainerPersistence/ContainerSystemConfig.swift:204`].
- **F-cli-rosetta-default** — `ContainerSystemConfig.defaultRosetta = true` (builder)
  [v: `ContainerSystemConfig.swift:81`]; open bug [container#1136](https://github.com/apple/container/issues/1136): Rosetta on by default
  without checking it is installed.
- **F-cli-builder-arm64** — builder platform fixed to `linux/arm64/v8`
  [v: `Sources/ContainerBuild/Builder+Start.swift:74`], Rosetta from the config
  [v: `Builder+Start.swift:155, 225`].
- **F-cli-rosetta-gated** — `container run` enables Rosetta only on arm64 hosts and rejects
  `--rosetta` elsewhere [v: `Sources/Services/ContainerAPIService/Client/Utility.swift:236-240`];
  machines likewise [v: `Sources/Services/MachineAPIService/Server/MachinesService.swift:702`].
- **F-cli-platform-ok** — `Arch.hostArchitecture()` and `SystemPlatform.current` already map
  x86_64 to amd64 [v: `Client/Arch.swift`, `Client/ClientKernel.swift:100-110`];
  `container system kernel set --arch` defaults to the host [v: `KernelSet.swift:36`].
  Open PR [container#1900](https://github.com/apple/container/pull/1900) makes `hostArchitecture()` fail fast on other architectures.
- **F-cli-machine-platform** — machine platform `amd64 ? .linuxAmd : .linuxArm`, follows the
  image [v: `MachinesService.swift:325`].
- **F-cli-test-fixture** — test kernel path uses `.linuxArm`
  [v: `Sources/ContainerTestSupport/KernelFixture.swift:38`].
- **F-cli-translated** — `container` refuses to run under Rosetta (`isTranslated()`); false on
  Intel, so harmless [v: `Sources/ContainerCommands/Application.swift:152-160`].
- **F-cli-scripts** — `scripts/install-hawkeye.sh` and `scripts/record-demo.sh` exit unless
  arm64 [v: read]; dev tooling only.

## Spike B0 (2026-12-09, MacBookPro16,2, macOS 26.7.3)

- **F-spike-run** — a `linux/amd64` alpine container runs on the Intel Mac through VZ with the
  in-repo kernel and an x86_64 `vminitd`: `uname -m` x86_64, the host CPU model in
  `/proc/cpuinfo`, ~6.4 s per `cctl run`; NAT networking (192.168.64.0/24, DNS via the
  gateway, HTTP/HTTPS out), virtiofs bind mounts read and write, exec of further processes
  [v: `cctl run`; integration tests "multiple execs without delete", "container exec joins
  init namespaces"]. Nothing in `VZVirtualMachineInstance` needed a change.
- **F-boot-bzimage** — on Intel, `VZLinuxBootLoader` boots the bzImage (`vmlinuz-x86_64`) and
  refuses the ELF `vmlinux` with VZErrorDomain Code=1 "The virtual machine failed to start."
  [v: `cctl run -k`]. Why: VZ on x86 follows the Linux x86 boot protocol (bzImage setup header)
  and has no ELF/PVH entry [i: VZ is closed source]. On arm64 it is the other way round: the
  uncompressed `Image`.
- **F-nested-intel-noop** — `VZGenericPlatformConfiguration.isNestedVirtualizationSupported`
  is **true** on this Intel Mac, and a VM with nested virt enabled starts, but the guest has no
  `vmx` flag and no `/dev/kvm`; its kernel logs `kvm_intel: VMX not supported by CPU 0`
  [v: a Swift check of the property; `cctl run --virtualization` with `CONFIG_KVM_INTEL=y`].
  The integration test "nested virt" passes only because it runs `/bin/true` [v: read
  `ContainerTests.swift:652`]. Not known whether other Intel CPUs differ [?].
- **F-cctl-pty** — `cctl run` needs a terminal on stdin ("the provided fd is not a pty"), and
  passes a literal `--` through as the command [v: run]; scripted runs use `script -q /dev/null`.
- **F-suite-arm64** — the integration suite's `bootstrap` hard-coded `.linuxArm` and
  `linux/arm64` (init block, kernel, unpack platform), failing every test on Intel with
  `unsupported: "platform linux/arm64"` [v: `Sources/Integration/Suite.swift`; fixed in the
  spike]. Still arm64-only: `PodTests.swift:2185` [v: grep]; `PodRootProcessTests.swift` already picks the
  musl loader by arch [v: read]. Fixed in B1.
- **F-suite-reap-macos** — with `-m 1`, tests on macOS fail with "couldn't be opened" for the
  unpacked rootfs; with `-m 2` they pass. The `-m 1` cleanup keeps the rootfs by path
  comparison, which `/var` vs `/private/var` likely breaks [i: `Suite.swift` reaping block].
  Upstream runs `-m 1` only on Linux.
- **F-kernel-container** — `kernel/Makefile` builds with `container build`/`container run`, and
  `build.sh` writes to `/kbuild` and `/kernel` [v: read]; the spike added `LINUX_RUNNER`
  (docker, acola, container) and path variables (D-guest-build).

## Block B1 (2026-12-09)

- **F-kata-amd64** — kata 3.17.0's amd64 package has `vmlinuz.container`, a bzImage (Linux
  6.12.28), and it boots under VZ on the Intel Mac [v: `cctl run -k`]. Answers Q5.
- **F-suite-intel** — with B1, the full integration suite on the Intel Mac: 193/216 passed,
  0 failed, 23 skipped (22 need `bin/runc-x86_64`, 1 is nested virt, now `unsupported`),
  in 255 s with `-m 4`; with runc v1.5.1 amd64 in the initfs the 22 runc tests pass too:
  215/216, the one skip being nested virt [v: runs]. After rebuilding the initfs, remove
  `bin/init.block`, or the suite keeps using the old one [v: `Suite.swift` `bootstrap`].
- **F-linux-glibc-2604** — a native glibc build on Ubuntu 26.04 fails in
  `ContainerizationOS/Mount.swift:84-90`: `UInt32` mount flags where `Mount.Flag` (`Int`) is
  expected [v: acola build on acola-builder]. Upstream's dev image is Ubuntu 24.04 (noble).
  Linux hosts only; not part of this plan.
- **F-suite-rlimit-musl** — the integration suite does not build against the musl SDK:
  `adjustLimits` uses glibc's `__rlimit_resource_t` [v: `Suite.swift:433`]. Linux hosts
  only; not part of this plan.
- **F-docker-path** — under Docker (OrbStack, amd64): `make linux-image` builds the dev image
  in ~5 min, so the Zig change works; `make vminitd` builds static x86-64 `vminitd`/`vmexec`
  in ~9 min [v: subagent logs]. `make init` and `make -C kernel` under Docker were not run to
  the end (stopped). During the run OrbStack's Docker lost every image and volume, with its
  own content-store errors in `~/.orbstack/log/vmgr.log`; no command of the test deleted
  anything [v: the subagent's commands]. Cause unknown [?].

## Block B2 (2026-12-09)

- **F-vminit-arm64-only** — `ghcr.io/apple/containerization/vminit:0.59.0` (98 tags) is an
  index with one manifest, `linux/arm64/v8` [v: registry API]. It is pushed by
  `containerization-build-template.yml` from Apple's self-hosted Mac runner, jobs guarded with
  `github.repository == 'apple/containerization'` [v: read].

- **F-vminit-publish** — `vminit-publish.yml` publishes `ghcr.io/soylent-io/containerization/vminit:0.59.0-multiarch.1`
  from GitHub-hosted Ubuntu: an index with `linux/arm64/v8` and `linux/amd64`, built and pushed
  by `cctl` alone (with #1043's multi-platform `rootfs create`). Pulled with `cctl` on the
  Intel Mac it selects amd64 and boots [v: run 48392245323, `cctl run`]. Its package is public.
- **F-ghcr-last-version** — GHCR refuses to delete a package's only version, with the
  misleading message "Publicly visible package versions with more than 5000 downloads cannot
  be deleted" (the web page showed 2 downloads); once a second version existed the same call
  succeeded [v: `gh api -X DELETE`, twice].
- **F-cache-tag-scope** — a run restores caches only from its own ref or the default branch,
  so tag-only runs never reuse each other's caches [i: GitHub cache access rules; v: the
  first tag run after `intel-host` became the default branch hit the caches its push saved].
  Hence `intel-host` is the fork's default branch, and pushes to it build without publishing.
- **F-cache-sdk-mtime** — the `vminitd` cache was restored on exact keys but saved nothing
  (≈370 s per arch against ≈390–430 s uncached): every module, external packages included, was
  recompiled. Cause: `swift sdk install` on each run gives the Static Linux SDK fresh mtimes,
  and every module depends on it. Shown on acola-builder: a no-op build takes 19 s, the same
  build after touching only the SDK's files 103 s (first build 148 s), the next one 18 s
  [v: acola]. `cctl` builds against the container image's toolchain, whose mtimes do not
  change: 359 s → 69 s with its cache [v: run 48392245323]. Three more things, all mtimes:
  in the container job SwiftPM installs the SDK outside `~/.swiftpm/swift-sdks`, so the cache
  action found nothing to save (fixed with `--swift-sdks-path`, `vminitd/Makefile`
  `SWIFT_SDKS_PATH`); each arch's job installs its own SDK copy, so a shared SDK cache gave one
  arch the other's mtimes (x86_64 478 s, aarch64 130 s; fixed by keying it per arch); and the
  checkout stamps every source with "now" (fixed with `git restore-mtime`). An exact cache
  hit is never re-saved, so a stale cache must be deleted or rekeyed. Result with unchanged
  sources: `vminitd` 20 s / 19 s, `cctl` 12 s [v: run 48400769425].

## macOS versions (2026-12-09)

- **F-macos15-min** — `Package.swift` of both repositories declares `.macOS("15")`
  [v: read]. Containerization gates macOS 26 APIs with `#available(macOS 26, *)` and falls
  back on 15 (e.g. `cctl run`: `VmnetNetwork` on 26, NAT attachment before) [v: grep:
  24 uses of 26, 9 of 15.0, 1 of 15.4]. Upstream supports macOS 15 with limits: isolated
  containers, the default network only, possible subnet mismatch
  (`container/docs/technical-overview.md`, "macOS 15 limitations") [v: read]. macOS 26 runs
  on four Intel Macs (MacBook Pro 16" 2019, MacBook Pro 13" 2020 with four Thunderbolt 3
  ports, iMac 2020, Mac Pro 2019); macOS 15 on most 2018+ Intel Macs [i: Apple's
  compatibility lists]. Nothing in B0–B2 needs macOS 26 [v: the diffs].

## Blocks B3–B4 (2026-12-09)

- **F-builder-arm64-only** — `ghcr.io/apple/container-builder-shim/builder:0.13.3` lists only
  `linux/arm64` (plus an attestation) [v: registry API]. Its Dockerfile uses
  `GOARCH=${TARGETARCH:-arm64}` without `ARG TARGETARCH`, so every build compiles an arm64 shim
  [v: read]. The fork's `0.13.3-multiarch.1` has an x86-64 shim in its amd64 image [v: `file`].
- **F-kata431-amd64** — `kata-static-4.3.1-amd64.tar.zst` (974 MB) carries bzImages
  `vmlinuz-6.18.56-208[-debug]`; the `-debug` one boots under VZ on the Intel Mac
  (`uname -r` 6.18.56) [v: `cctl run`]. The arm64 package's digest matches the CLI's pin [v].
- **F-cli-fork-builds** — `container` (main, `ff21cb38`) builds against the fork's
  containerization 0.59.0+ with no source change [v: debug build, 591 s].
- **F-cli-run-intel** — with B3, `container system start --enable-kernel-install` and
  `container run alpine:3.20` work on the Intel Mac: x86_64, kernel 6.18.56, outbound HTTP
  [v: run]. `container build` works with the fork's builder, also `--arch arm64 --arch amd64`
  (arm64 steps under QEMU) [v: run].
- **F-runner** — this MacBook Pro is a self-hosted runner for soylent-io: user `ghrunner`
  (non-admin), runner group `macos-intel` limited to the three repos, label `macos-intel`,
  LaunchDaemon `io.soylent.actions-runner`; workflow runs from any outside contributor need
  approval [v: API]. Not yet checked: `container system start` as `ghrunner` with no login
  session.
- **F-pkg-arm64** — upstream builds the installer on Apple's self-hosted ARM64 runner, with
  `cluster-shim` built `ARCH=aarch64` [v: `common.yml`]. On the Intel Mac, `make release`
  builds an all-x86_64 package with no source change (16.5 min) [v: build, `file`].
- **F-swift-testing-clt** — the Command Line Tools have no Swift Testing module, so
  `container`'s `make test` fails to compile; Swift 6.3.3 from swiftly has it [v: build].
- **F-runner-ca** — signing on the runner found no valid identity: `ghrunner`'s keychains lack
  Apple's Developer ID G2 intermediate, so the chain does not build. Reproduced with a keychain
  alone in the search list: 0 valid identities without the intermediate, 1 with it [v].
  `sign-release.sh` imports `signing/DeveloperIDG2CA.cer`.
- **F-release-rebuild** — the release run restored the `.build` cache, yet recompiled every
  module (594 s of a 16 min job) [v: run 48433924438 log]. Cause: the `macos-15-intel` pool
  mixes image versions (20261207.0896.2 saved the cache, 20260824.0482.1 restored it), whose
  SDKs differ. A tar round trip of `.build` alone only relinks [v: local]. Fixed: the `.build`
  cache keys include `$ImageVersion`; a rerun on the same image builds in 219 s instead of
  948 s [v: container run 48518708260, attempts 1 and 2]. Left: SwiftPM plugins still
  recompile (about 60 s) and package loading takes about 4 min before the build starts.
- **F-hosted-vz** — GitHub's `macos-15-intel` (reports Macmini6,2, Core i7-8700B, macOS 15.7.9)
  is a VM that exposes VT-x: `kern.hv_support` 1, `kern.hv_vmm_present` 1, and a
  Linux VM boots in it (`cctl run`, 22 s) [v: probe run 48429825805, CI run 48430419463].
  About 11 min into the integration suite the job was cancelled without a log, and since then
  GitHub refuses Actions for soylent-io/containerization ("Actions has been disabled for this
  repository") while every setting says enabled; soylent-io/container is unaffected [v: API].
  Inferred: automated abuse detection flagged VMs on hosted runners. VMs run only on the
  self-hosted Intel Mac; the hosted job and the probe workflow are removed.

## Block B8 (2026-12-11, MacBookPro15,2, macOS 15.8.3)

- **F-macos15-span** — CI's `cctl` and `containerization-integration` abort at launch on
  macOS 15: `Library not loaded: @rpath/libswiftCompatibilitySpan.dylib`. Swift 6.2+ links
  this back-deployment library; macOS 26 has it, macOS 15 does not [v: dyld error, `otool -L`].
  Copied next to the binaries, they run [v: `cctl --help`, B0]. The signed `container`
  package runs without it [v: B3 checks].
- **F-macos15-checks** — B0, B1, the integration suite and B3's `container` checks pass on
  macOS 15; upstream's macOS 15 limits hold: no `container network`, and containers on the
  default network can't reach each other [v: B8 log 2026-12-11, `macos15-check` tasks].
  `cctl run` needs a tty (`the provided fd is not a pty` without one), as on macOS 26.
