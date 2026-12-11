## ADDED Requirements

### Requirement: macOS 15 on Intel within upstream's limits

The forks SHALL run on an Intel Mac with macOS 15 within upstream's macOS 15 limits: the
B0/B1 checks, the integration suite and `container run` and `container build` SHALL pass.

#### Scenario: An Intel Mac with macOS 15

- **WHEN** CI's binaries and the released `container` package run on an Intel Mac with macOS 15
- **THEN** containers boot and build, Rosetta and nested virtualization are refused, and only the default network exists, with containers isolated from each other
