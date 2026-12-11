## Why

D-macos-15 supports macOS 15 on Intel once an Intel Mac with macOS 15 has run the checks.
Block B8.

## What Changes

- Run B0/B1's checks, the integration suite and B3's `container` checks on an Intel Mac with
  macOS 15, and record what differs from macOS 26.
- containerization `ci-intel.yml`: upload `libswiftCompatibilitySpan.dylib` with the macOS
  binaries, which macOS 15 lacks (F-macos15-span).

## Capabilities

### Modified Capabilities

- `intel-host`: macOS 15 on Intel.

## Impact

- containerization: `.github/workflows/ci-intel.yml`; the reference docs.
