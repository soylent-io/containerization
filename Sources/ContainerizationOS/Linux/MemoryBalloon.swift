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

#if canImport(Musl)
import Musl
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// The guest's virtio memory balloon, as the guest kernel accounts it.
public enum MemoryBalloon {
    /// Pages the balloon holds, from the contents of `/proc/vmstat`.
    ///
    /// Uses `nr_balloon_pages` (Linux 6.12+), else `balloon_inflate - balloon_deflate`. The
    /// kernel updates both where the balloon driver enqueues and dequeues pages, so they agree.
    /// `nil` when the kernel has neither (built without `CONFIG_MEMORY_BALLOON`).
    public static func pages(vmstat: String) -> UInt64? {
        var fields: [Substring: UInt64] = [:]
        for line in vmstat.split(separator: "\n") {
            let parts = line.split(separator: " ")
            guard parts.count == 2, let value = UInt64(parts[1]) else { continue }
            fields[parts[0]] = value
        }
        if let pages = fields["nr_balloon_pages"] {
            return pages
        }
        guard let inflated = fields["balloon_inflate"], let deflated = fields["balloon_deflate"] else {
            return nil
        }
        return inflated.subtractingClamped(deflated)
    }

    /// `MemTotal` and `MemAvailable` in bytes, from the contents of `/proc/meminfo`.
    /// `nil` when either is missing.
    public static func memory(meminfo: String) -> (totalBytes: UInt64, availableBytes: UInt64)? {
        var total: UInt64?
        var available: UInt64?
        for line in meminfo.split(separator: "\n") {
            let parts = line.split(separator: " ")
            guard parts.count == 3, parts[2] == "kB", let kib = UInt64(parts[1]) else { continue }
            switch parts[0] {
            case "MemTotal:": total = kib &* 1024
            case "MemAvailable:": available = kib &* 1024
            default: continue
            }
            if total != nil, available != nil { break }
        }
        guard let total, let available else { return nil }
        return (total, available)
    }

    /// Bytes the guest's balloon driver holds, or `nil` when no virtio_balloon device is bound.
    public static func size() throws -> UInt64? {
        let driver = "/sys/bus/virtio/drivers/virtio_balloon"
        let bound = (try? FileManager.default.contentsOfDirectory(atPath: driver))?.contains { $0.hasPrefix("virtio") } ?? false
        guard bound else { return nil }
        let vmstat = try String(contentsOfFile: "/proc/vmstat", encoding: .utf8)
        return pages(vmstat: vmstat).map { $0 &* UInt64(getpagesize()) }
    }

    /// The guest's `MemTotal` and `MemAvailable`, from `/proc/meminfo`.
    public static func memory() throws -> (totalBytes: UInt64, availableBytes: UInt64)? {
        memory(meminfo: try String(contentsOfFile: "/proc/meminfo", encoding: .utf8))
    }
}
