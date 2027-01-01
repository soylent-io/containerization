**Not tested with a VM on macOS 27.** It compiles with Xcode 27, and the unit tests pass there. We only have Intel Macs, which macOS 27 doesn't support; the same design runs on them through Virtualization's private API. Help with testing on Apple silicon is welcome.

Lets a guest return memory it doesn't use to macOS on its own, without a balloon target. `VZFreePageReporting` is an opt-in `VZInstanceExtension`: a custom virtio balloon (macOS 27's `VZCustomVirtioDevice`) that only offers `VIRTIO_BALLOON_F_REPORTING`. Linux reports free blocks a few seconds after they're freed, the device marks them `MADV_FREE_REUSABLE`, and macOS takes them when it needs memory. The guest takes a block back by writing to it. No guest kernel patches.

- The API gives a device no addresses for device-writable buffers. The device writes a random marker into the first one, finds the packed ring in guest RAM by it, and then follows the ring. Each element has to match the ring's next position, the element's size and the marker. If anything doesn't match, reporting stops for that VM, which keeps its memory.
- `madvise` is called one host page at a time: for a longer range, pages keep their modified state and are compressed instead of dropped.
- File cache isn't free memory, so it stays until the guest drops it.

Related: #1000 (memory balloon) and the roadmap in #1082.

On an Intel Mac (macOS 26, private API), a 2 GiB VM that had used and freed 1500 MiB went from 2023 to 221 MB under memory pressure.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
