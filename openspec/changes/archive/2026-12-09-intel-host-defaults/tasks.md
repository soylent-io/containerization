## 1. VZ instance (containerization)

- [x] 1.1 Rosetta: replace the three `fatalError`s with the `unsupported` error (D3)
- [x] 1.2 Nested virt: `isNestedVirtualizationSupported` false on x86_64 (D1)
- [x] 1.3 Kernel: refuse an ELF kernel on x86_64 before building the configuration (D2)

## 2. Defaults (containerization)

- [x] 2.1 `Makefile`: kata package and kernel by `KERNEL_ARCH`; `tar -xf` (D4)
- [x] 2.2 `cctl run`: kernel and image config for the host platform; remove the `arm64` platform helper
- [x] 2.3 `cctl` kernel command: throw on an unknown platform

## 3. Integration suite (containerization)

- [x] 3.1 `PodTests.swift`: unpack the rootfs directory for the host platform
- [x] 3.2 `Suite.swift`: `-m 1` cleanup by name (D5)

## 4. Checks (Intel Mac)

- [x] 4.1 kata `vmlinuz.container` (3.17.0, Linux 6.12.28) boots with `cctl run` (Q5)
- [x] 4.2 `cctl run` with the ELF kernel, `--virtualization` and `--rosetta` each fail with their error, no crash
- [x] 4.3 `cctl run` of busybox reads the amd64 image config and runs
- [x] 4.4 Integration tests matching "exec" pass with `-m 1` (13 passed, 5 skipped)
- [x] 4.5 Full integration suite with `-m 4`: record passes, failures and skips. 193/216 passed, 0 failed, 23 skipped (22: runc not fetched; 1: nested virt unsupported), 255 s
- [x] 4.6 The integration suite builds for Linux through acola (musl SDK): only the existing `adjustLimits` glibc-only code fails (F-suite-rlimit-musl)
- [x] 4.6a runc tests: `make fetch-runc`, rebuild the initfs with runc (acola), rerun the 22 runc tests. runc v1.5.1 amd64 in the initfs (`./sbin/runc`); 22/22 passed (`bin/init.block` removed first, else the suite reuses the old one)
- [x] 4.7 Docker guest build path (`LINUX_RUNNER=docker`): record the result (D-guest-build). Partial, stopped by the user: `make linux-image` and `make vminitd` pass on amd64; `make init` and the kernel build not run to the end (F-docker-path)

## 5. Record

- [x] 5.1 `findings.md`: Q5, the Linux build findings, the suite results
- [x] 5.2 Reference README: Q5 answered; B1 row links this change
