Exporting an ext4 image and unpacking the archive into a new one loses files and dates:

- FIFOs and device files are dropped by `EXT4Reader.export`, by `Formatter.unpack`, and refused by `Formatter.create`.
- A timestamp of 0 (1 January 1970) is exported as `Date.distantPast` and comes back as 13 December 1901.

This PR keeps them:

- `export` writes FIFOs and device files. Sockets are still left out, because tar archives can't hold them; hard links to them now are too, as unpacking failed on their missing target.
- `unpack(…, includeSpecialFiles: true)` restores them. The default is `false`, so image layers are unpacked as before: with a device file from a layer, unprivileged processes could open the disks of the VM.
- `create` makes FIFOs, sockets and device files, with a new `device:` parameter for the number, stored as Linux does it. `WriteEntry` gets a `device` property.
- Timestamp 0 is exported as 1970.

An archive made by `export` can now hold entries that the default `unpack` skips, as it did with such entries before.

## Testing

- New unit tests: a rebuild with device numbers of all sizes, a hard-linked FIFO, sockets, replacing files, too large device numbers, skipping by default, and modification times. All unit tests pass, except that `poolStaysResponsiveWithManyWaiters` fails now and then on a busy Mac, also without this change.
- `e2fsck -fn` finds no errors in the original and the rebuilt image, and `debugfs` shows the right types and device numbers.
- Two tests that used a FIFO as an unsupported type now use a mode without a type.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
