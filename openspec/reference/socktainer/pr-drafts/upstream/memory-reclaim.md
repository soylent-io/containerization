Stacked on #TODO-memory-update (`container update --memory`); review only the last two commits. Needs a containerization release with apple/containerization#1000 (memory balloon), #TODO-balloon-stats and #TODO-stats-timeout.

Adds `--memory-reclaim balloon` to `container run` and `create`: an idle container gives the memory it doesn't use back through the VM's balloon. Off by default; `container.memoryReclaim` in `config.toml` changes the default.

- The runtime helper samples the VM every 10 s. After 5 minutes under 2% of a core, with no exec sessions, it lowers the balloon target in steps of at most a quarter of the memory, down to what the guest can't give up plus a reserve (1/16 of the memory, at least 64 MiB).
- CPU use, an exec session, low `MemAvailable`, refaults or a failed sample give everything back at once. So do stopping the container and another container joining its VM (`--network container:`).
- The decisions are in `MemoryReclaimPolicy`, which does no I/O.
- The first commit adds the balloon's size and target to `container stats`.

Limits:

- The balloon takes the memory from the guest, but whether macOS frees it depends on Virtualization.framework: see the discussion in apple/containerization#1000.
- A container that is idle by these rules but reads the same cached files now and then loses that cache and gets its memory back each time.

## Testing

- Builds with `-warnings-as-errors` against containerization with the changes above; the unit tests pass.
- Integration test `TestCLIMemoryReclaim`: an idle container's balloon inflates, and an exec session deflates it. It passes on an Intel Mac (macOS 26) on the soylent-io fork's `socktainer` branch, which has an earlier version of this change. This branch hasn't been run with a VM, and nothing was run on Apple silicon.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
