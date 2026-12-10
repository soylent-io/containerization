## Why

`container` ships as an arm64 installer built on Apple's ARM64 runner, with an aarch64
`cluster-shim` (F-pkg-arm64). Block B5: an installer for Intel Macs.

## What Changes

- `make release` on an Intel Mac, with an x86_64 `cluster-shim`, gives an x86_64 installer (no
  source change beyond B3's host-arch `cluster-shim` default).
- container: workflow `release-intel.yml` — `cluster-shim` (x86_64) on GitHub-hosted Ubuntu, the
  package on GitHub's `macos-15-intel`, signed and notarized, and a draft prerelease on a
  `*-multiarch.*` tag. A push to intel-host builds unsigned, filling the caches.

**Apple silicon:** unchanged; upstream's release workflow is untouched.

## Capabilities

### Modified Capabilities

- `intel-host`: an x86_64 installer package.

## Impact

- container: `.github/workflows/release-intel.yml`.
