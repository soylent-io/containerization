`launchctl bootout` can return while the job's process is still exiting. Until launchd removes the job, a `bootstrap` of a job with the same label fails (`5: Input/output error`; `ServiceManager.register` ignores the status), and its mach services still resolve to the exiting process.

So `container network create X` right after `container network delete X` fails with "the helper for network X exited before it was ready": the API server talks to the old helper, which then exits. Logs: the old job is removed (`removing service: …container-network-vmnet.X`) after the new create started, and the lookup then fails with `No such process`.

`ServiceManager.deregister` now waits, up to 10 s, until `launchctl print` no longer finds the label. This covers network and runtime helpers.

## Testing

- Reproduced with a plain launchd job whose SIGTERM handler sleeps 2 s: `bootout` returned after 0.04 s, `print` still found the job, and an immediate `bootstrap` failed with status 5.
- New unit test for the wait; the unit tests pass. Builds with `-warnings-as-errors`.
- The container CLI integration suite passes in full (420 tests) on the soylent-io fork's `intel-host` branch, which has the same change.
- Found while testing on an Intel Mac (soylent-io/container fork, `intel-host` branch).

🤖 Generated with [Claude Code](https://claude.com/claude-code)
