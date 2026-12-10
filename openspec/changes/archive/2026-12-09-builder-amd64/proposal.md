## Why

`container build` runs BuildKit from `ghcr.io/apple/container-builder-shim/builder`, which is
arm64 only, and the builder is started as `linux/arm64/v8` with Rosetta on
(F-cli-builder-arm64, F-cli-rosetta-default, F-builder-arm64-only). Block B4.

## What Changes

- Fork `soylent-io/container-builder-shim`: the Dockerfile declares `TARGETOS`/`TARGETARCH`
  and cross-compiles on `$BUILDPLATFORM` (it always built an arm64 shim); a workflow publishes
  `ghcr.io/soylent-io/container-builder-shim/builder:<version>` for both platforms. Offered
  upstream: apple/container-builder-shim#113.
- container: builder image from the fork (`0.13.3-multiarch.1`); builder platform is the host's;
  Rosetta only on arm64 (default off elsewhere), so the shim runs with `--enable-qemu`.

## Capabilities

### Modified Capabilities

- `intel-host`: `container build` works on an Intel Mac.

## Impact

- container-builder-shim (new fork): `Dockerfile`, `.github/workflows/builder-publish.yml`.
- container: `Package.swift`, `ContainerSystemConfig.swift`, `Builder+Start.swift`.
