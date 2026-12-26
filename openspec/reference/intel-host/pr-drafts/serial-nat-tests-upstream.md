macOS's `InternetSharing` can crash when a VM with a plain `NATInterface` stops while another starts. Every VM then loses its network, and unrelated integration tests fail.

The three integration tests that use a plain `NATInterface` now run one at a time. Other tests still run next to them.

## Testing

- The integration suite passed with this change on the soylent-io fork's `socktainer` branch, on an Intel Mac (macOS 26): 229 passed, 3 skipped. It wasn't run on this branch.
- Unit tests: 971 of 972 pass. `poolStaysResponsiveWithManyWaiters` fails on this Mac; it is a timing test that this change doesn't touch.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
