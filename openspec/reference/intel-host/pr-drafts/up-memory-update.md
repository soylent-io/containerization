Adds `container update --memory <size> <ids>`, which changes a running container's memory limit, up to the memory it was started with. The change lasts until the container stops.

Stacked on #TODO-network-container (the runtime helper runs the container in a `LinuxPod`) and needs apple/containerization#1000 (memory balloon) and apple/containerization#TODO-memory-limit (`LinuxPod.setContainerMemoryLimit`). Review only the last commit.

- The runtime helper sets the container cgroup's `memory.max` and lowers the VM's balloon target to the limit plus the guest overhead. When lowering, it sets the limit before inflating the balloon; when raising, it deflates first. A container that joined another's VM (`--network container:`) gets only the cgroup limit.
- If the second step fails, the first is undone. Lowering the limit below the container's usage may OOM-kill its processes.
- `ContainerClient.setMemory(id:bytes:)`, an API server route and a runtime route carry it. The API server refuses limits under the minimum, containers that aren't running, and containers whose VM other containers share (`--network container:`); the runtime refuses limits above the started size.
- `docs/command-reference.md` documents `container update`.
- Integration test `TestCLIUpdateCommand.testUpdateMemory`: 1G → 256M (checks `memory.max` and that the guest's free memory drops) → 1G; 2G and a stopped container are refused.

The balloon takes the memory from the guest, but whether macOS frees it depends on Virtualization.framework: on an Intel Mac (macOS 26.7.3) the VM's footprint doesn't drop (details in apple/containerization#1000). The cgroup limit applies either way.

## Testing

- Builds with `-warnings-as-errors` against Containerization with #1000 and the memory-limit change; unit tests pass; `swift format lint` passes.
- On an Intel Mac (macOS 26), on the soylent-io fork's `socktainer` branch, which has the same change: the CLI integration suite passes in full (420 tests), including `TestCLIUpdateCommand` and `TestCLINetworkContainer`. Not run on Apple silicon.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
