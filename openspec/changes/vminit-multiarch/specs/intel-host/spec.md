## ADDED Requirements

### Requirement: The init image is published for amd64

The fork SHALL publish `ghcr.io/soylent-io/containerization/vminit:<version>` as one
multi-arch image with `linux/arm64/v8` and `linux/amd64`.

#### Scenario: Pulled on an Intel Mac

- **WHEN** the published tag is pulled on an x86_64 Mac
- **THEN** the `linux/amd64` image is used, and a container boots with it
