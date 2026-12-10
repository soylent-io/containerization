## 1. Build (Intel Mac with macOS 26)

- [x] 1.1 Record the machine: model, CPU, macOS build, Xcode and Swift versions (Q3). MacBookPro16,2, i5-1038NG7, 16 GB, macOS 26.7.3 (25G342); Command Line Tools only (no Xcode), Swift 6.3.3 (`x86_64-apple-macosx26.0`); no Swift SDKs installed (the Static Linux SDK is needed for 1.3)
- [x] 1.2 `swift build --product cctl` on the Intel Mac; sign with `signing/` entitlements as `make` does. `make containerization`: x86_64 Mach-O, `com.apple.security.virtualization`, 668 s
- [x] 1.3 Build `vminitd` and `vmexec` with `make -C vminitd` (S2) and the initfs with `scripts/build-initfs.sh`. Built on acola-builder (x86_64 Linux) through acola, not on the Mac (D-guest-build): static x86-64 ELF; initfs via `mke2fs -d`
- [x] 1.4 Build `kernel/vmlinuz-x86_64` and an uncompressed `vmlinux` from `kernel/config-x86_64` (`make -C kernel TARGET_ARCH=x86_64`). Built on acola-builder (`LINUX_RUNNER=acola`, 2 min): Linux 6.18.5, bzImage 11 MB, ELF 42 MB

## 2. Boot (Intel Mac with macOS 26)

- [x] 2.1 `cctl run` a `linux/amd64` image (e.g. `alpine`) with the bzImage; then with the `vmlinux`; record which boots (Q1). bzImage boots (alpine 3.16, `uname -m` x86_64, ~6.4 s per run); ELF `vmlinux` fails: VZErrorDomain Code=1 "The virtual machine failed to start."
- [x] 2.2 In the container: network to the internet and to the host (vmnet), a virtiofs bind mount read and write, `exec` of a second process (Q6). NAT 192.168.64.0/24, DNS via the gateway, HTTP and HTTPS out; `--mount` virtiofs read and write both ways; exec: integration tests "multiple execs without delete" and "container exec joins init namespaces" pass (`-m 2`, after the Suite.swift platform fix)
- [x] 2.3 Request nested virt: expect the `.unsupported` error, not a crash (F-nested-guarded). **Not as expected:** VZ reports `isNestedVirtualizationSupported` true and starts the VM, but the guest has no VMX and no `/dev/kvm` (F-nested-intel-noop). The requirement moves to B1 (an arch guard)

## 3. Record

- [x] 3.1 `findings.md`: what booted, what failed and why, the fixes needed for B1
- [x] 3.2 Reference README: answer Q1 and Q6 (and Q5 if known); link this change's archive in B0's row once merged. Q1, Q6 answered; Q5 narrowed; archive linked
- [x] 3.3 If VZ cannot run the guest on Intel: revisit D-stay-on-vz in `decisions.md` before starting B1. It can; D-stay-on-vz holds
