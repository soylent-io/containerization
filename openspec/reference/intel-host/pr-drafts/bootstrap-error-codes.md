`ContainerClient.bootstrap` and `RuntimeClient.bootstrap`/`startProcess` wrap every error as `.internalError` ("failed to bootstrap container"). XPC sends only the outer code and flattens the cause into the message, so a client sees `.internalError` for a start that failed with `.exists`, `.invalidArgument` or `.unsupported`, and has to parse the message to tell them apart.

The wrappers now keep the cause's code when the cause is a `ContainerizationError`; other errors stay `.internalError`. The message is unchanged.

## Testing

- New unit tests for the wrapper; the unit tests pass. Builds with `-warnings-as-errors`.
- The container CLI integration suite passes on the soylent-io fork's `intel-host` branch, which has the same change (423 tests in 59 suites, on an Intel Mac).
- Found by a Docker API server built on `container`, which maps error codes to HTTP status.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
