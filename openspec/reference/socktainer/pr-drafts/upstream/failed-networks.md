Stacked on the `InternetSharing` hang PR (`network-hang-upstream`); only the last commit is new.

A network that fails to start with the API server disappears from `container network ls`. It can't be deleted or created again, and it stays down until the API server restarts. Another network can take its subnet meanwhile.

Now such a network:

- starts again when a container that needs it starts. Containers that start at the same time share one attempt. There is no retry in the background.
- is listed. `container network ls` shows `(not running)`, and `inspect` has the reason in a new `startError` key. `status` is still there, as existing clients require it, with the configured subnet or `0.0.0.0/32`.
- can be deleted.
- keeps its configured subnet: creating a network that overlaps it fails with an error that names it.

If vmnet picks that subnet for a new network without `--subnet`, the create fails too. Start or delete the failed network, or pass `--subnet`.

## Testing

- Unit tests pass (1,196), with new ones that replace launchd and the helpers with stubs.
- A version of this change for our fork was tested on Intel with `InternetSharing` paused (SIGSTOP) while the API server restarted: the failed network was listed as `(not running)`, could be deleted and kept its subnet. After the pause it still failed to start, and started once `InternetSharing` had been killed.
- This branch itself wasn't run with a VM or a hang yet.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01BrQQ64vb2oGDEvGKqM4Pyw
