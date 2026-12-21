`poolStaysResponsiveWithManyWaiters` checks that 20 sleeps of 25 ms finish within 10 s while `waitAsync` waits on many children. In a full `swift test` run other suites share the cooperative pool, and those sleeps took 27–32 s, so the test failed intermittently.

The bound is now 300 s. A blocking `waitAsync` would still fail it: the pool would stay starved until the children exit after 600 s.

## Testing

- Full unit suite twice with the change: passes.
