Adds `container run --network container:<id>`, as `docker run --network container:<id>`: the new container runs in the VM of a running container and shares its network, hostname and hosts file.

This needs, in apple/containerization, `VZVirtioFSHotplug` (#TODO), `LinuxPod` copy and pause (#TODO), and container pause (#1051); and it is stacked on the container pause PR (#TODO).

- The runtime helper runs its container in a `LinuxPod` instead of a `LinuxContainer`. Nothing else changes for it; pause and resume act on the VM, as before.
- For a container created with `--network container:<id>`, the API server doesn't start a helper. Its runtime calls go to the target's helper, over a new `createGuestEndpoint` route, which adds it to its pod.
- The hostname and hosts file are set on the pod, and joined containers inherit them. A joined container keeps its own DNS domain and search domains and falls back to the pod's nameservers.
- Rules:
  - The target must be running, use the same runtime, and not itself be joined to another container. It is checked again when the joined container starts.
  - The new container can't have other networks, network options, published ports or published sockets, and can't be paused on its own. It may run natively in a pod that uses Rosetta, not the other way round.
  - The target can't be deleted while containers are joined to it, can't be paused while any of them runs, and stopping it stops them.
  - A target created with `--rm` is kept while containers are joined to it and removed with the last one.

The first user is [socktainer](https://github.com/socktainer/socktainer), a Docker API server on top of container, for `docker run --network container:<id>` and compose `network_mode: service:<name>`.

## Testing

- With local edits to the apple/containerization PRs above: `make container`, `make swift-fmt-check` and the unit tests pass.
- New integration tests `TestCLINetworkContainer`: the joined container sees the target's listening socket and address, pause and delete are refused, and stopping the target stops it; published ports and a stopped target are refused. They pass on an Intel Mac (macOS 26), on the soylent-io fork's `socktainer` branch, which has the same change, and so does the rest of the CLI integration suite (420 tests).

Known limits: a stopped joined container can't be started again while its target runs (`LinuxPod` keeps stopped containers), and stopping the target kills joined containers without their own stop signal.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
