## ADDED Requirements

### Requirement: CI builds and tests the x86_64 port

The forks SHALL build and unit-test x86_64 on GitHub-hosted `macos-15-intel` runners, and SHALL
run the integration suite, which boots VMs, only on a self-hosted Intel Mac.

#### Scenario: A push to intel-host

- **WHEN** a commit is pushed to `intel-host` of soylent-io/containerization
- **THEN** CI builds the x86_64 guest and the macOS binaries, runs the unit tests on hosted runners, and runs the integration suite on the self-hosted Intel Mac

#### Scenario: A cancelled integration run

- **WHEN** an integration run is cancelled while VMs are running
- **THEN** the next run, or the cancelled run's last step, kills the test processes it left, so they don't hold vmnet networks
