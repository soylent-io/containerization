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

#if os(macOS)
import ContainerizationOS
import Foundation
import Testing

@testable import Containerization

/// Guest RAM and the driver side of a packed virtqueue.
private final class FakeGuest {
    static let page = ReportedPagesLocator.pageSize

    private final class Memory {
        let base: UnsafeMutableRawPointer

        private let size: Int

        /// Pages aren't resident until something is written to them, like a VM's.
        init(size: Int) {
            self.size = size
            base = mmap(nil, size, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0)
        }

        deinit { munmap(base, size) }
    }

    let ram: GuestRAM
    let ring: UInt64
    let size: Int
    private var position = 0
    private var lap = true

    init(range: Range<UInt64> = 0..<256 * page, ring: UInt64 = 8 * page, size: Int = 64) {
        let memory = Memory(size: range.count)
        ram = GuestRAM(range: range, base: memory.base, owner: memory)
        self.ring = ring
        self.size = size
    }

    func write<T>(_ value: T, at address: UInt64) {
        ram.withMemory(at: address, length: UInt64(MemoryLayout<T>.size)) { $0.storeBytes(of: value, as: T.self) }!
    }

    private func flags(_ lap: Bool, used: Bool) -> UInt16 {
        (lap ? 1 << 7 : 0) | (used == lap ? 1 << 15 : 0)
    }

    /// Queues an element and writes `marker` to its first page.
    func report(_ blocks: [ReportedPagesLocator.Block], marker: UInt64) {
        for (index, block) in blocks.enumerated() {
            let descriptor = ring + UInt64(position * 16)
            write(block.address, at: descriptor)
            write(UInt32(block.length), at: descriptor + 8)
            write(flags(lap, used: false) | 2 | (index < blocks.count - 1 ? 1 : 0), at: descriptor + 14)
            advance()
        }
        write(marker, at: blocks[0].address)
    }

    private func advance() {
        position += 1
        if position == size {
            position = 0
            lap.toggle()
        }
    }
}

struct ReportedPagesLocatorTests {
    typealias Block = ReportedPagesLocator.Block

    private func blocks(_ pages: [(UInt64, UInt64)]) -> [Block] {
        pages.map { Block(address: $0.0 * FakeGuest.page, length: $0.1 * FakeGuest.page) }
    }

    private func total(_ blocks: [Block]) -> UInt64 { blocks.reduce(0) { $0 + $1.length } }

    @Test(arguments: [32, 64, 128, 256, 512])
    func followsTheRingAcrossLaps(size: Int) throws {
        let guest = FakeGuest(size: size)
        var locator = ReportedPagesLocator(queueSize: guest.size)
        var random = SystemRandomNumberGenerator()
        for report in 0..<400 {
            let count = Int.random(in: 1...min(32, size), using: &random)
            let reported = blocks((0..<count).map { (UInt64(20 + $0 * 2 + report % 100), UInt64.random(in: 1...2, using: &random)) })
            let marker = UInt64.random(in: .min ... .max, using: &random)
            guest.report(reported, marker: marker)
            #expect(locator.locate(total: total(reported), marker: marker, in: guest.ram) == reported, "report \(report)")
        }
    }

    @Test func findsARingAndPagesInRAMThatStartsHigher() throws {
        let start: UInt64 = 4.gib()
        let guest = FakeGuest(range: start..<start + 64 * 4096, ring: start + 4096)
        var locator = ReportedPagesLocator(queueSize: guest.size)
        let reported = [Block(address: start + 8 * 4096, length: 8192), Block(address: start, length: 4096)]
        guest.report(reported, marker: 7)
        #expect(locator.locate(total: 12288, marker: 7, in: guest.ram) == reported)
    }

    @Test(arguments: [1, 17, 40, 63, 100] as [UInt64])
    func findsARingAnywhereInLargeRAM(mib: UInt64) throws {
        let guest = FakeGuest(range: 0..<128.mib(), ring: mib.mib() + 5 * 4096)
        var locator = ReportedPagesLocator(queueSize: guest.size)
        let reported = blocks([(3, 1), (20000, 2)])
        guest.report(reported, marker: 7)
        #expect(locator.locate(total: total(reported), marker: 7, in: guest.ram) == reported)
    }

    @Test func rejectsWhatDoesNotMatch() throws {
        let reported = blocks([(20, 1), (30, 2)])
        func locate(total: UInt64 = 3 * 4096, marker: UInt64 = 7, _ change: (FakeGuest) -> Void = { _ in }) -> [Block]? {
            let guest = FakeGuest()
            guest.report(reported, marker: 7)
            change(guest)
            var locator = ReportedPagesLocator(queueSize: guest.size)
            return locator.locate(total: total, marker: marker, in: guest.ram)
        }
        #expect(locate() == reported)
        #expect(locate(total: 4096) == nil)
        #expect(locate(marker: 8) == nil)
        // The second block: used, outside RAM, crossing its end, overflowing, not page aligned, empty, not writable.
        let second: UInt64 = 8 * 4096 + 16
        #expect(locate { $0.write(UInt16(1 << 15 | 1 << 7 | 2), at: second + 14) } == nil)
        #expect(locate { $0.write(UInt64(256 * 4096), at: second) } == nil)
        #expect(locate { $0.write(UInt64(255 * 4096), at: second) } == nil)
        #expect(locate { $0.write(UInt64.max - 4095, at: second) } == nil)
        #expect(locate { $0.write(UInt64(30 * 4096 + 8), at: second) } == nil)
        #expect(locate { $0.write(UInt32(0), at: second + 8) } == nil)
        #expect(locate { $0.write(UInt16(1 << 7), at: second + 14) } == nil)
    }

    @Test func rejectsTwoMatchingRings() throws {
        let guest = FakeGuest()
        guest.report(blocks([(20, 1)]), marker: 7)
        for offset in stride(from: UInt64(0), to: 16, by: 8) {
            guest.write(guest.ram.withMemory(at: guest.ring + offset, length: 8) { $0.load(as: UInt64.self) }!, at: 12 * 4096 + offset)
        }
        var locator = ReportedPagesLocator(queueSize: guest.size)
        #expect(locator.locate(total: 4096, marker: 7, in: guest.ram) == nil)
    }

    @Test func rejectsAnElementFromAnEarlierLap() throws {
        let guest = FakeGuest(size: 32)
        var locator = ReportedPagesLocator(queueSize: guest.size)
        for page in 0..<33 as Range<UInt64> {
            guest.report(blocks([(20 + page, 1)]), marker: 7)
            #expect(locator.locate(total: 4096, marker: 7, in: guest.ram) != nil)
        }
        // Position 1 still holds the first lap's descriptor, and its page the marker.
        #expect(locator.locate(total: 4096, marker: 7, in: guest.ram) == nil)
    }
}
#endif
