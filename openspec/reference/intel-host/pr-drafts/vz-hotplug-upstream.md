`LinuxPod` can add containers and volumes to a running VM only with a VMM that supports hotplug. This adds `VZVirtioFSHotplug`, a VZ instance extension that does it through the virtiofs device.

Virtualization can't attach a disk to a running VM, but its virtiofs device accepts a new share at any time:

- A disk image (a container rootfs or a block volume) is shared through a directory holding a hard link to it, and loop-mounted in the guest. Guest mounts gain a `loop` option.
- A directory is shared as is.
- Existing directory objects are kept when the share set changes, so files the guest has open stay usable. The share set is swapped only when it changes, and restored if a release fails.
- A directory mounted read-only by every container that uses it is shared read-only. Widening a share that is in use from read-only to read-write is refused: replacing its directory object would give EIO on files open through it. (The Cloud Hypervisor hotplug allows this.)
- Image links are removed when a container is released, and all of them when the VM stops. A symlinked image path is resolved first.

Stopping a hotplugged container that never started now unmounts its rootfs before releasing it. The pod hotplug integration tests also run on macOS.

Add it with `config.extensions.append(VZVirtioFSHotplug())` in the `LinuxPod` configuration.

The first user is apple/container: `container run --network container:<id>` runs a container in the VM of another one (PR follows).

## Testing

- `make containerization`, `make swift-fmt-check` and the unit tests pass.
- The pod hotplug integration tests pass on an Intel Mac (macOS 26), on the soylent-io fork's `socktainer` branch, which has the same change; the whole containerization integration suite passes there. Not run on Apple silicon.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
