Follow-up to #<pod-container-restart>, stacked on it: make a container's stop and delete in the guest safe to retry.

- vminitd's `umount` fails for a path still busy once its EBUSY retries run out, instead of answering success with the path still mounted, and answers `notFound` for a path that isn't mounted (EINVAL, ENOENT) instead of `invalidArgument`. `LinuxPod` counts a `notFound` rootfs umount as unmounted, so a stop retried after a lost reply goes through; with older vminitd it stays a failure. `LinuxContainer.stop()` logs a failed umount and still unmounts the rest and syncs, as it did when a busy umount answered success.
- `Bundle.delete` succeeds for a bundle already removed, so a container delete retried after a partial one removes the cgroup and frees the ID instead of failing on ENOENT.
- `deleteProcess` answers `notFound` only for an unknown container; a `notFound` from inside the delete maps to `internalError`, so the host can read `notFound` as deleted.
- SIGKILL to a container's init also kills its cgroup (`cgroup.kill`): in a shared PID namespace its execs and their children otherwise outlive it and keep its rootfs busy.

## Testing

- `make containerization` with `-warnings-as-errors` and `make swift-fmt-check` pass; unit tests pass, including the new `BundleTests.deleteIsIdempotent`.
- New integration test `pod stop container kills its execs` (shared PID namespace, an exec with a background child) passes on an Intel Mac (macOS 26), with the pod integration tests, on the soylent-io fork's `intel-host` branch.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
