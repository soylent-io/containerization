`XPCMessage.set(key:value: FileHandle)` calls `xpc_fd_create`, which duplicates the fd, and then closes the caller's fd while the request is still being built. If the send then fails, the caller's fds are already closed: its own cleanup, or the `FileHandle`'s close or dealloc, closes whatever fd has reused that number, and a retry sends closed fds. The CLI double-closes too: `ProcessIO.closeAfterStart()` closes handles that `set` already closed.

- `XPCMessage.set` (`FileHandle` and `[FileHandle]`) only stores a duplicate; the caller keeps ownership.
- New `XPCClient.send(_:handingOff:)` closes the handed-off handles with `FileHandle.close()`, only after a successful send, so a second close is a no-op.
- `ContainerClient` and `RuntimeClient` `bootstrap`/`createProcess` use it. On success the caller's fds are closed as before; if the call throws, they stay open and owned by the caller.
- The API server harnesses close the stdio duplicates they receive (they leaked when a call failed) and the handles they reply with (dial, logs; the logs handles were closed twice).

Behaviour change: `ClusterHelper.execCapture` and `runProbe` pass one handle as stdout and stderr. Stderr used to be dropped, or wired to whatever fd had reused the number; now it is forwarded, so `execCapture` output includes stderr.

## Testing

- `ContainerXPCTests`: `set` leaves a `FileHandle` open; `send(_:handingOff:)` leaves handles open on a connection failure and on an error reply, and closes them on success.
- `StdioHandOffTests`: a failed `bootstrap` or `createProcess` leaves the caller's stdio open.
- The unit tests pass; builds with `-warnings-as-errors`. With the old `XPCMessage.swift`, 4 of the 5 failure-path tests fail.
- The container CLI integration suite passes on the soylent-io fork's `socktainer` branch, which has the same change (423 tests in 59 suites, on an Intel Mac).
- Found by a Docker API server built on `container`, which retries failed calls with the same stdio.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
