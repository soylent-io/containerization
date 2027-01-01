//===----------------------------------------------------------------------===//
// Copyright © 2025-2026 Apple Inc. and the Containerization project authors.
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

//

import Foundation
import SystemPackage
import Testing

@testable import ContainerizationEXT4

struct Ext4SpecialFileTests {
    private let directory = FileManager.default.uniqueTemporaryDirectory()

    private static let devices: [(path: FilePath, type: EXT4.FileModeFlag, major: UInt32, minor: UInt32)] = [
        ("/null", .S_IFCHR, 1, 3),
        ("/whiteout", .S_IFCHR, 0, 0),
        ("/sda", .S_IFBLK, 8, 0),
        ("/extents", .S_IFCHR, 0xf3, 0x0a),  // looks like the magic number of extents
        ("/minor", .S_IFBLK, 8, 0x12345),
        ("/major", .S_IFCHR, 0xabc, 7),
        ("/max", .S_IFCHR, 0xfff, 0xf_ffff),
    ]

    private func image(_ name: String, _ fill: (EXT4.Formatter) async throws -> Void) async throws -> FilePath {
        let path = FilePath(directory.appendingPathComponent(name).path)
        let formatter = try EXT4.Formatter(path, minDiskSize: 1.mib())
        try await fill(formatter)
        try formatter.close()
        return path
    }

    private func rebuilt(_ image: FilePath, includeSpecialFiles: Bool = true) async throws -> EXT4.EXT4Reader {
        let archive = directory.appendingPathComponent("archive.tar")
        try EXT4.EXT4Reader(blockDevice: image).export(archive: FilePath(archive.path))
        return try EXT4.EXT4Reader(
            blockDevice: await self.image("rebuilt") {
                try await $0.unpack(source: archive, compression: .none, includeSpecialFiles: includeSpecialFiles)
            })
    }

    @Test func specialFilesSurviveARebuild() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let original = try await image("original") {
            for device in Self.devices {
                try $0.create(
                    path: device.path, mode: EXT4.Inode.Mode(device.type, 0o620), uid: 100_000, gid: 5,
                    xattrs: ["user.note": Data("a".utf8)], device: (device.major, device.minor))
            }
            try $0.create(path: "/fifo", mode: EXT4.Inode.Mode(.S_IFIFO, 0o640))
            try $0.link(link: "/linked", target: "/fifo")
        }

        for reader in [try EXT4.EXT4Reader(blockDevice: original), try await rebuilt(original)] {
            for device in Self.devices {
                let (_, inode) = try reader.stat(device.path)
                #expect(inode.mode == EXT4.Inode.Mode(device.type, 0o620))
                #expect(inode.device == (device.major, device.minor))
                #expect(inode.uidHigh == 1 && inode.gid == 5)
                let xattrs = try EXT4.EXT4Reader.readInlineExtendedAttributes(from: EXT4.tupleToArray(inode.inlineXattrs))
                #expect(xattrs.contains { $0.fullName == "user.note" && $0.value == Array("a".utf8) })
            }
            let (number, fifo) = try reader.stat("/fifo")
            #expect(fifo.mode == EXT4.Inode.Mode(.S_IFIFO, 0o640))
            #expect(fifo.linksCount == 2)
            #expect(try reader.stat("/linked").inodeNumber == number)
        }
    }

    @Test func specialFilesAreSkippedByDefault() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let original = try await image("original") {
            try $0.create(path: "/fifo", mode: EXT4.Inode.Mode(.S_IFIFO, 0o644))
            try $0.create(path: "/disk", mode: EXT4.Inode.Mode(.S_IFBLK, 0o666), device: (254, 0))
            try $0.create(path: "/file", mode: EXT4.Inode.Mode(.S_IFREG, 0o644))
        }
        let reader = try await rebuilt(original, includeSpecialFiles: false)
        #expect(reader.exists("/file"))
        #expect(!reader.exists("/fifo"))
        #expect(!reader.exists("/disk"))
    }

    @Test func socketsAreLeftOutOfArchives() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let original = try await image("original") {
            try $0.create(path: "/socket", mode: EXT4.Inode.Mode(.S_IFSOCK, 0o755))
            try $0.link(link: "/linked", target: "/socket")
            try $0.create(path: "/file", mode: EXT4.Inode.Mode(.S_IFREG, 0o644))
        }
        #expect(try EXT4.EXT4Reader(blockDevice: original).stat("/socket").inode.mode.isSocket())

        let reader = try await rebuilt(original)
        #expect(reader.exists("/file"))
        #expect(!reader.exists("/socket"))
        #expect(!reader.exists("/linked"))
    }

    @Test func specialFilesReplaceFilesAndAreReplaced() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = try await image("image") {
            try $0.create(path: "/a", mode: EXT4.Inode.Mode(.S_IFREG, 0o644))
            try $0.create(path: "/a", mode: EXT4.Inode.Mode(.S_IFIFO, 0o644))
            try $0.create(path: "/b", mode: EXT4.Inode.Mode(.S_IFCHR, 0o644), device: (1, 3))
            try $0.create(path: "/b", mode: EXT4.Inode.Mode(.S_IFREG, 0o644))
        }
        let reader = try EXT4.EXT4Reader(blockDevice: path)
        #expect(try reader.stat("/a").inode.mode.isFifo())
        #expect(try reader.stat("/b").inode.mode.isReg())
    }

    @Test(arguments: [(0x1000, 0), (0, 0x10_0000)])
    func tooLargeDeviceNumbersAreRefused(major: UInt32, minor: UInt32) async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        _ = try await image("image") { formatter in
            #expect(throws: EXT4.Formatter.Error.unsupportedFiletype) {
                try formatter.create(path: "/device", mode: EXT4.Inode.Mode(.S_IFCHR, 0o644), device: (major, minor))
            }
        }
    }

    @Test(arguments: [0, 1, 1_700_000_000])
    func modificationTimeSurvivesARebuild(seconds: Int) async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let date = Date(timeIntervalSince1970: TimeInterval(seconds))
        let original = try await image("original") {
            try $0.create(
                path: "/file", mode: EXT4.Inode.Mode(.S_IFREG, 0o644),
                ts: FileTimestamps(access: date, modification: date, creation: date))
        }
        let (_, inode) = try await rebuilt(original).stat("/file")
        #expect(Int32(bitPattern: inode.mtime) == seconds)
    }
}
