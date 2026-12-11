# intel-host Specification

## Purpose
What holds when Containerization runs on an Intel (x86_64) Mac with macOS 26. The plan is in `openspec/reference/intel-host/`.

## Requirements

### Requirement: An amd64 container runs on an Intel Mac

On an x86_64 Mac with macOS 26, Containerization SHALL boot a Linux VM on
Virtualization.framework with an x86_64 kernel and an x86_64 `vminitd`, and SHALL run a
`linux/amd64` container in it with network access, virtiofs bind mounts and exec.

#### Scenario: Run a container with cctl

- **WHEN** `cctl run` is given a `linux/amd64` image on an x86_64 Mac with macOS 26
- **THEN** the VM boots and the container's process runs to completion with its exit code
- **AND** the container reaches the network and reads and writes a bind-mounted host directory

#### Scenario: Exec into a running container

- **WHEN** a second process is executed in the running container
- **THEN** it runs and its output reaches the caller

### Requirement: An Intel Mac boots a bzImage kernel

On an x86_64 Mac, Containerization SHALL boot an x86_64 bzImage kernel, and SHALL refuse an
ELF kernel image with an `invalidArgument` error that names the file and asks for a bzImage,
before the VM is configured. `make fetch-default-kernel` SHALL install a bzImage on x86_64.

#### Scenario: ELF kernel given

- **WHEN** `cctl run -k` is given an ELF `vmlinux` on an x86_64 Mac
- **THEN** it fails with an error naming the file as an ELF image and asking for a bzImage
- **AND** no VM is started

#### Scenario: Default kernel on Intel

- **WHEN** `make fetch-default-kernel` runs on an x86_64 Mac
- **THEN** `bin/vmlinuz-x86_64` is kata's amd64 `vmlinuz.container`, and a container boots with it

### Requirement: Nested virtualization is refused on an Intel Mac

On an x86_64 Mac, a VM requested with nested virtualization SHALL fail with an
`unsupported` error before it starts, whatever Virtualization.framework reports.

#### Scenario: Nested virtualization requested

- **WHEN** a container is run with nested virtualization on an x86_64 Mac
- **THEN** it fails with `nested virtualization is not supported on the platform`

### Requirement: Rosetta is refused on an Intel Mac

On a host that is not arm64, a VM requested with Rosetta SHALL fail with an `unsupported`
error, and SHALL NOT terminate the process.

#### Scenario: Rosetta requested

- **WHEN** a container is run with Rosetta on an x86_64 Mac
- **THEN** it fails with `rosetta is only supported on arm64 hosts`

### Requirement: The init image is published for amd64

The fork SHALL publish `ghcr.io/soylent-io/containerization/vminit:<version>` as one
multi-arch image with `linux/arm64/v8` and `linux/amd64`.

#### Scenario: Pulled on an Intel Mac

- **WHEN** the published tag is pulled on an x86_64 Mac
- **THEN** the `linux/amd64` image is used, and a container boots with it

### Requirement: container runs on an Intel Mac

On an x86_64 Mac, `container system start` SHALL install an x86_64 bzImage as the default
kernel, and `container run` of a `linux/amd64` image SHALL run it.

#### Scenario: First start and run

- **WHEN** `container system start --enable-kernel-install` and then `container run alpine uname -m` run on an Intel Mac
- **THEN** the default kernel is kata's amd64 bzImage, and the container prints `x86_64`

### Requirement: container build works on an Intel Mac

On an x86_64 Mac, `container build` SHALL run its builder from an amd64 builder image without
Rosetta, and SHALL build `linux/amd64` images and, with emulation, multi-platform images.

#### Scenario: Build and run

- **WHEN** `container build -t t .` runs on an Intel Mac and then `container run t uname -m`
- **THEN** the build succeeds and the container prints `x86_64`

#### Scenario: Multi-platform build

- **WHEN** `container build --arch arm64 --arch amd64 -t t .` runs on an Intel Mac
- **THEN** `t` is one image with `linux/arm64` and `linux/amd64`

### Requirement: x86_64 installer package

The fork SHALL produce an installer package whose binaries are x86_64 and whose
`cluster-shim` is x86-64, so that `container` installs and runs on an Intel Mac.

#### Scenario: Package contents

- **WHEN** `make release` runs on an Intel Mac with an x86_64 `cluster-shim`
- **THEN** every Mach-O in the package is x86_64, and the bundled `cluster-shim` is an x86-64 ELF

### Requirement: Intel requirements and limits are documented

The forks SHALL document, in `README.x86_64.md` of each repository, the Intel Mac requirements,
how to install `container`, and the Intel limits: no Rosetta, no nested virtualization,
`linux/amd64` containers only, and a bzImage kernel.

#### Scenario: A user on an Intel Mac

- **WHEN** a user opens `README.md` of soylent-io/container
- **THEN** its Requirements section links to `README.x86_64.md`, which says how to install and what does not work on Intel

### Requirement: CI builds and tests the x86_64 port

The forks SHALL build and unit-test x86_64 on GitHub-hosted `macos-15-intel` runners, and SHALL
run the integration suite, which boots VMs, only on a self-hosted Intel Mac.

#### Scenario: A CI run on intel-host

- **WHEN** CI runs on `intel-host` of soylent-io/containerization, by hand or for a pull request
- **THEN** CI builds the x86_64 guest and the macOS binaries, runs the unit tests on hosted runners, and runs the integration suite on the self-hosted Intel Mac

#### Scenario: A cancelled integration run

- **WHEN** an integration run is cancelled while VMs are running
- **THEN** the next run, or the cancelled run's last step, kills the test processes it left, so they don't hold vmnet networks

### Requirement: macOS 15 on Intel within upstream's limits

The forks SHALL run on an Intel Mac with macOS 15 within upstream's macOS 15 limits: the
B0/B1 checks, the integration suite and `container run` and `container build` SHALL pass.

#### Scenario: An Intel Mac with macOS 15

- **WHEN** CI's binaries and the released `container` package run on an Intel Mac with macOS 15
- **THEN** containers boot and build, Rosetta and nested virtualization are refused, and only the default network exists, with containers isolated from each other
