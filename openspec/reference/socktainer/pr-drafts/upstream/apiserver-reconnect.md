Stacked on `concurrent-start-upstream` (which includes `late-exits-upstream`): review those first; only the last commit is new. It uses their `RuntimeHelpers` and run IDs, and its tests need their fake runtime.

When `container-apiserver` crashes, containers keep running, because each VM belongs to its own `container-runtime-linux` launchd job. But the next API server records them all as stopped: it can't stop, exec into or show them any more, while their VMs run on. `--rm` containers are killed and deleted. Attached `container run` and `exec` fail. launchd starts the API server again only when a client asks for it, and until then container DNS is down.

- At startup, the API server asks the runtime helpers that are still registered for their state, and takes over the containers that run. Helpers that run nothing, belong to no known container, or don't answer within 20 seconds are removed.
- `--rm` containers that still run are kept, and removed when they exit.
- `container run`, `exec` and `machine` wait for the process again if the connection breaks. They get its exit code, also if it ended while the API server was down.
- The runtime helper reports when its container started, and keeps writing the log if an attached client is gone.
- launchd starts the API server again after a crash (`KeepAlive` with `Crashed`).
- `container system stop` unloads the API server before it lists the other services, so that one starting after a crash can't register more.

## Limits

- launchd doesn't count SIGKILL as a crash. After it, the API server starts with the next request, as before. `SuccessfulExit` would cover it, but would also start a server that fails to start again and again.
- An API server that crashes while starting is started again every 10 seconds until `container system stop`.
- After an upgrade, `KeepAlive` applies once the services were stopped and started.
- A `container stop` that was running when the API server crashed kills the container without its grace period. A container that was bootstrapped but not started is stopped.
- A container that is being stopped is listed as running, without its addresses, until the stop ends.
- The API server answers no requests while it waits for a helper that hangs (up to 20 seconds). A `container system stop` in that time gives up on it after 5 seconds, as before, and ends containers without their stop signal.
- If a network's helper is gone too, the new one doesn't know the addresses of containers that still run.

## Testing

- All 1241 unit tests pass. New ones cover taking over running, stopping and `--rm` containers, helpers that hang or fail, exit codes, containers whose exit isn't reported, the launchd plist and the log writer. They use a fake runtime, without launchd or VMs.
- `KeepAlive` with `Crashed`, tried with a throwaway launchd job: started again after SIGTRAP, SIGSEGV and SIGABRT, not after SIGKILL, SIGTERM or a plain exit.
- Not tested yet on this branch: a real crash of the API server with running containers. The new integration tests (`TestCLIAPIServerCrashSerial`) compile but haven't been run.
- A version of this change for our fork, which differs in places, was tested with real crashes (debug build, Intel). After SIGTRAP the API server was back within 5 seconds, after SIGKILL with the next request. Running and `--rm` containers kept their state and addresses, a published port answered during the outage, and DNS worked. An attached `container run` survived a crash and returned exit code 7. After `container system stop` right after a crash, everything stayed stopped.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01BrQQ64vb2oGDEvGKqM4Pyw
