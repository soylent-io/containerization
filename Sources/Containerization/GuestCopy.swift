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

import ContainerizationArchive
import ContainerizationError
import ContainerizationOS
import Foundation

/// Copies files between the host and a container root filesystem in the guest.
enum GuestCopy {
    /// Copy a file or directory from the host into the container.
    ///
    /// Data transfer happens over a dedicated vsock connection. For directories,
    /// the source is archived as tar+gzip and streamed directly through vsock
    /// without intermediate temp files.
    static func copyIn(
        vm: any VirtualMachineInstance,
        root: String,
        ports: VsockPortAllocator,
        queue: DispatchQueue,
        from source: URL,
        to destination: URL,
        mode: UInt32 = 0o644,
        createParents: Bool = true,
        chunkSize: Int
    ) async throws {

        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: source.path, isDirectory: &isDirectory) else {
            throw ContainerizationError(.notFound, message: "copyIn: source not found '\(source.path)'")
        }
        let isArchive = isDirectory.boolValue

        let destinationPath: String = try await vm.withAgent { agent in
            guard let vminitd = agent as? Vminitd else {
                throw ContainerizationError(.unsupported, message: "copyIn requires Vminitd agent")
            }

            return try await resolveCopyInDestination(
                root: root,
                from: source,
                to: destination,
                sourceIsDirectory: isArchive,
                using: vminitd
            )
        }

