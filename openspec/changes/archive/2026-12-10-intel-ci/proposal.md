## Why

The forks need CI that builds and tests the x86_64 port and runs its VMs on Intel hardware,
and release builds that reuse their cache. Block B6.

## What Changes

- containerization `ci-intel.yml`: guest build (Ubuntu), macOS build and unit tests
  (`macos-15-intel`), integration tests on the self-hosted Intel Mac only (F-hosted-vz). The
  integration job kills test processes a cancelled run left behind, before and after the tests.
- container `ci-intel.yml`: build and unit tests on `macos-15-intel`; `release-intel.yml`
  builds the package there.
- `.build` caches keyed by runner image as well as Swift version and sources (F-release-rebuild).
- Kernels were built and published with `-multiarch` tags (`kernel-build.yml`) for
  `0.60.0-multiarch.2`, then moved to lima-driver-ac and removed here.

## Capabilities

### Modified Capabilities

- `intel-host`: CI for the x86_64 port.

## Impact

- containerization: `.github/workflows/ci-intel.yml`.
- container: `.github/workflows/ci-intel.yml`, `release-intel.yml`,
  `.github/actions/setup-macos-build`.
