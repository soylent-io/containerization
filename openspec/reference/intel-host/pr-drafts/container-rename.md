Add `container rename <container> <new-name>` for stopped containers.

The bundle moves to `containers/<new-name>`, and the id and bundle paths stored in its config, runtime config, `kernel.json` and `rootfs.json` are rewritten. A default hostname, and the aliases below it, follow the new name; the new hostname is checked against the other containers. `config.json` is written last, so a rename cut off by a crash is finished when the API server starts.

Errors: `.invalidState` unless the container is stopped, `.exists` if the name or hostname is taken, `.notFound` for an unknown container. Machine and cluster containers can't be renamed.

Renaming a running container needs an internal id separate from the name (bundle path, launchd label, hostname); not in this PR. The motivation is `docker rename` in a Docker API server built on `container`.

## Testing

- New unit tests (hostname and alias rules, bundle relocation, service rename and its errors, recovery at start); the unit tests pass. Builds with `-warnings-as-errors`.
- New CLI integration test `TestCLIRename`; it and the full suite pass on the soylent-io fork's `intel-host` branch, which has the same change (423 tests in 59 suites, on an Intel Mac).

🤖 Generated with [Claude Code](https://claude.com/claude-code)
