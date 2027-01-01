Fixes three problems with starting and stopping:

- An exit can be handled after the container was stopped and started again. It then marks the new run stopped and deregisters its runtime. `container machine` has the same problem. Identify each run, and ignore exits of earlier ones.
- A container whose init process fails to start (for example, a missing executable) stays bootstrapped: `stop` doesn't change that, because the container already counts as stopped, and a new start skips the bootstrap. Stop its runtime and clean up, as after an exit.
- An exit callback that fails is called a second time with exit code -1. Call it once.

An auto-remove container that fails to start is now removed by the API server.

## Testing

- The unit tests pass. A new one covers the exit callback; none covers the rest: the service has no fake runtime here. On the soylent-io fork's `socktainer` branch, which has the same fixes, unit tests with a fake runtime cover the container part, and the CLI integration suite passes on an Intel Mac.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
