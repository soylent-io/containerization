# Containerization on Intel (x86_64) Macs

This fork runs Containerization on Intel Macs with macOS 26: Linux `amd64` guests on
Virtualization.framework. macOS 15 is targeted too, within upstream's macOS 15 limits, but not
yet tested on Intel. Upstream supports Apple silicon only. The plan, findings and decisions
are in `openspec/reference/intel-host/`.

Limits on Intel:

- **No Rosetta.** It exists only on Apple silicon; `--rosetta` reports an error.
- **No nested virtualization.** Virtualization.framework refuses it on x86_64; the option
  reports an error.
- **`linux/amd64` containers only.** There is no arm64 emulation for running guests.
  Building images for `linux/arm64` still works: the builder emulates it with QEMU.
- **The kernel is a bzImage.** Virtualization.framework on Intel boots only a compressed
  `vmlinuz`, not an ELF `vmlinux`.

To run containers, install `container` from
[soylent-io/container](https://github.com/soylent-io/container) (its `README.x86_64.md`); this
repository is the library and `cctl`.

## Published artifacts

| Artifact | Where | Platforms |
|---|---|---|
| Init image | `ghcr.io/soylent-io/containerization/vminit:<version>-multiarch.N` | `linux/arm64`, `linux/amd64` |
| Builder image | `ghcr.io/soylent-io/container-builder-shim/builder:<version>-multiarch.N` | `linux/arm64`, `linux/amd64` |
| `container` installer | [soylent-io/container releases](https://github.com/soylent-io/container/releases), `container-<version>-multiarch.N-x86_64-installer-signed.pkg` | macOS x86_64, signed and notarized |
| Kernel | kata 4.3.1 `kata-static-4.3.1-amd64.tar.zst`, `vmlinuz-6.18.56-208-debug` (the `container` default) | x86_64 |

Tags `<upstream version>-multiarch.N` mark the forks' releases.

## Upstream pull requests

The arch-neutral parts, offered to Apple (who declined Intel support in
[apple/container#114](https://github.com/apple/container/issues/114) and
[apple/container#1313](https://github.com/apple/container/issues/1313)):

| PR | What |
|---|---|
| [apple/containerization#1042](https://github.com/apple/containerization/pull/1042) | Use the host platform instead of hard-coded arm64 (Rosetta errors, `cctl`, kata kernel per arch, integration suite, Docker runner) |
| [apple/containerization#1043](https://github.com/apple/containerization/pull/1043) | Publish `vminit` for `linux/arm64` and `linux/amd64` (`cctl rootfs create` with several platforms) |
| [apple/container-builder-shim#113](https://github.com/apple/container-builder-shim/pull/113) | Build and publish the builder image for `linux/amd64` |

## How to build

Three parts: `cctl` is a macOS binary, built natively. The guest (`vminitd`, `vmexec`, the
initfs) and the kernel are Linux binaries, built in Linux; `LINUX_RUNNER` picks where:

| `LINUX_RUNNER` | Where the Linux builds run | Needs |
|---|---|---|
| `docker` (default) | the dev images (`images/linux-dev/`, `kernel/image/`) under Docker | Docker |
| `acola` | a remote Linux host through [acola](https://github.com/soylent-io/acola), against your local tree | acola and a build host (below); `ACOLA_HOST` |
| `container` | the dev images under [apple/container](https://github.com/apple/container) | `container` (Apple silicon) |

### With Docker (default)

```sh
make containerization                  # cctl, signed with the virtualization entitlement
make init                              # vminitd + initfs in Docker, then vminit:latest locally
make -C kernel TARGET_ARCH=x86_64      # kernel in Docker → bin/vmlinuz-x86_64
```

The first run builds the dev images, which takes a while.

### With acola

```sh
make containerization
make init LINUX_RUNNER=acola ACOLA_HOST=HOST
make -C kernel TARGET_ARCH=x86_64 LINUX_RUNNER=acola ACOLA_HOST=HOST
```

Or `export LINUX_RUNNER=acola ACOLA_HOST=HOST` once. Only the outputs (`vminitd/bin/`,
`bin/initfs.ext4`, `bin/init.rootfs.tar.gz`, the kernel images) come back into the tree;
SwiftPM's scratch directory (`ACOLA_SCRATCH_ROOT`) and the kernel build tree
(`ACOLA_KBUILD_ROOT`) stay on the host under `~/.cache`, kept for the next build.

### Run

```sh
script -q /dev/null ./bin/cctl run -k bin/vmlinuz-x86_64 uname -a
```

- Use the bzImage (`vmlinuz-x86_64`): on Intel, Virtualization.framework does not boot the ELF
  `vmlinux-x86_64`.
- `cctl run` needs a terminal; `script` gives it one in scripts. Put no `--` before the command.
- Integration tests: `./bin/containerization-integration -k bin/vmlinuz-x86_64 -f "NAME"`.
  The runc tests need `make fetch-runc` and a rebuilt initfs; remove `bin/init.block` after
  rebuilding it, or the suite keeps the old one. On the Intel Mac 215 of 216 pass; the one skip
  is nested virtualization.

## Setting up an acola build host

The host needs Linux with FUSE and unprivileged user namespaces (acola's requirement) and the
guest's architecture: x86_64 for Intel Macs.

1. **The acola agent:** `acola --install HOST`.

2. **Swift and its Static Linux SDK**, the versions pinned in `vminitd/Makefile`
   (`SWIFT_VERSION`, `SWIFT_SDK_URL`, `SWIFT_SDK_CHECKSUM`), under `~/.acola/env`, acola's
   toolchain directory:

   ```sh
   export SWIFTLY_HOME_DIR=$HOME/.acola/env/swiftly \
          SWIFTLY_BIN_DIR=$HOME/.acola/env/bin \
          SWIFTLY_TOOLCHAINS_DIR=$HOME/.acola/env/swiftly/toolchains
   d=$(mktemp -d) && cd "$d"
   curl -fsSLO "https://download.swift.org/swiftly/linux/swiftly-$(uname -m).tar.gz"
   tar zxf "swiftly-$(uname -m).tar.gz"
   ./swiftly init --quiet-shell-followup --assume-yes --skip-install --no-modify-profile
   cd && rm -rf "$d"
   export PATH=$SWIFTLY_BIN_DIR:$PATH
   swiftly install <SWIFT_VERSION> --use --assume-yes   # then apt-get install what it lists
   swift sdk install <SWIFT_SDK_URL> --checksum <SWIFT_SDK_CHECKSUM>
   ```

   SwiftPM keeps SDKs in `~/.swiftpm/swift-sdks`; to keep them under `~/.acola/env` too, move
   that directory to `~/.acola/env/swiftpm/swift-sdks` and leave a symlink in its place.

3. **acola's profile.** acola sources `~/.acola/env/profile` with `sh` before every build. Add
   (swiftly's own `env.sh` needs bash, so set its variables directly):

   ```sh
   export PATH="$HOME/.acola/env/bin:$PATH"
   export SWIFTLY_HOME_DIR=$HOME/.acola/env/swiftly SWIFTLY_BIN_DIR=$HOME/.acola/env/bin SWIFTLY_TOOLCHAINS_DIR=$HOME/.acola/env/swiftly/toolchains
   ```

4. **System packages:** `e2fsprogs` for the initfs (without root, `scripts/build-initfs.sh` uses
   `mke2fs -d` instead of a loop mount), and the kernel toolchain: `gcc`, `make`, `flex`,
   `bison`, `bc`, `libelf-dev`, `libssl-dev`, `curl`.

Check: `ssh HOST 'sh -c ". ~/.acola/env/profile && swift --version && swift sdk list"'`.

### Troubleshooting

- **`module '…' is defined in both …` / `cannot load underlying module`:** the scratch
  directory was built by another toolchain (e.g. after moving Swift). Remove
  `ACOLA_SCRATCH_ROOT` on the host and build again.
- **`Bad substitution` when sourcing swiftly's `env.sh`:** it needs bash; acola runs the
  profile with `sh`. Use the exports in step 3.
