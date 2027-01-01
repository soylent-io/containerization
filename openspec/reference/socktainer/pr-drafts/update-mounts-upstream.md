Stacked on `up-memory-update` (`container update --memory`) and the PRs below it; only the last commit is new.

Changing a container's mounts means deleting it and losing its root filesystem. `container update` now does it in place for a stopped container:

- `--volume`, `--mount` and `--tmpfs` add mounts. Each replaces the mounts at the same destination.
- `--mount-rm <destination>` removes one.
- `ContainerClient.updateMounts(id:add:remove:)` is the API.

The container keeps its ID and root filesystem. A container that starts in a running VM (`--network container:<id>`) can't get volume mounts, since Virtualization can't add a disk there. A failed update deletes the anonymous volumes it created.

## Testing

- Unit tests pass (1,215), built against the soylent-io fork's Containerization, which has the changes this stack needs.
- The CLI integration tests (`TestCLIUpdateMounts`) compile but weren't run on this branch. On an Intel Mac, on the fork's `socktainer` branch, which has the original of this change, the CLI integration suite passes. Not run on Apple silicon.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
