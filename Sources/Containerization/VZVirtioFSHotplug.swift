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
import ContainerizationError
import ContainerizationExtras
import ContainerizationOCI
import Foundation
import Synchronization
@preconcurrency import Virtualization

/// Lets a running VZ virtual machine take new filesystems, so `LinuxPod.addContainer`
/// works after `create()`. Append it to the configuration's `extensions` before boot.
///
/// Virtualization can't add a disk to a running machine, but its virtiofs device takes
/// a new set of shared directories at any time. A disk image is shared through its
/// directory and loop-mounted in the guest; a directory is shared as is. The guest
/// needs loop device support, and the unified virtiofs share gains the directories of
/// the added images.
public struct VZVirtioFSHotplug: VZInstanceExtension {
    public init() {}

    public func didCreate(_ instance: VZVirtualMachineInstance) throws {
        instance.hotplugProvider = VZVirtioFSHotplugProvider(
            instance: instance,
            bootDirectories: try VZVirtualMachineInstance.Configuration.virtioFSDirectories(instance.config.mountsByID)
        )
    }
}

final class VZVirtioFSHotplugProvider: HotplugProvider {
    /// Where the guest mounts the unified share to reach the added directories.
    static let guestRoot = "/run/hotplug"

    private struct Share {
        let url: URL
        var readOnly: Bool
        var users: Int
    }

    private struct State {
        /// The added directories, by tag.
        var shares: [String: Share] = [:]
        /// The tags each container holds: from `hotplug` (rootfs) and from `hotplugVirtioFS`.
        var rootfsTags: [String: [String]] = [:]
        var virtioFSTags: [String: [String]] = [:]
        /// The directories holding links to each container's images.
        var linkDirectories: [String: [URL]] = [:]
        var guestMounted = false
    }

    // Set once in init; weak because the instance owns the provider.
    private nonisolated(unsafe) weak var instance: VZVirtualMachineInstance?
    private let bootShares: [String: Share]
    private let state = Mutex(State())
    private let lock = AsyncLock()

    init(instance: VZVirtualMachineInstance, bootDirectories: [String: VZSharedDirectory]) {
        self.instance = instance
        self.bootShares = bootDirectories.mapValues { Share(url: $0.url, readOnly: $0.isReadOnly, users: 1) }
    }

    func hotplug(_ mount: Mount, id: String) async throws -> AttachedFilesystem {
        let readOnly = mount.options.contains("ro")
        switch mount.runtimeOptions {
        case .virtioblk:
            // A directory of its own, so the guest sees the image under a new tag:
            // a share keeps stale entries for files replaced in a directory it holds.
            let image = URL(fileURLWithPath: mount.source)
            let directory = try FileManager.default.url(
                for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: image, create: true)
            let tag: String
            do {
                try FileManager.default.linkItem(at: image, to: directory.appendingPathComponent(image.lastPathComponent))
                tag = try await add(directory, readOnly: readOnly, id: id, rootfs: true)
            } catch {
                try? FileManager.default.removeItem(at: directory)
                throw error
            }
            state.withLock { $0.linkDirectories[id, default: []].append(directory) }
            return AttachedFilesystem(
                type: mount.type,
                source: "\(Self.guestRoot)/\(tag)/\(image.lastPathComponent)",
                destination: mount.destination,
                options: mount.options + ["loop"]
            )
        case .virtiofs:
            let tag = try await add(URL(fileURLWithPath: mount.source), readOnly: readOnly, id: id, rootfs: true)
            return AttachedFilesystem(
                type: "none",
                source: "\(Self.guestRoot)/\(tag)",
                destination: mount.destination,
                options: ["bind"] + mount.options
            )
        case .shared, .any:
            throw ContainerizationError(.unsupported, message: "hotplug supports disk images and virtiofs directories only")
        }
    }

    func hotplugVirtioFS(_ mounts: [Mount], id: String) async throws {
        for mount in mounts {
            guard case .virtiofs = mount.runtimeOptions else { continue }
            _ = try await add(URL(fileURLWithPath: mount.source), readOnly: mount.options.contains("ro"), id: id, rootfs: false)
        }
    }

    func registerMounts(id: String, rootfs: AttachedFilesystem, additionalMounts: [Mount]) throws {
        guard let instance else {
            throw ContainerizationError(.invalidState, message: "the virtual machine is gone")
        }
        var attached = [rootfs]
        for mount in additionalMounts {
            if case .virtioblk = mount.runtimeOptions {
                throw ContainerizationError(
                    .unsupported,
                    message: "block device \(mount.source) can't be added to a running virtual machine"
                )
            }
            attached.append(try AttachedFilesystem(mount: mount, allocator: Character.blockDeviceTagAllocator()))
        }
        instance.withMountRegistry { $0[id, default: []].append(contentsOf: attached) }
    }

