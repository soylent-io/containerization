# Upstream status

Fork changes on `intel-host` and where each stands upstream. Checked 2026-12-15.

Upstream PRs are capped at 3 open per author per repository, so prepared branches wait
for a slot. "Prepared" means a branch on the fork rebased onto `upstream/main`, with a PR
description drafted.

## containerization (apple/containerization)

| Change | Fork commit | Upstream |
|---|---|---|
| Host platform instead of hard-coded arm64; Linux pieces built for the host | f5aae04, afd4f6e | [#1042](https://github.com/apple/containerization/pull/1042) open |
| Multi-arch `vminit` image | 42fe4bc | [#1043](https://github.com/apple/containerization/pull/1043) open |
| `LinuxContainer` pause and resume | cd463ec | [#1051](https://github.com/apple/containerization/pull/1051) open |
| VZ hotplug through the virtiofs share | 5687d10 | prepared: `vz-hotplug-upstream` |
| `LinuxPod` copyIn, copyOut, pause and resume | bfa1d65 | prepared: `pod-parity-upstream` |
| Wait up to 60 s for the guest agent | 4e24475 | prepared: `agent-wait-deadline` |
| VZ memory balloon | `memory-balloon` | [#1000](https://github.com/apple/containerization/pull/1000) open (not ours) |
| `LinuxPod.setContainerMemoryLimit` | 4ae0303 | prepared: `balloon-memory-limit` (independent of #1000) |
| Kernel 6.18.67 build | — | [#1046](https://github.com/apple/containerization/pull/1046) closed |

Fork only: Intel CI and its fixes, `README.x86_64.md`, `openspec/`.

## container (apple/container)

| Change | Fork commit | Upstream |
|---|---|---|
| Host platform instead of arm64 | b384b458 | [#2631](https://github.com/apple/container/pull/2631) open |
| Cluster nodes request Rosetta only on arm64 hosts | 686813a7 | [#2631](https://github.com/apple/container/pull/2631) (added) |
| vmnet bridge anchor and its fixes | 0b0841d8, a3a90f1f, e3810141, 07319bd9 | [#2633](https://github.com/apple/container/pull/2633) open, stacked on [#2357](https://github.com/apple/container/pull/2357) (not ours) |
| Requested addresses for network attachments (`--ip`) | cd2d49f3 | [#2642](https://github.com/apple/container/pull/2642) open |
| `container pause` and `unpause` | 8fe531d1 | prepared: `pause-resume` (needs #1051) |
| Wait for launchd to remove a job after bootout | 213a08d5 | prepared: `bootout-wait` |
| Runtime helper runs the container in a `LinuxPod`; `--network container:<id>` | b91a74cc, 14a58cf6 | prepared: `network-container-upstream` (needs pause and the pod changes) |
| `container update --memory` | e1759ae1, 01a482c5 | prepared: `memory-update-upstream`, stacked on `network-container-upstream` (needs #1000 and `balloon-memory-limit`) |
| Default to Containerization's kernel | — | [#2632](https://github.com/apple/container/pull/2632) closed |

Fork only: x86_64 release packages and Intel CI, `update-container.sh` changes,
`README.x86_64.md`, containerization version pins.
