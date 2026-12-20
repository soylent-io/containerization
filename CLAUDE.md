@AGENTS.md

# Claude Code (soylent-io fork)

- Workflow simplify step: `/simplify`. Review step: `/code-review medium --max-findings 32`. Run both on `intel-host` and on each upstream PR branch before pushing.
- Builds and unit tests run on builder-linux: `acola builder-linux -- swiftly run swift build --swift-sdk x86_64-apple-macosx -c debug --disable-get-task-allow-entitlement --build-tests +6.3.3`, then `swift test --skip-build` on the Mac. Sign and run the integration tests on the Mac.
