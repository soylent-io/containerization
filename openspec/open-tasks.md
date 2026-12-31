# Open tasks

Open work on the Intel-host forks (containerization, container, container-builder-shim). Upstream PRs and queued branches are listed in [reference/intel-host/upstream.md](reference/intel-host/upstream.md).

## Known gaps in container 1.8.0-multiarch.14

- [ ] An API server crash stops all running containers. Fixed on `socktainer`, passed a live crash test, not released.
- [ ] While InternetSharing hangs, a container on an existing network starts without networking and without an error. Fixed on `socktainer`, not tried with a real hang, not released.
- [ ] Startup with a hung InternetSharing waits for each stored network. Fixed on `socktainer`, not tried with a real hang, not released.

## Tests

- [x] Free page reporting under macOS memory pressure: freed memory went back to macOS (2026-12-29, Intel).
- [ ] Recovery after a real InternetSharing crash, and the network creation time limit.

## Upstream

- [ ] Open the queued PRs as slots free up (3 open per repository).
- [ ] `container system start` time limit: needs `stats-timeout-upstream` in a containerization release.
- [ ] `--memory-reclaim`: needs apple/containerization#1000 and free page reporting.
- [ ] Free page reporting: needs a test on Apple silicon with macOS 27.

## In progress

- [ ] Renaming running containers: on `socktainer`, works in a live test, not released.
