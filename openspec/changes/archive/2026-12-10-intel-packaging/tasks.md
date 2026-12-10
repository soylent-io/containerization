## 1. Build (container)

- [x] 1.1 `cluster-shim` for x86_64 (B3 1.4; acola and GitHub-hosted Ubuntu)
- [x] 1.2 `make release` on the Intel Mac: `container-installer-unsigned.pkg`, 183 MB, 16.5 min
- [x] 1.3 `release-intel.yml`: shim on Ubuntu, package on `macos-15-intel` (D2), draft prerelease on tag

## 2. Checks

- [x] 2.1 Package contents: every Mach-O is x86_64, `cluster-shim` is a static x86-64 ELF, the runtime has `com.apple.security.virtualization`, `container --version` is `1.7.1-multiarch.1` [v: `pkgutil --expand-full`, `file`, `codesign`]
- [x] 2.2 Install the package on the Intel Mac; `container system start`, `run`, `build` (see 3.4)
- [x] 2.3 `release-intel.yml` runs on a tag and publishes the draft (see 3.8)

## 3. Signing and notarization

- [x] 3.1 Makefile: `SIGNING_ID_PREFIX`, `PKG_IDENTIFIER` (defaults unchanged); the fork signs as `io.soylent.container.*`
- [x] 3.2 Binaries signed with Developer ID Application, hardened runtime, timestamp; notarization Accepted, no issues [v: `notarytool`, submission 34fbe135]
- [x] 3.3 Developer ID Installer (own certificate, key made on the Intel Mac): `productsign`, notarized (Accepted, no issues), stapled; `spctl`: Notarized Developer ID [v]
- [x] 3.4 Installed the signed package: `system start`, `run` (x86_64, network via vmnet), multi-arch `build` work under the hardened runtime [v: run]
- [x] 3.6 `make release-signed` (`scripts/sign-release.sh`, settings from `.env`/`dot.env`): signed, notarized, stapled in 6.9 min [v: `spctl`]
- [x] 3.7 Secrets uploaded (`scripts/push-signing-secrets.sh`)
- [x] 3.8 The release workflow signs and notarizes on `macos-15-intel` and creates the draft release: `container-1.7.1-multiarch.1-x86_64-installer-signed.pkg`, 175 MB, accepted [v: run 48433924438]
- [x] 3.5 Certificates: Developer ID Application shared with stint (owner's choice); Developer ID Installer container's own

## 4. CI caches

- [x] 4.1 `cluster-shim` job: SDK and build cached on the default branch (`SWIFT_SDKS_PATH`, `restore-mtime`); a push to intel-host builds only `cluster-shim` to fill them. Cached: 18 s instead of about 470 s [v: rerun]
- [x] 4.2 Package job: Swift toolchain and `.build` cached on the default branch (restored: exact hit). Incremental builds do not work yet: the tag run recompiled every module (594 s); moved to B6 (F-release-rebuild)
