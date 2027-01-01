With `CONFIG_TRANSPARENT_HUGEPAGE_MADVISE`, a VM uses more memory than its workload needs, in two ways:

- `vminitd`'s allocator (mimalloc, in the static Linux SDK) takes a block of huge pages at start. `MIMALLOC_ARENA_EAGER_COMMIT=0` makes it take memory as needed. It's a kernel argument, which the kernel passes to init as an environment variable; containers don't see it.
- The kernel raises `vm.min_free_kbytes` to keep huge pages available: 44 MiB in a 1 GiB VM. `vminitd` lowers it to the kernel's default without huge pages, 4 MiB there.

Containers can still use huge pages: a process that asks for 512 MiB of them gets all of them.

| 1 GiB VM, Intel Mac, footprint (median of 6) | before | after |
|---|---|---|
| idle | 242 MB | 210 MB |
| after 20 execs | 262 MB | 216 MB |

A kernel without huge pages isn't affected. Not measured on Apple silicon.

## Testing

- The integration suite passes on an Intel Mac (macOS 26), together with #1042 and four other branches: 219 of 219 tests. So do the unit tests, except `poolStaysResponsiveWithManyWaiters`, whose time limit is too tight for that machine. Not run on Apple silicon.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
