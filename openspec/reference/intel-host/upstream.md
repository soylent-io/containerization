# Upstream status

Fork changes on `intel-host` and where each stands upstream. Checked 2026-12-21.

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
| `LinuxPod` copyIn, copyOut, pause and resume | bfa1d65 | queued: [`pod-parity-upstream`](pr-drafts/pod-parity-upstream.md) |
| Wait up to 60 s for the guest agent | 4e24475 | queued: [`agent-wait-deadline`](pr-drafts/agent-wait-deadline.md) |
| VZ memory balloon | `memory-balloon` | [#1000](https://github.com/apple/containerization/pull/1000) open (not ours); test follow-up [JaewonHur/containerization#1](https://github.com/JaewonHur/containerization/pull/1) |
| `LinuxPod.setContainerMemoryLimit` | 4ae0303 | queued: [`balloon-memory-limit`](pr-drafts/balloon-memory-limit.md) (independent of #1000) |
| `LinuxPod.removeContainer`: re-add a stopped container's ID | 5e7b496 | queued: [`pod-container-restart`](pr-drafts/pod-container-restart.md) |
| Safe-to-retry container stop and delete in the guest | 5e7b496 | queued: [`pod-failure-hardening`](pr-drafts/pod-failure-hardening.md), stacked on `pod-container-restart` |
| Looser `waitAsync` pool-responsiveness bound (test flake) | 8519a90 | queued: [`wait-async-test-flake`](pr-drafts/wait-async-test-flake.md) |
| Kernel 6.18.67 build | — | [#1046](https://github.com/apple/containerization/pull/1046) closed |

Fork only: Intel CI and its fixes, `README.x86_64.md`, `openspec/`.

## container (apple/container)

| Change | Fork commit | Upstream |
|---|---|---|
| Host platform instead of arm64 | b384b458 | [#2631](https://github.com/apple/container/pull/2631) open |
| Cluster nodes request Rosetta only on arm64 hosts | 686813a7 | [#2631](https://github.com/apple/container/pull/2631) (added) |
| vmnet bridge anchor and its fixes | 0b0841d8, a3a90f1f, e3810141, 07319bd9 | [#2633](https://github.com/apple/container/pull/2633) open, stacked on [#2357](https://github.com/apple/container/pull/2357) (not ours) |
| Requested addresses for network attachments (`--ip`) | cd2d49f3 | [#2642](https://github.com/apple/container/pull/2642) open |
| `container rename` for stopped containers | cf566ccb | queued: [`container-rename`](pr-drafts/container-rename.md) |
| Keep the cause's error code when wrapping bootstrap and start errors | 9d4efc2a | queued: [`bootstrap-error-codes`](pr-drafts/bootstrap-error-codes.md) |
| Keep caller-owned fds open when an XPC request fails | d6747732 | queued: [`xpc-fd-ownership`](pr-drafts/xpc-fd-ownership.md) |
| Wait for launchd to remove a job after bootout | b16528cd | queued: [`bootout-wait`](pr-drafts/bootout-wait.md) |
| `container pause` and `unpause` | fa276466 | queued: [`up-pause-resume`](pr-drafts/up-pause-resume.md) (needs #1051) |
| Runtime helper runs the container in a `LinuxPod`; `--network container:<id>` | 3088f967 | queued: [`up-network-container`](pr-drafts/up-network-container.md), stacked on `up-pause-resume` (needs VZ hotplug and the pod changes) |
| `container update --memory` | 3a7c8fb3 | queued: [`up-memory-update`](pr-drafts/up-memory-update.md), stacked on `up-network-container` (needs #1000 and `balloon-memory-limit`) |
| Default to Containerization's kernel | — | [#2632](https://github.com/apple/container/pull/2632) closed |

Fork only: x86_64 release packages and Intel CI, `update-container.sh` changes,
`README.x86_64.md`, containerization version pins.
