## Why

The `container` CLI pulls the init image `ghcr.io/apple/containerization/vminit:<version>`,
which is arm64 only (0.59.0: one manifest, `linux/arm64/v8`) [v: registry manifest]. Upstream
publishes it from Apple's self-hosted Mac runner, with jobs guarded to `apple/containerization`.
An Intel host needs an amd64 variant. Block B2 of `openspec/reference/intel-host/README.md`.

## What Changes

- New workflow `.github/workflows/vminit-publish.yml`, on a version tag or by hand: builds
  `vminitd` and the rootfs for aarch64 and x86_64 on GitHub-hosted Ubuntu, creates both
  multi-arch image with one `cctl rootfs create` on Linux, and pushes it as
  `ghcr.io/soylent-io/containerization/vminit:<version>`.
- `cctl rootfs create` takes one `--platform-string` per rootfs (upstream PR
  apple/containerization#1043, cherry-picked).
- No VM tests in it (B6); upstream's workflows stay as they are.

## Capabilities

### Modified Capabilities

- `intel-host`: the init image is published for amd64.

## Impact

- containerization: the new workflow; GHCR package `soylent-io/containerization/vminit`.
- container: none yet; B3 points `VminitConfig.defaultImage` at it.
