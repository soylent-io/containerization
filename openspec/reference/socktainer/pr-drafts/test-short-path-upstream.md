Unix socket paths are limited to 103 bytes. With the default app root `<checkout>/.test-data`, the cluster networking tests fail in a deep checkout, such as a worktree, because `cluster-hoststore.sock` can't be created.

`with-container-services.sh` now reaches a too long app root through a link in `/tmp`, and removes the link afterwards.

## Testing

- The cluster tests pass on an Intel Mac in a checkout where they failed before.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
