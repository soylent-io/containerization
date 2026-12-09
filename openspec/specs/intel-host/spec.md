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
