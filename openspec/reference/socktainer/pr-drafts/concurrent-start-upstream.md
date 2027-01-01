Stacked on `late-exits-upstream`: review that one first.

`ContainersService` holds one lock while a VM boots, a process starts or a runtime helper is torn down, so `container run`, `exec`, `stop` and `delete` of unrelated containers run one at a time. This locks per container instead:

- An operation holds its container's lock while the VM boots or is torn down. Requests for the same container are granted in order.
- The global lock stays for what must be consistent across containers: the IDs, hostnames, networks and volumes they hold. It isn't held while waiting for a runtime helper anymore. `create` still runs one at a time.
- A container being deleted is still listed, as stopped, and keeps its ID, hostnames, networks and volumes until its VM and bundle are gone. Creates, network and volume deletes, and a stop or delete of the same container wait for that, as before.
- `delete` without `--force` checks the state again once it has the lock, so one that waited for a start doesn't delete the running container.
- `launchctl` calls for runtime helpers run off the threads that run tasks, since several can now wait for it at the same time.

`RuntimeHelpers` is how the service starts, reaches and stops the helpers, so that the tests can replace them with a fake runtime.

## Testing

- New unit tests with the fake runtime cover overlapping starts, stops, exits and deletes, failed starts, and creates and volume deletes during a teardown. All unit tests pass.
- The new CLI integration test, `testParallelRun`, compiles but wasn't run on this branch, and neither was the rest of the CLI integration suite. Both pass on an Intel Mac on the soylent-io fork's `socktainer` branch, where the same locking also covers containers that share a VM. Not run on Apple silicon.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
