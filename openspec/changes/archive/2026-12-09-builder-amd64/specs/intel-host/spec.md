## ADDED Requirements

### Requirement: container build works on an Intel Mac

On an x86_64 Mac, `container build` SHALL run its builder from an amd64 builder image without
Rosetta, and SHALL build `linux/amd64` images and, with emulation, multi-platform images.

#### Scenario: Build and run

- **WHEN** `container build -t t .` runs on an Intel Mac and then `container run t uname -m`
- **THEN** the build succeeds and the container prints `x86_64`

#### Scenario: Multi-platform build

- **WHEN** `container build --arch arm64 --arch amd64 -t t .` runs on an Intel Mac
- **THEN** `t` is one image with `linux/arm64` and `linux/amd64`
