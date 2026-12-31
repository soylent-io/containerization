Stacked on #2633 (vmnet anchor); only the last two commits are new.

When macOS's `InternetSharing` hangs, `vmnet_network_create` never returns. The network helper and the API server then wait forever, without an error. A container that starts on a network that already runs gets no error either: macOS starts the VM but never connects it.

- The helper gives up creating a network after 10 s. It answers the API server with an error that says `InternetSharing` doesn't respond and how to restart it, and exits.
- Before a container attaches, the helper asks `InternetSharing` for a reply. If none comes within 10 s, the container's start fails with the same error.
- When the API server starts, it waits for a hang once. Other vmnet networks are skipped, unless their helper still runs from before.
- If a network didn't start with the API server, starting a container on it and `container network create` now give the reason.

Notes:

- If the default network can't be created, the API server still exits, as it does for other errors. The reason is in `container system logs`.
- A network that fails when the API server starts stays down until `container system stop` and `start`. The follow-up PR (failed networks) changes that.
- The API server holds its container lock during the check, so other container operations can wait up to 10 s during a hang.

## Testing

- Unit tests pass (1,186), with new ones that replace vmnet, launchd and the helpers with stubs.
- Not tried with a real `InternetSharing` hang yet, and this branch wasn't run with a VM.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01BrQQ64vb2oGDEvGKqM4Pyw
