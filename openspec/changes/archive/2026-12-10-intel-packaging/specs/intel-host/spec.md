## ADDED Requirements

### Requirement: x86_64 installer package

The fork SHALL produce an installer package whose binaries are x86_64 and whose
`cluster-shim` is x86-64, so that `container` installs and runs on an Intel Mac.

#### Scenario: Package contents

- **WHEN** `make release` runs on an Intel Mac with an x86_64 `cluster-shim`
- **THEN** every Mach-O in the package is x86_64, and the bundled `cluster-shim` is an x86-64 ELF
