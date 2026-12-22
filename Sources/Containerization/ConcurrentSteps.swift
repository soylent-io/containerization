//===----------------------------------------------------------------------===//
// Copyright © 2026 Apple Inc. and the Containerization project authors.
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//   https://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.
//===----------------------------------------------------------------------===//

/// Runs `steps`, which must not depend on each other, concurrently and throws the first error.
/// A failure doesn't cancel the other steps: all have finished on return, so a caller can clean up after them.
func runConcurrently(_ steps: [@Sendable () async throws -> Void]) async throws {
    let firstError = await withTaskGroup(of: (any Error)?.self) { group in
        for step in steps {
            group.addTask {
                do {
                    try await step()
                    return nil
                } catch {
                    return error
                }
            }
        }
        var firstError: (any Error)?
        for await error in group {
            firstError = firstError ?? error
        }
        return firstError
    }
    if let firstError {
        throw firstError
    }
}
