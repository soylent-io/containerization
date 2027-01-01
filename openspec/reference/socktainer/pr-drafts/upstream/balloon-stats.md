Stacked on #1000 (memory balloon) and its test fix JaewonHur/containerization#1; review only the last two commits.

Adds a `memoryBalloon` statistics category, so a host can see what the balloon does and how much more it can take:

- `targetBytes`: what the host asked the balloon to take.
- `sizeBytes`: what the guest's balloon holds, from `/proc/vmstat` (`nr_balloon_pages`, else `balloon_inflate - balloon_deflate`).
- `memAvailableBytes`, `memTotalBytes`: from the guest's `/proc/meminfo`.

The category is `nil` without a balloon, and the guest's values are `nil` with an older `vminitd`. `container`'s `--memory-reclaim` uses it to size the balloon of an idle container.

## Testing

- Unit tests pass; new ones cover parsing and combining host and guest values. The balloon integration test now also checks the reported size and target.
- The same change runs on an Intel Mac (macOS 26) on the soylent-io fork's `socktainer` branch. This branch hasn't been run with a VM, and nothing was run on Apple silicon.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
