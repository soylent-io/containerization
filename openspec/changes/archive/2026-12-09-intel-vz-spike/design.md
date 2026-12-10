## Context

State on `main` (7f1c3b9), from `openspec/reference/intel-host/findings.md`:

- The VZ path uses only Linux-guest VZ classes that also exist on Intel (F-vz-generic);
  Rosetta and nested virt are the only Apple-silicon-only parts (F-rosetta-fatal,
  F-nested-guarded).
- The guest side is already built for x86_64 for Linux hosts: kernel config, `vminitd`
  with `MUSL_ARCH`, initfs (F-linux-x86, F-kernel-config, F-vminitd-arch).
- `SystemPlatform.linuxHost` gives `.linuxAmd` on x86_64 (F-host-platform).

## Goals / Non-Goals

**Goals:** one `linux/amd64` container running on an Intel Mac through `cctl`, with
network, a bind mount and exec; answers to Q1 and Q6.

**Non-Goals:** the `container` CLI, packaging, CI, the builder; Rosetta and nested virt
(D-amd64-only, D-no-nested-virt); polishing defaults (B1).

## Decisions

- **S1 — `cctl`, not `container`.** `cctl` drives Containerization directly, so a failure
  points at the library or VZ, not at the CLI's arm64 defaults (F-cli-kernel-default).
- **S2 — guest artefacts built on the Intel Mac.** `vminitd/Makefile` defaults `MUSL_ARCH`
  from the host, so a native build gives x86_64; this also checks that the Static Linux SDK
  path works on Intel. If the toolchain is missing there, cross-build in the Linux dev
  container (`docs/x86_64-build.md`) instead and say so in `findings.md`.
- **S3 — try both kernel formats.** VZ's docs do not settle whether the Intel boot loader
  takes a bzImage; booting both answers Q1 in one go.

## Risks / Trade-offs

- [No Intel Mac with macOS 26] → the block waits on Q3; Apple silicon cannot stand in.
- [VZ cannot boot our guest on Intel] → record why; D-stay-on-vz is revisited before B1.
