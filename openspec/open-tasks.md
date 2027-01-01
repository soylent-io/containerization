# Open tasks

Open work on the Intel-host forks (containerization, container, container-builder-shim). Upstream PRs and queued branches are listed in [reference/socktainer/upstream.md](reference/socktainer/upstream.md).

## Gaps in container 1.8.0-multiarch.14, fixed in 1.8.0-multiarch.15

- [x] An API server crash stops all running containers.
- [x] While InternetSharing hangs, a container on an existing network starts without networking and without an error.
- [x] Startup with a hung InternetSharing waits for each stored network.

## Tests

- [x] Free page reporting under macOS memory pressure: freed memory went back to macOS (2026-12-29, Intel).
- [x] Recovery after InternetSharing was killed, and the network creation time limit (2026-12-31, Intel).

## Upstream

- [ ] Open the queued PRs as slots free up (3 open per repository).
- [ ] `container system start` time limit: prepared; needs `stats-timeout-upstream` in a containerization release.
- [ ] `--memory-reclaim balloon`: prepared; needs apple/containerization#1000, `upstream/balloon-stats` and `stats-timeout-upstream` in a release.
- [ ] `--memory-reclaim report`: needs free page reporting.

## Fork

- [ ] Free page reporting: needs a test on Apple silicon with macOS 27.
- [ ] ext4 export and unpack drop fifos, sockets and device files (`docker cp` into a stopped container, volume copy-up, export, commit). `EXT4Reader+Export.swift`, `EXT4.Formatter.create`, `Formatter+Unpack.swift`; `WriteEntry` needs the device number. Also in apple/containerization.
- [ ] ext4 export turns timestamp 0 (1970) into `Date.distantPast`, which comes back as 1901 (`EXT4Reader+Export.swift`). Tell socktainer the release that has both fixes.

## Done

- [x] The `--memory-reclaim` fixes from `upstream/memory-reclaim` (1.8.0-multiarch.16).
- [x] Renaming running containers (1.8.0-multiarch.15; upstream branch `upstream/rename-running`).
