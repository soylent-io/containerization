Adds `LinuxPod.setContainerMemoryLimit(_:bytes:)`, which writes a started container's cgroup `memory.max`, so a pod container's memory limit can be changed while it runs (e.g. for `container update --memory`).

With the memory balloon from #1000, a caller can lower the limit and then shrink the VM, so the container is limited before the guest loses the memory.

- The write happens under the pod's state lock, so it is ordered with stopping or removing the container.
- Lowering the limit below the container's usage makes the kernel reclaim memory and may OOM-kill its processes; the kernel rounds the value down to a page multiple. Other cgroup memory settings stay.
- The cgroup path comes from a new `cgroupsPath(_:podID:)` helper, which the default runtime spec now uses too.
- Integration test `pod container memory limit`: starts a container with 768 MiB, sets 256 MiB, and reads `memory.max` from inside it.

## Testing

- Builds with `-warnings-as-errors`; the unit tests and `swift format lint` pass.
- `pod container memory limit` passes on an Intel Mac (macOS 26) on the soylent-io fork's `intel-host` branch, which has the same change. `main` doesn't run the integration suite on Intel yet (#1042); not run on Apple silicon.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
