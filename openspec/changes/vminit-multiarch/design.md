## Decisions

- **D1 — GitHub-hosted Linux only.** Creating and pushing the image boots no VM, and `cctl`
  builds on Linux; so no Mac runner is needed.
- **D2 — `cctl` for the per-arch images, `docker buildx imagetools` for the index.**
  `cctl rootfs create` makes the same image as upstream's (one gzip layer, an index with one
  manifest), but stores one platform per reference, so the multi-arch tag is assembled from
  the two pushed tags. `imagetools` is on the hosted runner; no extra download.
- **D3 — tags.** `<version>` is the multi-arch tag; `<version>-arm64` / `-amd64` stay
  published, as the index's sources. Fork versions carry a suffix (e.g. `0.59.0-multiarch.1`) so
  they never collide with upstream's.
- **D4 — no runc**, as upstream's published image.
