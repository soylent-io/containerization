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

import Testing

@testable import ContainerizationOS

struct MemoryBalloonTests {
    @Test func prefersBalloonPageCount() {
        let vmstat = """
            nr_free_pages 1000
            nr_balloon_pages 256
            balloon_inflate 900
            balloon_deflate 100
            """
        #expect(MemoryBalloon.pages(vmstat: vmstat) == 256)
    }

    @Test func fallsBackToInflateMinusDeflate() {
        let vmstat = """
            nr_free_pages 1000
            balloon_inflate 900
            balloon_deflate 100
            balloon_migrate 5
            """
        #expect(MemoryBalloon.pages(vmstat: vmstat) == 800)
    }

    @Test func clampsDeflateAboveInflate() {
        #expect(MemoryBalloon.pages(vmstat: "balloon_inflate 1\nballoon_deflate 2\n") == 0)
    }

    @Test func nilWithoutBalloonCounters() {
        #expect(MemoryBalloon.pages(vmstat: "nr_free_pages 1000\nballoon_inflate 5\n") == nil)
        #expect(MemoryBalloon.pages(vmstat: "") == nil)
    }

    @Test func readsMemInfo() {
        let meminfo = """
            MemTotal:        1013084 kB
            MemFree:          512000 kB
            MemAvailable:     700000 kB
            HugePages_Total:       0
            """
        let memory = MemoryBalloon.memory(meminfo: meminfo)
        #expect(memory?.totalBytes == 1_013_084 * 1024)
        #expect(memory?.availableBytes == 700_000 * 1024)
    }

    @Test func nilWithoutMemAvailable() {
        #expect(MemoryBalloon.memory(meminfo: "MemTotal:        1013084 kB\n") == nil)
        #expect(MemoryBalloon.memory(meminfo: "") == nil)
    }
}
