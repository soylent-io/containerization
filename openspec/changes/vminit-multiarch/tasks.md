## 1. Workflow (containerization)

- [x] 1.1 `.github/workflows/vminit-publish.yml`: guest matrix, one `cctl` push
- [x] 1.1a `cctl rootfs create` with several platforms (#1043, cherry-picked)
- [ ] 1.2 Run it from a tag; the index lists `linux/arm64/v8` and `linux/amd64`

## 2. Checks (Intel Mac)

- [ ] 2.1 `cctl images pull` of the published tag on the Intel Mac picks amd64, and a container boots with it

## 3. Record

- [ ] 3.1 Reference README: B2 row links this change; findings: F-vminit-arm64-only, the run
