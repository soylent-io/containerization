`container run` and `create` list the networks to find the built-in one. That request gives up after 1 second, so on an overloaded Mac the command fails:

```
Error: XPC timeout for request to com.apple.container.apiserver/networkList
```

Wait up to 10 seconds, as for listing containers. `container network list`, `inspect`, `delete` and `prune` use the same request.

We saw it in two of 324 concurrent CLI integration tests on an 8-core Intel Mac with a load average above 100. Both passed when run again with a normal load.

## Testing

- The unit tests pass. There is no new test: the limit only matters under load.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
