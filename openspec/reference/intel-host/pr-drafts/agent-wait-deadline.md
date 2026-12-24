`waitForAgent` retried 500 times with a 20 ms sleep, about 10 s in total. When many VMs boot at once (e.g. the container CLI integration tests on a loaded host), the guest agent can take longer, and bootstrap fails with "failed to get a connection to agent socket".

Wait up to a 60 s deadline instead of a fixed retry count. Once the VM has stopped or failed, stop retrying and fail with `.invalidState`, so a dead VM doesn't hold the caller for the whole minute.

## Testing

- `make containerization`, `make swift-fmt-check` and the unit tests pass.
- The containerization integration suite passes on an Intel Mac (macOS 26) on the soylent-io fork's `socktainer` branch, which has the same change; there the container CLI integration suite also passes in full (420 tests) with it. Not run on Apple silicon.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
