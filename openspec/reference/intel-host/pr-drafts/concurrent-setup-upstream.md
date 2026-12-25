Stacked on `pod-container-restart` and `pod-failure-hardening`; only the last commit is new.

`LinuxPod.create()` sets up the guest one RPC at a time, though most steps don't depend on each other. This runs them concurrently, over the one agent connection:

- The standard setup and the pause container; the virtiofs shares and volumes; the interfaces; each container's rootfs and name resolution; the pod's DNS. `standardSetup()` runs its own steps concurrently too.
- Unix socket relays still start afterwards, on their own, because `vminitd` clears its umask while it binds a socket.
- A failed step doesn't cancel the others, so nothing is still changing the guest when the error is handled.
- `create()` and `addContainer()` leave their agent connection open for the next `startContainer()`, which used to dial another one.

## Testing

- Unit tests pass, except `poolStaysResponsiveWithManyWaiters`, a timing test this doesn't touch (a separate PR loosens it). New ones cover the order of the steps, failures, and the reused connection.
- The guest builds. The integration suite passes on an Intel Mac (macOS 26) on the soylent-io fork's `socktainer` branch, which has the same change; it wasn't run on this branch. Not run on Apple silicon.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
