# Containerization on Intel (x86_64) Macs

This fork runs Containerization on Intel Macs with macOS 26: Linux `amd64` guests on
Virtualization.framework. macOS 15 is targeted too, within upstream's macOS 15 limits, but not
yet tested on Intel. Upstream supports Apple silicon only. The plan, findings and decisions
are in `openspec/reference/intel-host/`.

Limits on Intel: no Rosetta, no nested virtualization, `linux/amd64` images only.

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
- Integration tests: `./bin/containerization-integration -k bin/vmlinuz-x86_64 -m 2 -f "NAME"`
  (`-m 1` fails on macOS).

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
