Needs a containerization release with `Timeout.abandon` (apple/containerization#TODO-stats-timeout); raise `scVersion` to it here.

`container system start` waits forever if the API server never replies, whatever `--timeout` says. `XPCClient.send` races the reply against the timeout in a task group, but the group then waits for the reply task too, which doesn't react to cancellation.

`system start` now gives up at the timeout and says so: "no response from apiserver within 10.0 seconds", with a pointer to `container system logs`.

Other callers of `XPCClient.send` with a response timeout have the same problem; this changes only `system start`.

## Testing

- Builds against containerization with `Timeout.abandon`; the unit tests pass.
- On an Intel Mac (macOS 26), on the soylent-io fork's `socktainer` branch, which has the same change: with a hung `InternetSharing`, `system start --timeout 60` fails after 60 s instead of hanging. Not run on Apple silicon.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
