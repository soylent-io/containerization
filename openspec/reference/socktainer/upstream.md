# Upstream status

Fork changes on `socktainer` and where each stands upstream. Checked 2027-01-01.

Upstream PRs are capped at 3 open per author per repository, so prepared branches wait
for a slot. "Queued" means a branch on the fork rebased onto `upstream/main`, with its PR
description in [`pr-drafts/`](pr-drafts/) (named after the branch). Branches on
`soylent-io/containerization` and `soylent-io/container`.

## containerization (apple/containerization)

| Change | Fork commit | Upstream |
|---|---|---|
| Host platform instead of hard-coded arm64; Linux pieces built for the host | f5aae04, afd4f6e | [#1042](https://github.com/apple/containerization/pull/1042) open |
| Multi-arch `vminit` image | 42fe4bc | [#1043](https://github.com/apple/containerization/pull/1043) open |
| `LinuxContainer` pause and resume | cd463ec | [#1051](https://github.com/apple/containerization/pull/1051) open |
| VZ hotplug through the virtiofs share | 5687d10 | queued: [`vz-hotplug-upstream`](pr-drafts/vz-hotplug-upstream.md) |
| Retry mounting what was just shared with a running VM | 3c26b1c, 6900ccd | part of `vz-hotplug-upstream` |
| `LinuxPod` copyIn, copyOut, pause and resume | bfa1d65 | queued: [`pod-parity-upstream`](pr-drafts/pod-parity-upstream.md) |
| Wait up to 60 s for the guest agent | 4e24475 | queued: [`agent-wait-deadline`](pr-drafts/agent-wait-deadline.md) |
| VZ memory balloon | `memory-balloon` | [#1000](https://github.com/apple/containerization/pull/1000) open (not ours); test follow-up [JaewonHur/containerization#1](https://github.com/JaewonHur/containerization/pull/1) |
| Memory balloon's size and target, and the guest's available memory, in statistics | b1c1e75, d020463 | queued: [`upstream/balloon-stats`](pr-drafts/upstream/balloon-stats.md), stacked on #1000 |
| `LinuxPod.setContainerMemoryLimit` | 4ae0303 | queued: [`balloon-memory-limit`](pr-drafts/balloon-memory-limit.md) (independent of #1000) |
| `LinuxPod.removeContainer`: re-add a stopped container's ID | 5e7b496 | queued: [`pod-container-restart`](pr-drafts/pod-container-restart.md) |
| Safe-to-retry container stop and delete in the guest | 5e7b496 | queued: [`pod-failure-hardening`](pr-drafts/pod-failure-hardening.md), stacked on `pod-container-restart` |
| Looser `waitAsync` pool-responsiveness bound (test flake) | 8519a90 | queued: [`wait-async-test-flake`](pr-drafts/wait-async-test-flake.md) |
| `"layers": null` and `"diff_ids": null` in image manifests | e8596bc | queued: [`null-layers-upstream`](pr-drafts/null-layers-upstream.md) |
| `vminitd`: umask race, repeated memory log messages | cb6122b, ed7a88a | queued: [`vminitd-fixes-upstream`](pr-drafts/vminitd-fixes-upstream.md) |
| Guest time set as soon as the agent connects | a25addc | queued: [`agent-time-upstream`](pr-drafts/agent-time-upstream.md) |
| About 30 MB less memory per VM: no huge pages for `vminitd`, smaller free-memory reserve | 705c9fb | queued: [`guest-memory-upstream`](pr-drafts/guest-memory-upstream.md) |
| `vmexec` runs from the `vminitd` binary | 6fb9e10 | queued: [`single-guest-binary`](pr-drafts/single-guest-binary.md) |
| Free page reporting | 6847e77, 9951c4a, 509df1b (Intel, private API) | queued: [`free-page-reporting-upstream`](pr-drafts/free-page-reporting-upstream.md), a rewrite for macOS 27's public API on Apple silicon; compiles and passes its unit tests with Xcode 27, not run with a VM yet. Related: [#1082](https://github.com/apple/containerization/issues/1082) |
| Concurrent guest setup | 4bcbb7e, 74f44e4 | queued: [`concurrent-setup-upstream`](pr-drafts/concurrent-setup-upstream.md), stacked on `pod-failure-hardening` |
| Integration tests: plain NAT tests one at a time | 65df810 | queued: [`serial-nat-tests-upstream`](pr-drafts/serial-nat-tests-upstream.md) |
| Timeout for container statistics | 158f1f5 | queued: [`stats-timeout-upstream`](pr-drafts/stats-timeout-upstream.md) |
| Special files and 1970 timestamps when an ext4 image is rebuilt | cd21522 | queued: [`upstream/ext4-special-files`](pr-drafts/upstream/ext4-special-files.md) |
| Kernel 6.18.67 build | — | [#1046](https://github.com/apple/containerization/pull/1046) closed |

Fork only: Intel CI and its fixes, `README.x86_64.md`, `openspec/`.

## container (apple/container)

| Change | Fork commit | Upstream |
|---|---|---|
| Host platform instead of arm64 | b384b458 | [#2631](https://github.com/apple/container/pull/2631) open |
| Cluster nodes request Rosetta only on arm64 hosts | 686813a7 | [#2631](https://github.com/apple/container/pull/2631) (added) |
| vmnet bridge anchor and its fixes | 0b0841d8, a3a90f1f, e3810141, 07319bd9 | [#2633](https://github.com/apple/container/pull/2633) open, stacked on [#2357](https://github.com/apple/container/pull/2357) (not ours) |
| Requested addresses for network attachments (`--ip`) | cd2d49f3 | [#2642](https://github.com/apple/container/pull/2642) open |
| `container rename` for stopped containers | cf566ccb, 166d3997 | queued: [`container-rename`](pr-drafts/container-rename.md) |
| `container rename` for running containers | f49c1f9a, 51cc9f4d | queued: [`upstream/rename-running`](pr-drafts/upstream/rename-running.md), stacked on `upstream/apiserver-reconnect`; includes its own version of `container-rename` |
| Keep the cause's error code when wrapping bootstrap and start errors | 9d4efc2a | queued: [`bootstrap-error-codes`](pr-drafts/bootstrap-error-codes.md) |
| Keep caller-owned fds open when an XPC request fails | d6747732 | queued: [`xpc-fd-ownership`](pr-drafts/xpc-fd-ownership.md) |
| Wait for launchd to remove a job after bootout | b16528cd | queued: [`bootout-wait`](pr-drafts/bootout-wait.md) |
| `container pause` and `unpause` | fa276466 | queued: [`up-pause-resume`](pr-drafts/up-pause-resume.md) (needs #1051) |
| Runtime helper runs the container in a `LinuxPod`; `--network container:<id>` | 3088f967 | queued: [`up-network-container`](pr-drafts/up-network-container.md), stacked on `up-pause-resume` (needs VZ hotplug and the pod changes) |
| `container update --memory` | 3a7c8fb3 | queued: [`up-memory-update`](pr-drafts/up-memory-update.md), stacked on `up-network-container` (needs #1000 and `balloon-memory-limit`) |
| Late exits stop a new run; containers stuck after a failed start | fe6d88db, acd02ea4 | queued: [`late-exits-upstream`](pr-drafts/late-exits-upstream.md) |
| Integration tests in a deep checkout | 7d22b103 | queued: [`test-short-path-upstream`](pr-drafts/test-short-path-upstream.md) |
| Networks start again after InternetSharing was restarted | 3162f96a, 551bcd51 | queued: [`network-recovery-upstream`](pr-drafts/network-recovery-upstream.md), stacked on #2642 |
| Refuse a container runtime signed differently from the network helper | a1b435dc | queued: [`network-signer-upstream`](pr-drafts/network-signer-upstream.md) |
| Report a hung InternetSharing after 10 s, also when a container starts; wait for it once at startup | a1b435dc, 1dd526e0, 57f14f93, 9e4f316a | queued: [`network-hang-upstream`](pr-drafts/network-hang-upstream.md), stacked on #2633 |
| Networks that failed at startup start on demand | c14615cc | queued: [`upstream/failed-networks`](pr-drafts/upstream/failed-networks.md), stacked on `network-hang-upstream` |
| `container system start` no longer waits forever | a1b435dc | queued: [`upstream/system-start-timeout`](pr-drafts/upstream/system-start-timeout.md) (needs a containerization release with `stats-timeout-upstream`; doesn't build before) |
| Wait up to 10 s, not 1 s, for the network list | 95915ede | queued: [`upstream/network-list-timeout`](pr-drafts/upstream/network-list-timeout.md) |
| Start and stop unrelated containers concurrently | a6660248 | queued: [`concurrent-start-upstream`](pr-drafts/concurrent-start-upstream.md), a standalone version, stacked on `late-exits-upstream` |
| Containers keep running when the API server crashes; launchd restarts it | c8b3afef, 1e1f0454 | queued: [`upstream/apiserver-reconnect`](pr-drafts/upstream/apiserver-reconnect.md), stacked on `concurrent-start-upstream` |
| Change the mounts of a stopped container (`container update --mount`) | 0387e5ae | queued: [`update-mounts-upstream`](pr-drafts/update-mounts-upstream.md), stacked on `up-memory-update` |
| Memory reclaim (`--memory-reclaim balloon`), balloon in `container stats` | 9d94b2a7, 45d1c1fe, 0d16b69f, 43bd8089, b8620e95 | queued: [`upstream/memory-reclaim`](pr-drafts/upstream/memory-reclaim.md), stacked on `up-memory-update` (needs #1000, `upstream/balloon-stats` and `stats-timeout-upstream`) |
| `--memory-reclaim report` | f619dc78 | not prepared: needs free page reporting |
| Default to Containerization's kernel | — | [#2632](https://github.com/apple/container/pull/2632) closed |

Fork only: x86_64 release packages and Intel CI, `update-container.sh` changes,
`README.x86_64.md`, containerization version pins.
