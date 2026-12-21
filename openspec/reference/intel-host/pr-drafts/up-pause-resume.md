Adds `container pause` and `container unpause`. This depends on apple/containerization#1051 (`LinuxContainer.pause()`/`resume()`) and needs a Containerization release that contains it, so it stays a draft until then.

- `RuntimeStatus.paused`, and `RuntimeStatus.isActive` for "running or paused". `ls`, `kill --all`, `delete --all`, the `system stop` wait, `builder status -q` and `system status` treat a paused container as active.
- Runtime helper: `pause`/`resume` routes, a `.paused` state, and `state()` reports a paused container with its networks, like a running one.
  - Stop resumes first, so the workload still gets its stop signal.
  - Kill resumes first, after checking the target process, so it can deliver the signal.
  - Exec, stats and copy still need a running container.
- API server, `ContainerClient` and the CLI expose pause and unpause. Starting a paused container fails with "unpause it instead". A paused builder is resumed only when it is reused; two builds reusing it at once are fine.
- If pause or unpause fails part-way, the API server takes the runtime's actual state, and succeeds if the runtime is already where it was asked to go. After a kill (which resumes the VM), it reads the state back too, even when the signal failed.
- `pause`/`unpause` ignore repeated IDs.

The first user is [socktainer](https://github.com/socktainer/socktainer), a Docker API server on top of container, for `docker pause`/`unpause`.

## Testing

- With a local edit to apple/containerization#1051: `make container`, `make swift-fmt-check` and the unit tests pass.
- On an Intel Mac (macOS 26), the Containerization integration tests from #1051 pass: exec, statistics, init output, `wait` and the guest clock after resume, and stop while paused.
- The container CLI integration suite passes in full (420 tests, including the pause tests) on the soylent-io fork's `intel-host` branch, which has the same change.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
