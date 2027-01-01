Three small fixes in `vminitd`:

- `VsockProxy` clears the umask while it binds a socket. The umask is process-wide, so files created by other threads meanwhile are writable by everyone, and two proxies starting at once can leave it cleared. Set the socket's mode after binding it instead, as on macOS.
- The memory threshold warning is logged on every `memory.high` event, many times a second while `vminitd` is being reclaimed. Log it at most once a minute; the event total in it covers the ones in between.
- "OOM events detected" is logged again on each later memory event. Log it when a counter grows.

## Testing

- The integration suite passes on an Intel Mac (macOS 26), together with #1042 and four other branches: 219 of 219 tests. So do the unit tests, except `poolStaysResponsiveWithManyWaiters`, whose time limit is too tight for that machine. Not run on Apple silicon.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
