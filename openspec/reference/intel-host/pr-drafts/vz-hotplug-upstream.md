`LinuxPod` can add containers and volumes to a running VM only with a VMM that supports hotplug. This adds `VZVirtioFSHotplug`, a VZ instance extension that does it through the virtiofs device.

Virtualization can't attach a disk to a running VM, but its virtiofs device accepts a new share at any time:

- A disk image (a container rootfs or a block volume) is shared through a directory holding a hard link to it, and loop-mounted in the guest. Guest mounts gain a `loop` option.
- A directory is shared as is.
- Existing directory objects are kept when the share set changes, so files the guest has open stay usable. The share set is swapped only when it changes, and restored if a release fails.
- A directory mounted read-only by every container that uses it is shared read-only. Widening a share that is in use from read-only to read-write is refused: replacing its directory object would give EIO on files open through it. (The Cloud Hypervisor hotplug allows this.)
- Image links are removed when a container is released, and all of them when the VM stops. A symlinked image path is resolved first.

For a moment after the share set changed, opening a file in it can fail in the guest with `EACCES`: we saw up to 0.9 s on a busy Mac, also after it had worked once. So mounts from it are retried: for up to 10 s by `vminitd`, for images and rootfs directories, and up to 3 s by `vmexec`, for a container's bind mounts. Files read from the share later, as with a rootfs directory, can still hit it. A bind mount whose source can't be looked up now fails before a mount point is made, which could be of the wrong kind.

Stopping a hotplugged container that never started now unmounts its rootfs before releasing it. The pod hotplug integration tests also run on macOS.

Add it with `config.extensions.append(VZVirtioFSHotplug())` in the `LinuxPod` configuration.

The first user is apple/container: `container run --network container:<id>` runs a container in the VM of another one (PR follows).

## Testing

- It builds, the guest too. Unit tests pass, except `poolStaysResponsiveWithManyWaiters`, a timing test this doesn't touch (a separate PR loosens it).
- The pod hotplug integration tests pass on an Intel Mac (macOS 26), on the soylent-io fork's `socktainer` branch, which had the same change except for the mount retry; the whole containerization integration suite passed there. There, an earlier mount retry, for disk images only, had no failures in 200 starts under CPU load, against 3 in 60 without it. The retry of directories and files wasn't tested with a VM yet. Not run on Apple silicon.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
