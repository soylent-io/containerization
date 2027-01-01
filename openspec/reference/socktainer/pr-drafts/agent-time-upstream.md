The guest starts from its RTC, which only has whole seconds, so its clock is up to a second off until `TimeSyncer`'s first tick, 30 s after boot.

Set the time as soon as the agent connects. The code that sets it moves to `sync(_:)`, which #1051 also adds.

## Testing

- The integration suite passes on an Intel Mac (macOS 26), together with #1042 and four other branches: 219 of 219 tests. So do the unit tests, except `poolStaysResponsiveWithManyWaiters`, whose time limit is too tight for that machine. Not run on Apple silicon.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