        let port = ports.allocate()
        // Deferred LIFO: hand the listener back before the port number, so
        // a caller that reuses the number immediately finds the port free
        // to listen on again.
        defer { ports.release(port) }
        let listener = try vm.listen(port)
        defer { try? listener.finish() }

        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                try await vm.withAgent { agent in
                    guard let vminitd = agent as? Vminitd else {
                        throw ContainerizationError(.unsupported, message: "copyIn requires Vminitd agent")
                    }
                    try await vminitd.copy(
                        direction: .copyIn,
                        root: root,
                        path: destinationPath,
                        vsockPort: port,
                        mode: mode,
                        createParents: createParents,
                        isArchive: isArchive
                    )
                }
            }

            group.addTask {
                guard let conn = await listener.first(where: { _ in true }) else {
                    throw ContainerizationError(.internalError, message: "copyIn: vsock connection not established")
                }
                try listener.finish()

                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                    queue.async {
                        do {
                            defer { conn.closeFile() }

                            if isArchive {
                                let writer = try ArchiveWriter(configuration: .init(format: .pax, filter: .gzip))
                                try writer.open(fileDescriptor: conn.fileDescriptor)
                                try writer.archiveDirectory(source)
                                try writer.finishEncoding()
                            } else {
                                let srcFd = open(source.path, O_RDONLY)
                                guard srcFd != -1 else {
                                    throw ContainerizationError(
                                        .internalError,
                                        message: "copyIn: failed to open '\(source.path)': \(String(cString: strerror(errno)))"
                                    )
                                }
                                defer { close(srcFd) }

                                var buf = [UInt8](repeating: 0, count: chunkSize)
                                while true {
                                    let n = read(srcFd, &buf, buf.count)
                                    if n == 0 { break }
                                    guard n > 0 else {
                                        throw ContainerizationError(
                                            .internalError,
                                            message: "copyIn: read error: \(String(cString: strerror(errno)))"
                                        )
                                    }
                                    var written = 0
                                    while written < n {
                                        let w = buf.withUnsafeBytes { ptr in
                                            write(conn.fileDescriptor, ptr.baseAddress! + written, n - written)
                                        }
                                        guard w > 0 else {
                                            throw ContainerizationError(
                                                .internalError,
                                                message: "copyIn: vsock write error: \(String(cString: strerror(errno)))"
                                            )
                                        }
                                        written += w
                                    }
                                }
                            }
                            continuation.resume()
                        } catch {
                            continuation.resume(throwing: error)
                        }
                    }
                }
            }

            try await group.waitForAll()
        }
    }

    /// Resolve where a copyIn should land, as a path within the container root
    /// filesystem. The destination is probed in the guest only to apply
    /// cp-style semantics (copy into an existing directory); the returned path
    /// is resolved and confined to the rootfs by the guest when it is written.
    private static func resolveCopyInDestination(
        root: String,
        from source: URL,
        to destination: URL,
        sourceIsDirectory: Bool,
        using vminitd: Vminitd
    ) async throws -> String {
        let stat: ContainerizationOS.Stat?
        do {
            stat = try await vminitd.stat(root: root, path: destination.path)
        } catch let error as ContainerizationError where error.code == .notFound {
            stat = nil
        }
        // Any other error propagates so transport and permission failures are visible.

        guard let stat else {
            if destination.hasDirectoryPath && !sourceIsDirectory {
                throw ContainerizationError(
                    .invalidArgument,
                    message: "destination directory does not exist: \(destination.path)"
                )
            }
            return destination.path
        }

        let destinationIsDirectory = (stat.mode & UInt32(S_IFMT)) == UInt32(S_IFDIR)
        guard destinationIsDirectory else {
            if sourceIsDirectory {
                throw ContainerizationError(
                    .invalidArgument,
                    message: "cannot copy directory over existing file: \(destination.path)"
                )
            }
            return destination.path
        }

        return destination.appendingPathComponent(source.lastPathComponent).path
    }

    /// Copy a file or directory from the container to the host.
    ///
    /// Data transfer happens over a dedicated vsock connection. For directories,
    /// the guest archives the source as tar+gzip and streams it directly through
    /// vsock. The host extracts the archive without intermediate temp files.
    static func copyOut(
        vm: any VirtualMachineInstance,
        root: String,
        ports: VsockPortAllocator,
        queue: DispatchQueue,
        from source: URL,
        to destination: URL,
        createParents: Bool = true,
        chunkSize: Int
    ) async throws {

        if createParents {
            let parentDir = destination.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true)
        }

        let sourcePath = source.path
        let port = ports.allocate()
        // Deferred LIFO: listener back first, then the port number.
        defer { ports.release(port) }
        let listener = try vm.listen(port)
        defer { try? listener.finish() }

        let (metadataStream, metadataCont) = AsyncStream.makeStream(of: Vminitd.CopyMetadata.self)

        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                defer { metadataCont.finish() }
                try await vm.withAgent { agent in
                    guard let vminitd = agent as? Vminitd else {
                        throw ContainerizationError(.unsupported, message: "copyOut requires Vminitd agent")
                    }
                    try await vminitd.copy(
                        direction: .copyOut,
                        root: root,
                        path: sourcePath,
                        vsockPort: port,
                        onMetadata: { meta in
                            metadataCont.yield(meta)
                            metadataCont.finish()
                        }
                    )
                }
            }

            group.addTask {
                guard let metadata = await metadataStream.first(where: { _ in true }) else {
                    throw ContainerizationError(.internalError, message: "copyOut: no metadata received")
                }

                guard let conn = await listener.first(where: { _ in true }) else {
                    throw ContainerizationError(.internalError, message: "copyOut: vsock connection not established")
                }
                try listener.finish()

                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                    queue.async {
                        do {
                            defer { conn.closeFile() }

                            if metadata.isArchive {
                                try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
                                let fh = FileHandle(fileDescriptor: dup(conn.fileDescriptor), closeOnDealloc: true)
                                let reader = try ArchiveReader(format: .pax, filter: .gzip, fileHandle: fh)
                                _ = try reader.extractContents(to: destination)
                            } else {
                                let destFd = open(destination.path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
                                guard destFd != -1 else {
                                    throw ContainerizationError(
                                        .internalError,
                                        message: "copyOut: failed to open '\(destination.path)': \(String(cString: strerror(errno)))"
                                    )
                                }
                                defer { close(destFd) }

                                var buf = [UInt8](repeating: 0, count: chunkSize)
                                while true {
                                    let n = read(conn.fileDescriptor, &buf, buf.count)
                                    if n == 0 { break }
                                    guard n > 0 else {
                                        throw ContainerizationError(
                                            .internalError,
                                            message: "copyOut: vsock read error: \(String(cString: strerror(errno)))"
                                        )
                                    }
                                    var written = 0
                                    while written < n {
                                        let w = buf.withUnsafeBytes { ptr in
                                            write(destFd, ptr.baseAddress! + written, n - written)
                                        }
                                        guard w > 0 else {
                                            throw ContainerizationError(
                                                .internalError,
                                                message: "copyOut: write error: \(String(cString: strerror(errno)))"
                                            )
                                        }
                                        written += w
                                    }
                                }
                            }
                            continuation.resume()
                        } catch {
                            continuation.resume(throwing: error)
                        }
                    }
                }
            }

            try await group.waitForAll()
        }
    }
}
