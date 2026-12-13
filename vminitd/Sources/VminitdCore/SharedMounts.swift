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

#if os(Linux)
import ContainerizationOS

#if canImport(Musl)
import Musl
#elseif canImport(Glibc)
import Glibc
#endif

extension ContainerizationOS.Mount {
    /// Whether to try again after mounting this failed with `error`, `start` being when it was first tried.
    ///
    /// For a moment after VZ changed the virtiofs share of the running VM, opening a file in it can fail with EACCES,
    /// also after it worked once: up to 0.9 s was seen on a busy Mac.
    public func shouldWaitForShare(after error: ContainerizationOS.Mount.Error, since start: ContinuousClock.Instant) -> Bool {
        guard case .errno(let code, _) = error else { return false }
        let elapsed = ContinuousClock.now - start
        // `VZVirtioFSHotplugProvider.guestRoot`: just shared.
        if source.hasPrefix("/run/hotplug/") {
            return (code == EACCES || code == ENOENT) && elapsed < .seconds(10)
        }
        // Containers' directories, files and volumes, also of a VM whose share never changed. Shorter, since `vmexec`
        // waits, and shorter still for what may just be missing.
        guard source.hasPrefix("/run/virtiofs/") || source.hasPrefix("/run/volumes/") else { return false }
        return (code == EACCES && elapsed < .seconds(3)) || (code == ENOENT && elapsed < .seconds(1))
    }
}
#endif
