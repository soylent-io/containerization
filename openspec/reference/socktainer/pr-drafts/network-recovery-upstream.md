Stacked on #2642 (requested addresses); only the last commit is new.

When macOS's `InternetSharing` crashes, launchd starts it again, but it doesn't know the vmnet networks from before. New containers then have no network until `container system stop` and `start`. A network's helper can't create another network either: its process has lost vmnet's connection for good.

The API server now remembers which `InternetSharing` process has each network. If it's another one when a container joins a network or a network is created, it starts the helpers of the lost networks again, with the same subnets.

- Addresses of containers that still run stay reserved. Those containers have no network until they are restarted.
- If a network can't be started again, the container's start fails with an error that says so, and the next one tries again.
- An address stays reserved until its container starts again or the network's helper is restarted, also if the container is deleted.
- If the API server and `InternetSharing` both crash, the API server doesn't notice the lost networks when it starts.

## Testing

- Unit tests pass (1,220).
- On an Intel Mac (macOS 26), on the soylent-io fork's `socktainer` branch: with an earlier version of this change, networks came back after a real `InternetSharing` crash. The version there now was tested with a simulated restart. This branch itself wasn't run with a VM.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
