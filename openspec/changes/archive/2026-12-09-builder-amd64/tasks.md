## 1. Builder image (container-builder-shim)

- [x] 1.1 Fork; Dockerfile builds for the target platform
- [x] 1.2 `builder-publish.yml`; `0.13.3-multiarch.1` published with `linux/arm64` and `linux/amd64`; the amd64 shim is x86-64 (`file`)
- [x] 1.3 Upstream PR apple/container-builder-shim#113 (fix + publish amd64)

## 2. CLI (container)

- [x] 2.1 Builder image default from the fork; builder platform from the host; Rosetta only on arm64 (D2)

## 3. Checks (Intel Mac)

- [x] 3.1 `container build` of an alpine Dockerfile: builds (78 s, first run), the image runs, `x86_64`
- [x] 3.2 `container build --arch arm64 --arch amd64`: one image with both platforms (arm64 under QEMU)
