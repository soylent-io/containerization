`LinuxContainer` has `copyIn`/`copyOut` and `pause`/`resume`; `LinuxPod` didn't. This adds them, so a runtime can use a pod for what it does with a single container.

- `copyIn(_:…)`/`copyOut(_:…)` take a container ID. The code moves out of `LinuxContainer` into `GuestCopy`, which both use.
- `pause()`/`resume()` pause and resume the pod's VM, so all its containers. A paused pod refuses new guest operations; `stop()` resumes it first.

Known issue: pod `copyIn`/`copyOut` don't hold the pod lock (like `filesystemOperation`), so a copy can race `stopContainer` unmounting that container's rootfs. The copy fails or the unmount reports busy; other containers aren't affected. Holding the pod lock would block every pod operation for the whole copy.

## Testing

- `make containerization` and `make swift-fmt-check` pass.
- New integration test `pod copy and pause` (also checks that a copy into a paused pod fails). It and the container copy tests pass on an Intel Mac (macOS 26), on the soylent-io fork's `intel-host` branch, which has the same change.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
