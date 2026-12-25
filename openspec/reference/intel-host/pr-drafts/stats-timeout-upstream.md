`LinuxContainer.statistics()` and `LinuxPod.statistics()` hang forever if the guest doesn't answer the RPC, which happens when it is out of memory. `LinuxContainer` also held its state lock meanwhile, so `stop()` hung too.

- Both take a `timeout` (default 5 s), and throw `.timeout` when it passes. It covers waiting for another operation on the container too, such as a long copy.
- `LinuxContainer` calls the guest without holding its state lock.
- New `Timeout.abandon(after:)`: unlike `Timeout.run`, it returns at the deadline even if the operation ignores cancellation. The operation is cancelled and left to finish on its own.

## Testing

Unit tests pass, except `poolStaysResponsiveWithManyWaiters`, a timing test this doesn't touch (a separate PR loosens it). New ones cover a guest that never answers and a container that is busy. Not run with a VM on this branch.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
