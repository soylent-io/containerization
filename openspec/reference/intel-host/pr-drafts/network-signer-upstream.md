macOS lets a VM join a vmnet network only if both processes have the same signer. If `container-runtime-linux` and `container-network-vmnet` come from different builds, it refuses, and the container has no network. A few refusals also make macOS's `InternetSharing` crash or loop forever, which breaks every vmnet network on the Mac.

The network helper now compares the runtime's signer with its own before it hands out the network. If they differ, the container's start fails with an error that names both signers and says how to fix it.

- The signers are read with the Security framework. The kernel's answer is wrong while AMFI is off.
- If the runtime's signature can't be read, the helper logs a warning and goes on as before.
- If the files are replaced while an old runtime still runs, the check sees the new file.

## Testing

- Unit tests pass (1,213).
- On an Intel Mac (macOS 26), on the soylent-io fork's `socktainer` branch: a runtime with another signature was refused with the new error, `InternetSharing` saw no refusal, and networking worked afterwards. This branch itself wasn't run with a VM.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
