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
import Darwin

/// Guest RAM mapped into this process.
struct GuestRAM {
    /// The guest physical addresses, page aligned.
    let range: Range<UInt64>
    /// Where it's mapped.
    let base: UnsafeMutableRawPointer
    /// Keeps the mapping alive.
    let owner: AnyObject

    /// The host address of `length` bytes at guest physical `address`, valid while the closure runs.
    /// Returns `nil` without calling `body` if they aren't all in RAM.
    func withMemory<T>(at address: UInt64, length: UInt64, _ body: (UnsafeMutableRawPointer) -> T) -> T? {
        guard contains(address, length) else { return nil }
        return withExtendedLifetime(owner) { body(base + Int(address - range.lowerBound)) }
    }

    func contains(_ address: UInt64, _ length: UInt64) -> Bool {
        range.contains(address) && length <= range.upperBound - address
    }
}

/// Finds the guest pages behind the elements of a free page reporting queue.
///
/// Linux reports free pages as device-writable buffers, and Virtualization doesn't give a custom device
/// the addresses of those. The device can write into them though, so it writes a random marker, and
/// this finds the virtqueue in guest RAM by it, then reads the addresses from the descriptors.
///
/// Freeing a page that is in use would corrupt the guest. So after the first element, which must match
/// exactly one place in RAM, every element has to be at the ring's next position, be marked available
/// in the current lap, add up to the element's size and start at the page with its marker.
/// The caller must stop reporting when `locate` returns `nil`.
///
/// Handles packed virtqueues (virtio 1.2, 2.8), without indirect descriptors.
struct ReportedPagesLocator {
    struct Block: Equatable, Sendable {
        var address: UInt64
        var length: UInt64
    }

    static let pageSize: UInt64 = 4096
    /// The most page blocks in one element. Linux uses up to 32 (`PAGE_REPORTING_CAPACITY`).
    static let maxBlocks = 128
    private static let descriptorSize = 16
    private static let flagsOffset = 14

    private enum Flags {
        static let next: UInt16 = 1 << 0
        static let write: UInt16 = 1 << 1
        static let indirect: UInt16 = 1 << 2
        static let available: UInt16 = 1 << 7
        static let used: UInt16 = 1 << 15
    }

    /// The queue's size, in descriptors.
    let queueSize: Int
    /// The ring's address, once found.
    private var ring: UInt64?
    /// Descriptors of all the elements so far.
    private var consumed = 0

    init(queueSize: Int) {
        self.queueSize = queueSize
    }

    /// The pages of the next element, which is `total` bytes long and starts with `marker`.
    mutating func locate(total: UInt64, marker: UInt64, in ram: GuestRAM) -> [Block]? {
        guard queueSize > 0, let ring = ring ?? find(total: total, marker: marker, in: ram) else { return nil }
        self.ring = ring
        // The driver's wrap counter flips every lap, starting at 1.
        let lap = (consumed / queueSize).isMultiple(of: 2)
        let blocks = element(ring: ring, position: consumed % queueSize, lap: lap, total: total, marker: marker, in: ram)
        consumed += blocks?.count ?? 0
        return blocks
    }

    /// The ring whose first element matches, if exactly one does. It's page aligned.
    private func find(total: UInt64, marker: UInt64, in ram: GuestRAM) -> UInt64? {
        var found: UInt64?
        // Skips host pages that hold no data, asking for 64 MiB at a time.
        let chunk = 16384
        let pagesPerHostPage = Int(getpagesize()) / Int(Self.pageSize)
        var resident = [CChar](repeating: 0, count: chunk / pagesPerHostPage)
        for start in stride(from: ram.range.lowerBound, to: ram.range.upperBound, by: chunk * Int(Self.pageSize)) {
            let pages = min(chunk, Int((ram.range.upperBound - start) / Self.pageSize))
            let host = ram.base + Int(start - ram.range.lowerBound)
            let known = mincore(host, pages * Int(Self.pageSize), &resident) == 0
            for page in 0..<pages where !known || resident[page / pagesPerHostPage] & CChar(MINCORE_INCORE) != 0 {
                // Cheap check first: nearly all pages fail it.
                let flags = (host + page * Int(Self.pageSize)).load(fromByteOffset: Self.flagsOffset, as: UInt16.self)
                guard flags & (Flags.available | Flags.used | Flags.write) == Flags.available | Flags.write else { continue }
                let address = start + UInt64(page) * Self.pageSize
                guard element(ring: address, position: 0, lap: true, total: total, marker: marker, in: ram) != nil else { continue }
                guard found == nil else { return nil }
                found = address
            }
        }
        return found
    }

    private func element(
        ring: UInt64, position: Int, lap: Bool, total: UInt64, marker: UInt64, in ram: GuestRAM
    ) -> [Block]? {
        var blocks: [Block] = []
        var sum: UInt64 = 0
        while blocks.count < Self.maxBlocks {
            let index = position + blocks.count
            // Descriptors after the end of the ring belong to the next lap.
            let expected = index < queueSize ? lap : !lap
            guard let (block, flags) = descriptor(ring: ring, index: index % queueSize, in: ram),
                (flags & Flags.available != 0) == expected, (flags & Flags.used != 0) != expected,
                flags & Flags.write != 0, flags & Flags.indirect == 0,
                block.length > 0, (block.address | block.length) % Self.pageSize == 0,
                ram.contains(block.address, block.length)
            else { return nil }
            blocks.append(block)
            sum += block.length
            guard flags & Flags.next == 0 else { continue }
            guard sum == total, ram.withMemory(at: blocks[0].address, length: 8, { $0.load(as: UInt64.self) }) == marker else {
                return nil
            }
            return blocks
        }
        return nil
    }

    private func descriptor(ring: UInt64, index: Int, in ram: GuestRAM) -> (Block, UInt16)? {
        ram.withMemory(at: ring + UInt64(index * Self.descriptorSize), length: UInt64(Self.descriptorSize)) {
            (
                Block(address: $0.load(as: UInt64.self), length: UInt64($0.load(fromByteOffset: 8, as: UInt32.self))),
                $0.load(fromByteOffset: Self.flagsOffset, as: UInt16.self)
            )
        }
    }
}
#endif
