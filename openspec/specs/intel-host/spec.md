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
