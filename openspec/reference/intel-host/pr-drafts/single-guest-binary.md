`vminitd` and `vmexec` are two static binaries of about 86 MB (debug) that share most of their code. Link `vmexec` into `vminitd`, which runs it when invoked by that name, and make `/sbin/vmexec` a symlink.

The binary's pages are already cached when the first process starts. An idle VM took about 55 MB less on an Intel Mac, and the initfs is smaller.

## Testing

- The integration suite passes on an Intel Mac (macOS 26), together with #1042 and four other branches: 219 of 219 tests. So do the unit tests, except `poolStaysResponsiveWithManyWaiters`, whose time limit is too tight for that machine. Not run on Apple silicon.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
