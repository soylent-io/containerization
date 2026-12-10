## Why

Users need to know that the forks run on Intel Macs, how to install them, and what does not
work there; upstream's docs say Apple silicon only. Block B7.

## What Changes

- containerization `README.x86_64.md`: the Intel limits spelled out (no Rosetta, no nested
  virtualization, `linux/amd64` containers only, bzImage kernel), the published artifacts and
  their tags, a pointer to `container`; the stale `-m 2` note replaced (B1 fixed `-m 1`).
- container `README.x86_64.md` (new): requirements, install from the signed package, what
  differs from Apple silicon, build and release notes.
- container `README.md`: the Requirements line points to `README.x86_64.md`.
- container `docs/container-system-config.md`: defaults that B3/B4 changed (Rosetta per arch,
  the fork's builder and init images, the Intel kernel).

## Capabilities

### Modified Capabilities

- `intel-host`: documented requirements and limits.

## Impact

- containerization: `README.x86_64.md`.
- container: `README.x86_64.md`, `README.md`, `docs/container-system-config.md`.
