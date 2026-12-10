## ADDED Requirements

### Requirement: container runs on an Intel Mac

On an x86_64 Mac, `container system start` SHALL install an x86_64 bzImage as the default
kernel, and `container run` of a `linux/amd64` image SHALL run it.

#### Scenario: First start and run

- **WHEN** `container system start --enable-kernel-install` and then `container run alpine uname -m` run on an Intel Mac
- **THEN** the default kernel is kata's amd64 bzImage, and the container prints `x86_64`
