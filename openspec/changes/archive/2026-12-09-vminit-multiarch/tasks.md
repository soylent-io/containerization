## 1. Workflow (containerization)

- [x] 1.1 `.github/workflows/vminit-publish.yml`: guest matrix, one `cctl` push
- [x] 1.1a `cctl rootfs create` with several platforms (#1043, cherry-picked)
- [x] 1.2 Run it from a tag; the index lists `linux/arm64/v8` and `linux/amd64` (`0.59.0-multiarch.1`, run 48392245323)
- [x] 1.3 Caches (D5): `cctl` 359 s → 69 s; `vminitd` needed the SDK cached too (F-cache-sdk-mtime)
- [x] 1.4 CI confirms the caches: with unchanged sources `vminitd` 20 s (aarch64) / 19 s (x86_64), `cctl` 12 s (run 48400769425, attempt 2)

## 2. Checks (Intel Mac)

- [x] 2.1 `cctl images pull` of the published tag on the Intel Mac picks amd64, and a container boots with it (`uname -m`: x86_64)

## 3. Record

- [x] 3.1 Reference README: B2 row links this change; findings: F-vminit-arm64-only, F-vminit-publish, F-ghcr-last-version, F-cache-tag-scope, F-cache-sdk-mtime