    func releaseHotplug(id: String) async throws {
        try await release(id: id, rootfs: true)
        instance?.withMountRegistry { registry in
            registry[id]?.removeAll { $0.source.hasPrefix(Self.guestRoot + "/") }
            if registry[id]?.isEmpty == true {
                registry.removeValue(forKey: id)
            }
        }
    }

    func releaseVirtioFS(id: String) async throws {
        try await release(id: id, rootfs: false)
    }

    /// Shares `directory` with the guest for container `id` and returns its tag.
    private func add(_ directory: URL, readOnly: Bool, id: String, rootfs: Bool) async throws -> String {
        let tag = try hashFilePath(path: directory.path)
        if let boot = bootShares[tag] {
            // Already shared since boot; the share can't change its mode.
            guard readOnly || !boot.readOnly else {
                throw ContainerizationError(.invalidArgument, message: "\(directory.path) is shared read-only")
            }
            try await lock.withLock { _ in try await self.mountInGuest() }
            return tag
        }
        try await lock.withLock { _ in
            let (before, after) = self.state.withLock { state -> ([String: Share], [String: Share]) in
                let before = state.shares
                if var share = state.shares[tag] {
                    share.users += 1
                    share.readOnly = share.readOnly && readOnly
                    state.shares[tag] = share
                } else {
                    state.shares[tag] = Share(url: directory, readOnly: readOnly, users: 1)
                }
                return (before, state.shares)
            }
            do {
                if Self.directories(before) != Self.directories(after) {
                    try await self.apply(after)
                }
                try await self.mountInGuest()
            } catch {
                self.state.withLock { $0.shares = before }
                try? await self.apply(before)
                throw error
            }
            self.state.withLock { state in
                if rootfs {
                    state.rootfsTags[id, default: []].append(tag)
                } else {
                    state.virtioFSTags[id, default: []].append(tag)
                }
            }
        }
        return tag
    }

    private func release(id: String, rootfs: Bool) async throws {
        try await lock.withLock { _ in
            let (changed, after) = self.state.withLock { state -> (Bool, [String: Share]) in
                let tags =
                    rootfs
                    ? state.rootfsTags.removeValue(forKey: id) ?? []
                    : state.virtioFSTags.removeValue(forKey: id) ?? []
                var changed = false
                for tag in tags {
                    guard var share = state.shares[tag] else { continue }
                    share.users -= 1
                    if share.users == 0 {
                        state.shares.removeValue(forKey: tag)
                        changed = true
                    } else {
                        state.shares[tag] = share
                    }
                }
                return (changed, state.shares)
            }
            if changed {
                try await self.apply(after)
            }
            if rootfs {
                for directory in self.state.withLock({ $0.linkDirectories.removeValue(forKey: id) }) ?? [] {
                    try? FileManager.default.removeItem(at: directory)
                }
            }
        }
    }

    private static func directories(_ shares: [String: Share]) -> [String: VZSharedDirectory] {
        shares.mapValues { VZSharedDirectory(url: $0.url, readOnly: $0.readOnly) }
    }

    /// Replaces the share of the running virtiofs device: the boot directories plus `shares`.
    private func apply(_ shares: [String: Share]) async throws {
        guard let instance else {
            throw ContainerizationError(.invalidState, message: "the virtual machine is gone")
        }
        nonisolated(unsafe) let directories = Self.directories(bootShares.merging(shares) { boot, _ in boot })
        nonisolated(unsafe) let vm = instance.vzVirtualMachine
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            instance.vmQueue.async {
                let device = vm.directorySharingDevices
                    .compactMap { $0 as? VZVirtioFileSystemDevice }
                    .first { $0.tag == "virtiofs" }
                guard let device else {
                    continuation.resume(throwing: ContainerizationError(.notFound, message: "the virtual machine has no virtiofs device"))
                    return
                }
                // Keep the directory objects already shared: files the guest has open
                // through a replaced one fail with EIO.
                let current = (device.share as? VZMultipleDirectoryShare)?.directories ?? [:]
                var next: [String: VZSharedDirectory] = [:]
                for (tag, directory) in directories {
                    if let kept = current[tag], kept.url == directory.url, kept.isReadOnly == directory.isReadOnly {
                        next[tag] = kept
                    } else {
                        next[tag] = directory
                    }
                }
                device.share = VZMultipleDirectoryShare(directories: next)
                continuation.resume()
            }
        }
    }

    /// Mounts the unified share at `guestRoot`, once.
    private func mountInGuest() async throws {
        guard !state.withLock({ $0.guestMounted }), let instance else { return }
        let agent = try await instance.dialAgent()
        do {
            try await agent.mount(
                ContainerizationOCI.Mount(type: "virtiofs", source: "virtiofs", destination: Self.guestRoot, options: [])
            )
            try await agent.close()
        } catch {
            try? await agent.close()
            throw error
        }
        state.withLock { $0.guestMounted = true }
    }
}
#endif
