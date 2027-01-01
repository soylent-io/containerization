Stacked on `upstream/apiserver-reconnect` (which includes `concurrent-start-upstream` and `late-exits-upstream`): review those first; only the last two commits are new. They use its per-container locks, and a restarted API server has to find renamed containers again.

Add `container rename <container> <new-name>`, for stopped and running containers.

**Stopped containers** (first commit; the same feature as the separate `container-rename` branch, adapted to this stack). The bundle moves to `containers/<new-name>`, and the id and bundle paths stored in its files are rewritten. A default hostname follows the new name, and so do the aliases below it if it has a domain; the new hostname is checked against the other containers. The id is written last, so a rename cut off by a crash is finished when the API server starts.

**Running containers** (second commit). The container isn't interrupted: it keeps its VM, processes, address and published ports.

- The runtime helper, its launchd job and the VM keep the name they started with, the runtime ID. The bundle records it until the VM stops, so that a restarted API server finds the helper.
- The old name is free at once, also to run another container. If that one starts while the old name is still in use as a runtime ID, it gets a UUID as its own.
- The network helper has a new route that gives an attachment another hostname and aliases. DNS answers for the new name and no longer for the old one. If a network refuses, the rename is undone. The attachment is found by its IPv4 and MAC address.
- Attached `container run`, `start` and `exec` follow the container: the API server returns an opaque instance ID with a process handle, and the client sends it back. It also survives a crash of the API server.
- A runtime helper that launchd fails to remove keeps its container's runtime ID. The container stays listed, also with `--rm`, and starts again only once that helper is gone, so that no second VM uses its disk.
- If the API server crashes during a rename, the next one undoes or finishes it, also on the networks.

Errors: `.exists` if the name or hostname is taken, `.notFound` for an unknown container, `.invalidState` while the container is starting. Machine and cluster containers can't be renamed.

The motivation is `docker rename` in a Docker API server built on `container`.

## Limits

- Inside a running container, the hostname and `/etc/hosts` keep the old name until its next start.
- `launchctl list` and the logs of the runtime helper show the runtime ID until then.
- If an attached `container run` or `start` fails after its container was renamed, it leaves the container alone instead of deleting or stopping it.
- A network plugin that doesn't implement the new route refuses the rename of a running container attached to it.
- If the network's helper was started again since the container started, it doesn't know the container's address. The rename succeeds, but DNS answers for the new name only after the container's next start.
- A network helper that hangs fails the rename after 10 seconds. Until the rename is undone, which may take as long again, containers can't be created.

`container export` of a running container now puts its temporary disk snapshot in `containers/.export` instead of the bundle, which a rename moves. Leftovers are deleted when the API server starts.

## Testing

- All 1270 unit tests pass; builds with `-warnings-as-errors`. New ones cover hostname and alias rules, bundle relocation, errors, reuse of the old name, process handles, exits and stops during a rename, failures on the network, and recovery from a crash at each step. They use a fake runtime and network, without launchd or VMs.
- Not tested yet on this branch: a rename with a real VM. The CLI integration tests (`TestCLIRename`) compile but haven't been run. Nothing was run on Apple silicon.
- A version of this change for our fork, which differs in places, passed its unit tests, the CLI integration suite with `TestCLIRename`, and live checks, on an Intel Mac.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
