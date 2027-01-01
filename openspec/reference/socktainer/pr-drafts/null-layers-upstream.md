BuildKit writes `"layers": null` in the manifest of a `FROM scratch` image with only metadata (`LABEL`, `CMD`). `Manifest.layers` isn't optional, so loading, unpacking and exporting such an image fail with a `DecodingError`.

Decode `null` as an empty list, for a manifest's `layers` and a configuration's `rootfs.diff_ids`. A missing key is still an error, and no digest changes.

## Testing

- New unit tests: decoding, and loading, cleaning up around, unpacking and saving such an image.
- The integration suite passes on an Intel Mac (macOS 26), together with #1042 and four other branches: 219 of 219 tests. So do the unit tests, except `poolStaysResponsiveWithManyWaiters`, whose time limit is too tight for that machine. Not run on Apple silicon.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
