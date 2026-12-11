## Decisions

- **D1 — a real Intel Mac.** macOS VMs on VZ need Apple silicon (Q8), so the checks ran on a
  MacBookPro15,2 with macOS 15.8.3, with CI's binaries and the published `container` package.
- **D2 — ship the back-deployment library.** Binaries built with Swift 6.2 or later link
  `@rpath/libswiftCompatibilitySpan.dylib`, which macOS 26 has and macOS 15 does not. CI
  uploads it next to `cctl` and `containerization-integration`, which find it in their own
  directory. The signed `container` package already runs on macOS 15.
