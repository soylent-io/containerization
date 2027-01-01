Stacked on #2633 (vmnet anchor); only the last four commits are new.

When macOS's `InternetSharing` hangs, `vmnet_network_create` never returns. The network helper and the API server then wait forever, without an error. A container that starts on a network that already runs gets no error either: macOS starts the VM but never connects it.

- The helper gives up creating a network after 10 s. It answers the API server with an error that says `InternetSharing` doesn't respond and how to restart it, and exits. The API server waits until a helper that timed out is removed before it reports the error, so the helper can be registered again at once.
- Before a container attaches, the helper starts an interface on the network, as a VM does, and stops it again. If `InternetSharing` doesn't answer within 10 s, the container's start fails with the same error. Containers that attach at the same time share one check. It takes about 0.15 s. We found no cheaper call that notices the hang: the port forwarding calls and `vmnet_copy_shared_interface_list` return while `InternetSharing` is paused.
- When the API server starts, it waits for a hang once. Other vmnet networks are skipped, unless their helper still runs from before.
- If a network didn't start with the API server, starting a container on it and `container network create` now give the reason.

Notes:

- If the default network can't be created, the API server still exits, as it does for other errors. The reason is in `container system logs`.
- A network that fails when the API server starts stays down until `container system stop` and `start`. The follow-up PR (failed networks) changes that.
- The API server holds its container lock during the check, so other container operations can wait up to 10 s during a hang.

## Testing

- Unit tests pass, with new ones that replace vmnet, launchd and the helpers with stubs.
- A version of this change for our fork was tested on Intel with `InternetSharing` paused (SIGSTOP): new containers failed with the error after 11 s, a running one kept working, and networking came back after the pause.
- This branch itself wasn't run with a VM or a hang yet.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01BrQQ64vb2oGDEvGKqM4Pyw
