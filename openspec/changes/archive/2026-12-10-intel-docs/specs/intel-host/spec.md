## ADDED Requirements

### Requirement: Intel requirements and limits are documented

The forks SHALL document, in `README.x86_64.md` of each repository, the Intel Mac requirements,
how to install `container`, and the Intel limits: no Rosetta, no nested virtualization,
`linux/amd64` containers only, and a bzImage kernel.

#### Scenario: A user on an Intel Mac

- **WHEN** a user opens `README.md` of soylent-io/container
- **THEN** its Requirements section links to `README.x86_64.md`, which says how to install and what does not work on Intel
