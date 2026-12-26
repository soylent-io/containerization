Stacked on #2633 (vmnet anchor); only the last commit is new.

When macOS's `InternetSharing` hangs, `vmnet_network_create` never returns. The network helper and the API server then wait forever, without an error.

The helper now gives up after 15 s. It answers the API server with an error that says `InternetSharing` doesn't respond and how to restart it, and exits. If a network didn't start with the API server, `container network create` now includes the reason in its "it is not running" error.

- Stored networks are started one after another, so with a hung `InternetSharing` the API server needs up to 15 s for each.
- If the default network can't be created, the API server still exits, as it does for other errors. The reason is in `container system logs`.
- A network that takes longer than 15 s when the API server starts stays down until `container system stop` and `start`. Before, it came up late.

## Testing

- Unit tests pass (1,178), with new ones for a create that blocks and one that fails.
- Not tested with a real `InternetSharing` hang, and this branch wasn't run with a VM.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
