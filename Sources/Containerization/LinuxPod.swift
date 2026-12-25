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

import ContainerizationError
import ContainerizationExtras
import ContainerizationOCI
import Foundation
import GRPCCore
import Logging
import Synchronization

import struct ContainerizationOS.Terminal
import enum ContainerizationOS.VolumeSubpath

/// NOTE: Experimental API
///
/// `LinuxPod` allows managing multiple Linux containers within a single
/// virtual machine. Each container has its own rootfs and process, but
/// shares the VM's resources (CPU, memory, network).
public final class LinuxPod: Sendable {
    static let maxIDLength = 64

    /// The identifier of the pod.
    public let id: String

    /// Configuration for the pod.
    public let config: Configuration

    /// The size of the pod's virtual machine.
    public let vm: VMResources

    /// The configuration for the LinuxPod.
    public struct Configuration: Sendable {
        /// The network interfaces for the pod.
        public var interfaces: [any Interface] = []
        /// Whether nested virtualization should be turned on for the pod.
        public var virtualization: Bool = false
        /// Optional file path to store serial boot logs.
        public var bootLog: BootLog?
        /// Whether containers in the pod should share a PID namespace.
        /// When enabled, all containers can see each other's processes.
        ///
        /// The pause process that owns the namespace runs unfiltered — it is
        /// launched by `vmexec`, which ignores `spec.linux.seccomp` — so a
        /// ``seccompProfile`` does not cover everything visible in the
        /// namespace. It runs as uid 0 with an empty capability set, in its own
        /// mount namespace.
        public var shareProcessNamespace: Bool = false
        /// The default hostname for all containers in the pod.
        /// Individual containers can override this by setting their own `hostname` configuration.
        public var hostname: String?
        /// The default DNS configuration for all containers in the pod.
        /// Individual containers can override this by setting their own `dns` configuration.
        public var dns: DNS?
        /// The default hosts file configuration for all containers in the pod.
        /// Individual containers can override this by setting their own `hosts` configuration.
        public var hosts: Hosts?
        /// Volumes attached to the pod. Can be shared with multiple containers.
        public var volumes: [PodVolume] = []
        /// EXPERIMENTAL: Path in the root filesystem for the virtual machine
        /// where the OCI runtime used to spawn the pod's containers lives.
        /// Applies to every container in the pod.
        public var ociRuntimePath: String?
        /// The default seccomp filter for the pod's containers. Defaults to
        /// ``LinuxContainer/Configuration/SeccompProfile/unconfined``; requires
        /// ``ociRuntimePath``. Individual containers can override this by
        /// setting their own `seccompProfile` configuration. Does not cover the
        /// pause process — see ``shareProcessNamespace``.
        public var seccompProfile: LinuxContainer.Configuration.SeccompProfile = .unconfined
        /// Extension objects that participate in the VM instance lifecycle.
        public var extensions: [any Sendable] = []

        public init() {}
    }

    /// Configuration for a container within the pod.
    public struct ContainerConfiguration: Sendable {
        /// Configuration for the init process of the container.
        public var process = LinuxProcessConfiguration()
        /// The container's CPU cgroup limit, in whole cores. May exceed the pod's VM for oversubscription.
        public var cpus: Int = 4
        /// The container's memory cgroup limit in bytes. May exceed the pod's VM for oversubscription.
        public var memoryInBytes: UInt64 = 1024.mib()
        /// The hostname for the container.
        public var hostname: String?
        /// The system control options for the container.
        public var sysctl: [String: String] = [:]
        /// The mounts for the container.
        public var mounts: [Mount] = LinuxContainer.defaultMounts()
        /// Paths inside the container that vmexec hides from the workload.
        /// Defaults to the OCI standard set (``LinuxContainer/defaultMaskedPaths()``),
        /// matching the restricted capability baseline. Set to `[]` to opt out,
        /// or append to extend it.
        public var maskedPaths: [String] = LinuxContainer.defaultMaskedPaths()
        /// Paths inside the container that vmexec marks read-only.
        /// Defaults to the OCI standard set (``LinuxContainer/defaultReadonlyPaths()``),
        /// matching the restricted capability baseline. Set to `[]` to opt out,
        /// or append to extend it.
        public var readonlyPaths: [String] = LinuxContainer.defaultReadonlyPaths()
        /// The Unix domain socket relays to setup for the container.
        public var sockets: [UnixSocketConfiguration] = []
        /// The DNS configuration for the container.
        public var dns: DNS?
        /// The hosts file configuration for the container.
        public var hosts: Hosts?
        /// The seccomp filter for the container's processes. Overrides the
        /// pod-level ``Configuration/seccompProfile`` when set. Anything other
        /// than ``LinuxContainer/Configuration/SeccompProfile/unconfined``
        /// requires the pod's ``Configuration/ociRuntimePath``.
        public var seccompProfile: LinuxContainer.Configuration.SeccompProfile?
        /// Run the container with a minimal init process that handles signal
        /// forwarding and zombie reaping.
        public var useInit: Bool = false
        /// cgroup v2 files to write in the container's cgroup, as OCI
        /// `linux.resources.unified`: file name to value, for example
        /// `["memory.oom.group": "1"]`. The guest writes them after the limits
        /// above, so a key here wins over them, as in runc.
        public var unified: [String: String] = [:]

        public init() {}
    }

    /// A volume that is attached at the pod level and can be shared by multiple containers.
    public struct PodVolume: Sendable {
        /// Describes the backing storage for the volume.
        public enum Source: Sendable {
            /// A network block device (NBD) volume.
            case nbd(url: URL, timeout: TimeInterval? = nil, readOnly: Bool = false)
            /// A disk-image file on the host, attached as a virtio-block device.
            case diskImage(path: URL, readOnly: Bool = false)
            /// An in-memory (tmpfs) volume mounted inside the guest.
            case tmpfs(sizeBytes: UInt64? = nil)
            /// A host directory shared over virtio-fs.
            case virtiofs(path: URL, readOnly: Bool = true)
        }

        /// The logical name of this volume. Containers reference this name
        /// via `Mount.sharedMount(name:destination:)` in their mounts.
        public var name: String
        /// The backing storage source for this volume.
        public var source: Source
        /// The filesystem format on the volume.
        public var format: String

        public init(name: String, source: Source, format: String) {
            self.name = name
            self.source = source
            self.format = format
        }

        func toMount() -> Mount {
            switch source {
            case .nbd(let url, let timeout, let readOnly):
                var runtimeOptions: [String] = []
                if let timeout {
                    runtimeOptions.append("vzTimeout=\(timeout)")
                }
                return Mount.block(
                    format: self.format,
                    source: url.absoluteString,
                    destination: LinuxPod.guestVolumePath(name),
                    options: readOnly ? ["ro"] : [],
                    runtimeOptions: runtimeOptions
                )
            case .diskImage(let path, let readOnly):
                return Mount.block(
                    format: self.format,
                    source: path.absolutePath(),
                    destination: LinuxPod.guestVolumePath(name),
                    options: readOnly ? ["ro"] : []
                )
            case .tmpfs(let sizeBytes):
                return Mount.any(
                    type: "tmpfs",
                    source: "tmpfs",
                    destination: LinuxPod.guestVolumePath(name),
                    options: sizeBytes.map { ["size=\($0)"] } ?? []
                )
            case .virtiofs(let path, let readOnly):
                return Mount.share(
                    source: path.absolutePath(),
                    destination: LinuxPod.guestVolumePath(name),
                    options: readOnly ? ["ro"] : []
                )
            }
        }
    }

    private struct PodContainer: Sendable {
        let id: String
        let rootfs: Mount
        let config: ContainerConfiguration
        /// The container's own profile, or the pod's when it set none.
        let seccomp: ResolvedSeccomp
        var state: ContainerState
        var process: LinuxProcess?
        var fileMountContext: FileMountContext
        /// The sockets relayed for the container: its configured ones and those added by `relayUnixSocket`.
        var sockets: [UnixSocketConfiguration]
        /// Whether the rootfs is mounted in the guest.
        var rootfsMounted = false
        /// How far a stop got with the process.
        var processStage = ProcessStage.running

        enum ProcessStage: Sendable {
            case running
            /// Exited, not yet deleted.
            case exited
            /// A delete failed: its host side is gone, the guest may still hold the container.
            case deleteFailed
        }

        enum ContainerState: Sendable {
            case registered
            case created
            case started
            case stopped
            case errored
        }
    }

    private let state: AsyncMutex<State>

    // Ports to be allocated from for stdio and for
    // unix socket relays that are sharing a guest
    // uds to the host. Released ports are reused — see
    // `VsockPortAllocator` for why that matters.
    private let hostVsockPorts: VsockPortAllocator
    // Ports we request the guest to allocate for unix socket relays from
    // the host.
    private let guestVsockPorts: Atomic<UInt32>
    // Concurrent: copies to different containers run in parallel.
    private let copyQueue = DispatchQueue(label: "com.apple.containerization.pod.copy", attributes: .concurrent)

    private struct State: Sendable {
        var phase: Phase
        var containers: [String: PodContainer]
        var pausePID: Int32?
        // Whether the unified virtiofs share is mounted at `/run/virtiofs` in the guest
        var unifiedVirtiofsMounted: Bool = false
        // Volumes attached at runtime via attachVolume, unmounted at stop().
        var attachedVolumes: [PodVolume] = []
        // Devices attached at boot, by container ID. Block devices stay attached until the VM
        // stops, so a container re-added with the same rootfs or block mounts mounts them again.
        var bootDevices: [String: BootDevices] = [:]
        // The agent connection the last setup left open for the next one, or for a container's start.
        var idleAgent: (any VirtualMachineAgent)?

        mutating func takeAgent(from vm: any VirtualMachineInstance) async throws -> any VirtualMachineAgent {
            guard let agent = idleAgent.take() else {
                return try await vm.dialAgent()
            }
            guard vm.state == .running else {
                try? await agent.close()
                // Throws.
                return try await vm.dialAgent()
            }
            return agent
        }

        mutating func closeIdleAgent() async {
            try? await idleAgent.take()?.close()
        }

        func startedContainerVM(_ containerID: String, _ operation: String) throws -> any VirtualMachineInstance {
            let createdState = try phase.createdState(operation)
            guard let container = containers[containerID] else {
                throw ContainerizationError(.notFound, message: "container \(containerID) not found in pod")
            }
            guard container.state == .started else {
                throw ContainerizationError(.invalidState, message: "container \(containerID) must be started to \(operation)")
            }
            return createdState.vm
        }
    }

    struct BootDevices: Sendable {
        /// The rootfs, then the other mounts given to the VM at boot.
        let mounts: [Mount]
        /// Their attachments, in the same order.
        let attachments: [AttachedFilesystem]
        /// The files of the block mounts as opened at boot, in the same order.
        let files: [FileIdentity?]

        init(mounts: [Mount], attachments: [AttachedFilesystem]) {
            self.mounts = mounts
            self.attachments = attachments
            self.files = mounts.map { Self.isBlock($0) ? FileIdentity(path: $0.source) : nil }
        }

        /// The devices attached at boot for `rootfs` and each of `others`, nil where none is.
        ///
        /// Only block devices match, each to one mount: a virtiofs share is released, and its
        /// tag freed, when its container stops. A device matches a mount of the same file it
        /// opened at boot, not one put at its path since, and with the same read-only mode.
        func devices(rootfs: Mount, others: [Mount]) -> (rootfs: AttachedFilesystem?, others: [AttachedFilesystem?]) {
            guard !mounts.isEmpty, mounts.count == attachments.count else {
                return (nil, others.map { _ in nil })
            }
            func matches(_ index: Int, _ mount: Mount) -> Bool {
                let boot = mounts[index]
                guard Self.isBlock(boot), Self.isBlock(mount), boot.source == mount.source, boot.type == mount.type,
                    boot.options.contains("ro") == mount.options.contains("ro"), let file = files[index]
                else {
                    return false
                }
                return FileIdentity(path: mount.source) == file
            }
            var free = Array(mounts.indices.dropFirst())
            let others = others.map { mount -> AttachedFilesystem? in
                guard let match = free.firstIndex(where: { matches($0, mount) }) else {
                    return nil
                }
                return attachments[free.remove(at: match)]
            }
            return (matches(0, rootfs) ? attachments[0] : nil, others)
        }

        private static func isBlock(_ mount: Mount) -> Bool {
            if case .virtioblk = mount.runtimeOptions {
                return true
            }
            return false
        }
    }

    /// A file by device and inode, which a new file at the same path doesn't share.
    struct FileIdentity: Equatable, Sendable {
        let device: UInt64
        let inode: UInt64

        /// Identifies the file `path` resolves to, following symlinks.
        init?(path: String) {
            let target = URL(filePath: path).resolvingSymlinksInPath().path
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: target),
                let device = (attributes[.systemNumber] as? NSNumber)?.uint64Value,
                let inode = (attributes[.systemFileNumber] as? NSNumber)?.uint64Value
            else {
                return nil
            }
            self.device = device
            self.inode = inode
        }
    }

    private enum Phase: Sendable {
        /// The pod has been created but no live resources are running.
        case initialized
        /// The pod's virtual machine has been setup and the runtime environment has been configured.
        case created(CreatedState)
        /// The pod's virtual machine is paused.
        case paused(CreatedState)
        /// An error occurred during the lifetime of this class.
        case errored(Swift.Error)

        struct CreatedState: Sendable {
            let vm: any VirtualMachineInstance
            let relayManager: UnixSocketRelayManager
        }

        func createdState(_ operation: String) throws -> CreatedState {
            switch self {
            case .created(let state):
                return state
            case .errored(let err):
                throw err
            case .paused:
                throw Self.pausedError(operation)
            default:
                throw ContainerizationError(
                    .invalidState,
                    message: "failed to \(operation): pod must be created"
                )
            }
        }

        /// Agent calls on a paused pod would block until resume, so fail them instead.
        func checkNotPaused(_ operation: String) throws {
            if case .paused = self {
                throw Self.pausedError(operation)
            }
        }

        static func pausedError(_ operation: String) -> ContainerizationError {
            ContainerizationError(.invalidState, message: "failed to \(operation): pod is paused")
        }

        mutating func validateForCreate() throws {
            switch self {
            case .initialized:
                break
            case .errored(let err):
                throw err
            default:
                throw ContainerizationError(
                    .invalidState,
                    message: "pod must be in initialized state to create"
                )
            }
        }

        mutating func setErrored(error: Swift.Error) {
            self = .errored(error)
        }
    }

    private let vmm: VirtualMachineManager
    private let logger: Logger?

    /// A pod or container seccomp setting, resolved as far as it can be without
    /// a container's process configuration. `.default` needs the init process's
    /// capabilities, which differ per container, so it carries the verified
    /// architecture and the profile itself is built in ``generateRuntimeSpec``.
    private enum ResolvedSeccomp: Sendable {
        case unconfined
        case defaultProfile(arch: Arch)
        case profile(LinuxSeccomp)
    }

    /// The pod-level filter, applied to containers that set none of their own.
    private let seccomp: ResolvedSeccomp

    /// Create a new `LinuxPod`. A `VirtualMachineManager` instance must be
    /// provided that will handle launching the virtual machine the containers
    /// will execute inside of. `vm` sizes that virtual machine.
    public init(
        _ id: String,
        vmm: VirtualMachineManager,
        vm: VMResources = .default,
        logger: Logger? = nil,
        configuration: (inout Configuration) throws -> Void
    ) throws {
        guard id.count <= Self.maxIDLength else {
            throw ContainerizationError(
                .invalidArgument,
                message: "pod id length \(id.count) exceeds maximum of \(Self.maxIDLength) characters"
            )
        }
        self.id = id
        self.vmm = vmm
        self.vm = vm
        self.hostVsockPorts = VsockPortAllocator(base: 0x1000_0000)
        self.guestVsockPorts = Atomic<UInt32>(0x1000_0000)
        self.logger = logger

        var config = Configuration()
        try configuration(&config)

        self.seccomp = try Self.resolveSeccomp(config.seccompProfile, ociRuntimePath: config.ociRuntimePath)

        self.config = config
        self.state = AsyncMutex(State(phase: .initialized, containers: [:], pausePID: nil))
    }

    /// Resolve a seccomp setting against the pod's runtime, rejecting a profile
    /// that no runtime will install. `vmexec` does not read
    /// `spec.linux.seccomp`, so such a container would run unfiltered while
    /// every observable said it was sandboxed.
    private static func resolveSeccomp(
        _ profile: LinuxContainer.Configuration.SeccompProfile,
        ociRuntimePath: String?
    ) throws -> ResolvedSeccomp {
        switch profile {
        case .unconfined:
            return .unconfined
        case .default:
            try Self.requireOCIRuntime(ociRuntimePath)
            // Verified here so an unsupported architecture fails before the
            // caller has booted a VM.
            return .defaultProfile(arch: try Arch.currentVerified())
        case .profile(let profile):
            try Self.requireOCIRuntime(ociRuntimePath)
            return .profile(profile)
        }
    }

    private static func requireOCIRuntime(_ ociRuntimePath: String?) throws {
        guard ociRuntimePath != nil else {
            throw ContainerizationError(
                .invalidArgument,
                message: "seccompProfile requires ociRuntimePath: seccomp is applied by the OCI runtime, and the default vmexec launch path ignores it"
            )
        }
    }

    private static func createDefaultRuntimeSpec(_ containerID: String, podID: String) -> Spec {
        .init(
            process: .init(),
            hostname: containerID,
            root: .init(
                path: Self.guestRootfsPath(containerID),
                readonly: false
            ),
            linux: .init(
                resources: .init(),
                cgroupsPath: Self.cgroupsPath(containerID, podID: podID)
            )
        )
    }

    private static func cgroupsPath(_ containerID: String, podID: String) -> String {
        "/container/pod/\(podID)/\(containerID)"
    }

    /// What a generated runtime spec is for. The guest keeps only
    /// `spec.process` (plus `root`, to resolve the user) for an exec.
    private enum SpecPurpose {
        case containerInit
        case exec
    }

    private func generateRuntimeSpec(
        containerID: String,
        config: ContainerConfiguration,
        rootfs: Mount,
        seccomp: ResolvedSeccomp,
        purpose: SpecPurpose
    ) throws -> Spec {
        var spec = Self.createDefaultRuntimeSpec(containerID, podID: self.id)

        // Process configuration
        spec.process = config.process.toOCI()

        // Wrap with init process if requested.
        if config.useInit {
            let originalArgs = spec.process?.args ?? []
            spec.process?.args = ["/.cz-init", "--"] + originalArgs
        }

        // General toggles
        // Container-level hostname takes precedence; fall back to pod-level hostname.
        if let hostname = config.hostname ?? self.config.hostname {
            spec.hostname = hostname
        }

        // Linux toggles
        spec.linux?.sysctl = config.sysctl
        spec.linux?.maskedPaths = config.maskedPaths
        spec.linux?.readonlyPaths = config.readonlyPaths

        // If the rootfs was requested as read-only, set it in the OCI spec.
        // We let the OCI runtime remount as ro, instead of doing it originally.
        spec.root?.readonly = rootfs.options.contains("ro")

        // Resource limits.
        spec.linux?.resources?.cpu = LinuxCPU(
            quota: Int64(config.cpus * 100_000),
            period: 100_000
        )
        spec.linux?.resources?.memory = LinuxMemory(
            limit: Int64(config.memoryInBytes)
        )
        if !config.unified.isEmpty {
            spec.linux?.resources?.unified = config.unified
        }

        // Init spec only. runc installs seccomp for `runc exec` from the
        // container's saved config.json, so a profile in an exec's spec would
        // change nothing in the guest and just add ~12 KB of JSON per exec.
        if case .containerInit = purpose, let profile = Self.seccompProfile(seccomp, for: config) {
            // Not `spec.linux?.seccomp = ...`: that is a silent no-op when
            // `linux` is nil, and the failure mode is a container running
            // unfiltered with nothing saying so.
            guard var linux = spec.linux else {
                throw ContainerizationError(
                    .internalError,
                    message: "cannot apply the seccomp profile: the runtime spec has no linux section"
                )
            }
            linux.seccomp = profile
            spec.linux = linux
        }

        return spec
    }

    /// A container's seccomp filter, or `nil` when it runs unfiltered. The
    /// default profile is resolved against that container's init-process
    /// capabilities, which is what runc installs for its execs too.
    private static func seccompProfile(_ resolved: ResolvedSeccomp, for config: ContainerConfiguration) -> LinuxSeccomp? {
        switch resolved {
        case .unconfined:
            return nil
        case .defaultProfile(let arch):
            return .defaultProfile(capabilities: config.process.toOCI().capabilities, arch: arch)
        case .profile(let profile):
            return profile
        }
    }

    /// The pod volumes' key in the VM's mounts, apart from the containers' IDs, one of which may be the pod's.
    private static let podVolumesMountID = "pod-volumes"

    static func guestRootfsPath(_ containerID: String) -> String {
        "/run/container/\(containerID)/rootfs"
    }

    static func guestSocketStagingPath(_ socketID: String) -> String {
        "/run/sockets/\(socketID).sock"
    }

    private static func guestVolumePath(_ volumeName: String) -> String {
        "/run/volumes/\(volumeName)"
    }
}

extension LinuxPod {
    /// Number of CPU cores allocated to the pod's VM.
    public var cpus: Int {
        vm.cpus
    }

    /// Amount of memory in bytes allocated for the pod's VM.
    public var memoryInBytes: UInt64 {
        vm.memoryInBytes
    }

    /// Network interfaces of the pod.
    public var interfaces: [any Interface] {
        config.interfaces
    }

    /// Add a container to the pod.
    ///
    /// When called before `create()`, the container is registered for setup during VM creation.
    /// When called after `create()`, the container is hotplugged into the running VM.
    /// If the underlying VMM does not support hotplug, an error is thrown.
    /// An ID in use can be added again once its container is stopped and removed; block devices
    /// still attached from boot under that ID (the same image, flags and file) are mounted again
    /// rather than attached twice. Other block mounts, besides the rootfs, are refused with
    /// `.unsupported` once the pod is created.
    public func addContainer(
        _ id: String,
        rootfs: Mount,
        configuration: @Sendable @escaping (inout ContainerConfiguration) throws -> Void
    ) async throws {
        guard id.count <= Self.maxIDLength else {
            throw ContainerizationError(
                .invalidArgument,
                message: "container id length \(id.count) exceeds maximum of \(Self.maxIDLength) characters"
            )
        }
        guard id != Self.podVolumesMountID else {
            throw ContainerizationError(.invalidArgument, message: "container id \(id) is reserved for the pod's volumes")
        }
        try await self.state.withLock { state in
            guard state.containers[id] == nil else {
                throw ContainerizationError(
                    .invalidArgument,
                    message: "container with id \(id) already exists in pod"
                )
            }

            var config = ContainerConfiguration()
            try configuration(&config)

            // A container's own profile wins over the pod's. Resolved here so a
            // profile the runtime cannot install is rejected at add time,
            // before the VM boots or the container is hotplugged.
            let seccomp: ResolvedSeccomp
            if let override = config.seccompProfile {
                seccomp = try Self.resolveSeccomp(override, ociRuntimePath: self.config.ociRuntimePath)
            } else {
                seccomp = self.seccomp
            }

            // An OCI runtime needs a tmpfs on /dev. Written back into the stored
            // config so every later read of `container.config.mounts` sees the
            // rewrite, not just the VM mounts derived from it here.
            config.mounts = LinuxContainer.mountsForRuntime(
                config.mounts,
                ociRuntimePath: self.config.ociRuntimePath,
                containerID: id,
                logger: self.logger
            )

            let fileMountContext = try FileMountContext.prepare(mounts: config.mounts)

            switch state.phase {
            case .initialized:
                state.containers[id] = PodContainer(
                    id: id,
                    rootfs: rootfs,
                    config: config,
                    seccomp: seccomp,
                    state: .registered,
                    process: nil,
                    fileMountContext: fileMountContext,
                    sockets: config.sockets
                )

            case .created(let createdState):
                let vm = createdState.vm

                var modifiedRootfs = rootfs
                modifiedRootfs.options.removeAll(where: { $0 == "ro" })

                // Filter out shared mounts — those are handled separately as
                // pod volume bind mounts. Without it here, a container added to an
                // already-created would add a duplicated mount into the shared VM.
                let addedMounts = fileMountContext.transformedMounts.filter {
                    if case .shared = $0.runtimeOptions { return false }
                    return true
                }
                // Only the rootfs is hotplugged as a block device. Those attached at boot stay
                // attached: mount them again rather than attaching their images twice.
                let bootDevices = state.bootDevices[id]?.devices(rootfs: modifiedRootfs, others: addedMounts)
                let nonSharedMounts = try addedMounts.enumerated().map { index, mount -> Mount in
                    guard case .virtioblk = mount.runtimeOptions else {
                        return mount
                    }
                    guard let attached = bootDevices?.others[index] else {
                        throw ContainerizationError(
                            .unsupported,
                            message: "block device \(mount.source) can't be added to a running pod"
                        )
                    }
                    return .any(type: mount.type, source: attached.source, destination: mount.destination, options: mount.options)
                }

                let attachment: AttachedFilesystem
                if let bootRootfs = bootDevices?.rootfs {
                    // The rest of the add still needs hotplug.
                    guard vm.supportsHotplug else {
                        throw ContainerizationError(.unsupported, message: "hotplug not supported")
                    }
                    attachment = bootRootfs
                } else {
                    attachment = try await vm.hotplug(modifiedRootfs, id: id)
                }

                var updatedFileMountContext = fileMountContext
                // The relays this add started; another container's may share a socket's ID.
                var relayed: [UnixSocketConfiguration] = []
                var rootfsMounted = false
                do {
                    let virtioFSMounts = fileMountContext.transformedMounts.filter {
                        if case .virtiofs(_) = $0.runtimeOptions { return true }
                        return false
                    }
                    if !virtioFSMounts.isEmpty {
                        try await vm.hotplugVirtioFS(virtioFSMounts, id: id)
                    }

                    let agent = try await state.takeAgent(from: vm)
                    do {
                        var mount = attachment.to
                        mount.destination = Self.guestRootfsPath(id)
                        try await agent.mount(mount)
                        rootfsMounted = true

                        try vm.registerMounts(
                            id: id,
                            rootfs: attachment,
                            additionalMounts: nonSharedMounts
                        )

                        // Mount this container's additional virtiofs shares in the
                        // guest. create() does this for boot-time containers (the
                        // /run/virtiofs loop); the hotplug path must do the same or
                        // the container's bind mounts from /run/virtiofs/<tag> fail
                        // with ENOENT.
                        //
                        // Derive the tags from the additional mounts directly rather
                        // than from vm.mounts[id], so this is independent of the
                        // rootfs (which may be virtiofs or virtio-blk) and of mount
                        // ordering. The rootfs is mounted at /run/container/<id>/rootfs
                        // and is never consumed from /run/virtiofs.
                        let newVirtiofsTags = try virtioFSMounts.map { try hashFilePath(path: $0.source) }
                        if !newVirtiofsTags.isEmpty {
                            try await agent.mkdir(path: "/run/virtiofs", all: true, perms: 0o755)
                            if vm.virtiofsLayout == .perTag {
                                // Tags already mounted in the guest at boot or by a
                                // prior hotplug (i.e. present on another container).
                                let alreadyMounted = Set(
                                    vm.mounts
                                        .filter { $0.key != id }
                                        .values.flatMap { $0 }
                                        .filter { $0.type == "virtiofs" }
                                        .map { $0.source }
                                )
                                var seen: Set<String> = []
                                for tag in newVirtiofsTags
                                where !alreadyMounted.contains(tag) && seen.insert(tag).inserted {
                                    let dest = "/run/virtiofs/\(tag)"
                                    try await agent.mkdir(path: dest, all: true, perms: 0o755)
                                    try await agent.mount(
                                        ContainerizationOCI.Mount(
                                            type: "virtiofs",
                                            source: tag,
                                            destination: dest,
                                            options: []
                                        ))
                                }
                            } else if !state.unifiedVirtiofsMounted && vm.virtiofsLayout == .unified {
                                // Unified layout: one /run/virtiofs mount for the
                                // VM's lifetime, so mount it only if nothing has
                                // mounted it at boot or on an earlier hotplug.
                                try await agent.mount(
                                    ContainerizationOCI.Mount(
                                        type: "virtiofs",
                                        source: "virtiofs",
                                        destination: "/run/virtiofs",
                                        options: []
                                    ))
                                state.unifiedVirtiofsMounted = true
                            }
                        }

                        if fileMountContext.hasFileMounts {
                            let containerMounts = vm.mounts[id] ?? []
                            try await updatedFileMountContext.mountHoldingDirectories(
                                vmMounts: containerMounts,
                                agent: agent
                            )
                        }

                        try await self.configureNameResolution(id, config: config, agent: agent)

                        for socket in config.sockets {
                            try await self.relayUnixSocket(
                                socket: socket,
                                containerID: id,
                                relayManager: createdState.relayManager,
                                agent: agent
                            )
                            relayed.append(socket)
                        }
                    } catch {
                        try? await agent.close()
                        throw error
                    }

                    state.containers[id] = PodContainer(
                        id: id,
                        rootfs: rootfs,
                        config: config,
                        seccomp: seccomp,
                        state: .created,
                        process: nil,
                        fileMountContext: updatedFileMountContext,
                        sockets: config.sockets,
                        rootfsMounted: true
                    )
                    state.idleAgent = agent
                } catch let addError {
                    var failed = PodContainer(
                        id: id,
                        rootfs: rootfs,
                        config: config,
                        seccomp: seccomp,
                        state: .errored,
                        process: nil,
                        fileMountContext: updatedFileMountContext,
                        sockets: relayed,
                        rootfsMounted: rootfsMounted
                    )
                    do {
                        try await Self.teardownContainer(&failed, in: createdState)
                    } catch {
                        // Kept, so that stopping or removing it finishes the cleanup.
                        state.containers[id] = failed
                    }
                    throw addError
                }

            case .paused:
                throw Phase.pausedError("addContainer")

            case .errored(let err):
                throw err
            }
        }
    }

    /// Create and start the underlying pod's virtual machine and set up
    /// the runtime environment. All registered containers will have their
    /// rootfs mounted, but no init processes will be running.
    public func create() async throws {
        try await self.state.withLock { state in
            try state.phase.validateForCreate()

            // Build mountsByID for all containers.
            // Strip "ro" from rootfs options - we handle readonly via the OCI spec's
            // root.readonly field and remount in vmexec after setup is complete.
            // Use transformedMounts from fileMountContext (file mounts become directory shares).
            var mountsByID: [String: [Mount]] = [:]
            for (id, container) in state.containers {
                var modifiedRootfs = container.rootfs
                modifiedRootfs.options.removeAll(where: { $0 == "ro" })
                // Filter out shared mounts — those are handled separately as pod volume bind mounts.
                let containerMounts = container.fileMountContext.transformedMounts.filter {
                    if case .shared = $0.runtimeOptions { return false }
                    return true
                }
                mountsByID[id] = [modifiedRootfs] + containerMounts
            }

            // Validate pod volume names are unique.
            var volumeNames = Set<String>()
            for volume in self.config.volumes {
                guard volumeNames.insert(volume.name).inserted else {
                    throw ContainerizationError(
                        .invalidArgument,
                        message: "duplicate pod volume name \"\(volume.name)\""
                    )
                }
            }

            // Validate that all shared mounts reference valid pod volume names.
            for (id, container) in state.containers {
                for mount in container.config.mounts {
                    if case .shared = mount.runtimeOptions {
                        guard volumeNames.contains(mount.source) else {
                            throw ContainerizationError(
                                .invalidArgument,
                                message: "container \(id) references unknown pod volume \"\(mount.source)\""
                            )
                        }
                    }
                }
            }
            let podVolumeMounts = self.config.volumes.map { $0.toMount() }
            if !podVolumeMounts.isEmpty {
                mountsByID[Self.podVolumesMountID] = podVolumeMounts
            }

            // Capture into an immutable `let` so the value is safely usable
            // from the concurrent setup steps below. The container
            // path makes the same decision in LinuxContainer.create — CH
            // only attaches a virtiofs device when shares are configured,
            // so mounting an unbacked /run/virtiofs would fail with EINVAL
            // on the CH backend.
            let hasVirtiofsMount = mountsByID.values.contains { mounts in
                mounts.contains { mount in
                    if case .virtiofs = mount.runtimeOptions { return true }
                    return false
                }
            }

            var vmConfig = VMConfiguration(
                cpus: self.vm.cpus,
                memoryInBytes: self.vm.memoryInBytes,
                interfaces: self.config.interfaces,
                mountsByID: mountsByID,
                bootLog: self.config.bootLog,
                nestedVirtualization: self.config.virtualization
            )
            vmConfig.extensions = self.config.extensions
            let creationConfig = StandardVMConfig(configuration: vmConfig)
            let vm = try await self.vmm.create(config: creationConfig)
            let relayManager = UnixSocketRelayManager(vm: vm, hostPorts: self.hostVsockPorts)
            try await vm.start()

            do {
                let containers = state.containers
                let shareProcessNamespace = self.config.shareProcessNamespace
                let pausePIDHolder = Mutex<Int32?>(nil)
                let fileMountContextUpdates = Mutex<[String: FileMountContext]>([:])

                let agent = try await vm.dialAgent()
                do {
                    // Each step only depends on what comes before it in the same step.
                    var steps: [@Sendable () async throws -> Void] = [
                        {
                            try await agent.standardSetup()
                            if shareProcessNamespace {
                                let pid = try await self.startPauseContainer(vm: vm, agent: agent)
                                pausePIDHolder.withLock { $0 = pid }
                            }
                        },
                        {
                            if hasVirtiofsMount {
                                try await self.mountVirtiofsShares(vm: vm, agent: agent)
                            }
                            // Mount file mount holding directories under /run for each container.
                            for (id, container) in containers {
                                if container.fileMountContext.hasFileMounts {
                                    var ctx = container.fileMountContext
                                    let containerMounts = vm.mounts[id] ?? []
                                    try await ctx.mountHoldingDirectories(
                                        vmMounts: containerMounts,
                                        agent: agent
                                    )
                                    fileMountContextUpdates.withLock { $0[id] = ctx }
                                }
                            }

                            try await self.mountVolumes(vm: vm, agent: agent)
                        },
                        { try await self.setupInterfaces(agent: agent) },
                    ]
                    steps += containers.values.map { container in
                        { try await self.setupRootfs(of: container, vm: vm, agent: agent) }
                    }
                    // The VM root's /etc/resolv.conf links to /run/etc/resolv.conf.
                    if let dns = self.config.dns {
                        steps.append { try await agent.configureDNS(config: dns, location: "/run") }
                    }

                    try await runConcurrently(steps)

                    // Start up unix socket relays for each container.
                    for (_, container) in containers {
                        for socket in container.config.sockets {
                            try await self.relayUnixSocket(
                                socket: socket,
                                containerID: container.id,
                                relayManager: relayManager,
                                agent: agent
                            )
                        }
                    }
                } catch {
                    try? await agent.close()
                    throw error
                }
                state.idleAgent = agent

                state.pausePID = pausePIDHolder.withLock { $0 }
                state.unifiedVirtiofsMounted = hasVirtiofsMount && vm.virtiofsLayout == .unified

                // Apply file mount context updates.
                let updates = fileMountContextUpdates.withLock { $0 }
                for (id, ctx) in updates {
                    state.containers[id]?.fileMountContext = ctx
                }

                // Transition all containers to created state
                state.bootDevices = [:]
                for (id, container) in state.containers {
                    state.containers[id]?.state = .created
                    state.containers[id]?.rootfsMounted = true
                    // The relays started above.
                    state.containers[id]?.sockets = container.config.sockets
                    if let mounts = mountsByID[id], let attachments = vm.mounts[id] {
                        state.bootDevices[id] = BootDevices(mounts: mounts, attachments: attachments)
                    }
                }

                state.phase = .created(.init(vm: vm, relayManager: relayManager))
            } catch {
                try? await relayManager.stopAll()
                try? await vm.stop()
                state.phase.setErrored(error: error)
                throw error
            }
        }
    }

    /// Starts the container whose PID namespace the pod's containers share, and returns its PID.
    private func startPauseContainer(vm: any VirtualMachineInstance, agent: any VirtualMachineAgent) async throws -> Int32 {
        let pauseID = "pause-\(self.id)"
        let pauseRootfsPath = "/run/container/\(pauseID)/rootfs"

        // Bind mount /sbin into the pause container rootfs.
        // This is where the guest agent lives.
        try await agent.mount(
            ContainerizationOCI.Mount(
                type: "",
                source: "/sbin",
                destination: "\(pauseRootfsPath)/sbin",
                options: ["bind"]
            ))

        var pauseSpec = Self.createDefaultRuntimeSpec(pauseID, podID: self.id)
        pauseSpec.process?.args = ["/sbin/vminitd", "pause"]
        pauseSpec.hostname = ""
        pauseSpec.mounts = LinuxContainer.defaultMounts().map {
            ContainerizationOCI.Mount(
                type: $0.type,
                source: $0.source,
                destination: $0.destination,
                options: $0.options
            )
        }
        pauseSpec.linux?.namespaces = [
            LinuxNamespace(type: .cgroup),
            LinuxNamespace(type: .ipc),
            LinuxNamespace(type: .mount),
            LinuxNamespace(type: .pid),
            LinuxNamespace(type: .uts),
        ]

        // Create LinuxProcess for pause container. It stays on
        // vmexec under any pod runtime: its rootfs is a bind of
        // the guest's /sbin, not an image, and the containers
        // join its PID namespace by path either way. vmexec
        // ignores spec.linux.seccomp, so it runs unfiltered.
        let process = LinuxProcess(
            pauseID,
            containerID: pauseID,
            spec: pauseSpec,
            io: LinuxProcess.Stdio(stdin: nil, stdout: nil, stderr: nil),
            portAllocator: self.hostVsockPorts,
            ociRuntimePath: nil,
            agent: agent,
            vm: vm,
            logger: self.logger
        )

        try await process.start()
        self.logger?.debug("Pause container started", metadata: ["pid": "\(process.pid)"])
        return process.pid
    }

    /// Mounts the VM's virtiofs shares under /run/virtiofs. For when a container or volume has one:
    /// VZ tolerates the unbacked mount; CH does not.
    private func mountVirtiofsShares(vm: any VirtualMachineInstance, agent: any VirtualMachineAgent) async throws {
        try await agent.mkdir(path: "/run/virtiofs", all: true, perms: 0o755)
        if vm.virtiofsLayout == .perTag {
            // CH backend: one virtio-fs device per source-hash
            // tag, so mount each tag separately at
            // /run/virtiofs/<tag>. See LinuxContainer for the
            // VZ vs. CH model split.
            var seenTags: Set<String> = []
            for (_, attached) in vm.mounts {
                for entry in attached where entry.type == "virtiofs" {
                    guard seenTags.insert(entry.source).inserted else { continue }
                    let dest = "/run/virtiofs/\(entry.source)"
                    try await agent.mkdir(path: dest, all: true, perms: 0o755)
                    try await agent.mount(
                        ContainerizationOCI.Mount(
                            type: "virtiofs",
                            source: entry.source,
                            destination: dest,
                            options: []
                        ))
                }
            }
        } else {
            try await agent.mount(
                ContainerizationOCI.Mount(
                    type: "virtiofs",
                    source: "virtiofs",
                    destination: "/run/virtiofs",
                    options: []
                ))
        }
    }

    /// Mounts the pod-level volumes; virtiofs ones are bound from /run/virtiofs.
    private func mountVolumes(vm: any VirtualMachineInstance, agent: any VirtualMachineAgent) async throws {
        let podVolumeAttachments = vm.mounts[Self.podVolumesMountID] ?? []
        for (index, volume) in self.config.volumes.enumerated() {
            guard index < podVolumeAttachments.count else {
                throw ContainerizationError(
                    .notFound,
                    message: "attached filesystem not found for pod volume \"\(volume.name)\""
                )
            }
            let attachment = podVolumeAttachments[index]
            let guestPath = Self.guestVolumePath(volume.name)

            // create() mounts every virtiofs tag at /run/virtiofs/<tag> on both VZ and CH.
            if case .virtiofs(_, let readOnly) = volume.source {
                try await agent.mount(
                    ContainerizationOCI.Mount(
                        type: "",
                        source: "/run/virtiofs/\(attachment.source)",
                        destination: guestPath,
                        options: readOnly ? ["bind", "ro"] : ["bind"]
                    ))
                continue
            }

            try await agent.mount(
                ContainerizationOCI.Mount(
                    type: volume.format,
                    source: attachment.source,
                    destination: guestPath,
                    options: attachment.options
                ))
        }
    }

    /// Mounts the container's rootfs, then sets up name resolution in it.
    private func setupRootfs(of container: PodContainer, vm: any VirtualMachineInstance, agent: any VirtualMachineAgent) async throws {
        guard let attachments = vm.mounts[container.id], let rootfsAttachment = attachments.first else {
            throw ContainerizationError(.notFound, message: "rootfs mount not found for container \(container.id)")
        }
        var rootfs = rootfsAttachment.to
        rootfs.destination = Self.guestRootfsPath(container.id)
        try await agent.mount(rootfs)

        try await self.configureNameResolution(container.id, config: container.config, agent: agent)
    }

    private func setupInterfaces(agent: any VirtualMachineAgent) async throws {
        // For every interface asked for:
        // 1. Add the address requested
        // 2. Online the adapter
        // 3. For the first interface, add the default route
        var defaultRouteSet = false
        for (index, i) in self.interfaces.enumerated() {
            let name = "eth\(index)"
            try await agent.setupInterface(
                i,
                name: name,
                setDefaultRoute: !defaultRouteSet,
                logger: self.logger
            )
            defaultRouteSet = true
        }
    }

    /// Sets up /etc/resolv.conf and /etc/hosts in the container's mounted rootfs, if asked for.
    /// Container-level config takes precedence over pod-level config.
    private func configureNameResolution(
        _ containerID: String,
        config: ContainerConfiguration,
        agent: any VirtualMachineAgent
    ) async throws {
        let rootfs = Self.guestRootfsPath(containerID)
        var steps: [@Sendable () async throws -> Void] = []
        if let dns = config.dns ?? self.config.dns {
            steps.append { try await agent.configureDNS(config: dns, location: rootfs) }
        }
        if let hosts = config.hosts ?? self.config.hosts {
            steps.append { try await agent.configureHosts(config: hosts, location: rootfs) }
        }
        try await runConcurrently(steps)
    }

    /// Start a container's initial process.
    public func startContainer(_ containerID: String) async throws {
        try await self.state.withLock { state in
            let createdState = try state.phase.createdState("startContainer")

            guard var container = state.containers[containerID] else {
                throw ContainerizationError(
                    .notFound,
                    message: "container \(containerID) not found in pod"
                )
            }

            guard container.state == .created else {
                throw ContainerizationError(
                    .invalidState,
                    message: "container \(containerID) must be in created state to start"
                )
            }

            let agent = try await state.takeAgent(from: createdState.vm)
            do {
                var spec = try self.generateRuntimeSpec(
                    containerID: containerID,
                    config: container.config,
                    rootfs: container.rootfs,
                    seccomp: container.seccomp,
                    purpose: .containerInit
                )
                // We don't need the rootfs, nor do OCI runtimes want it included.
                // Also filter out file mount holding directories - we mount those separately under /run.
                // Transform virtiofs mounts to bind mounts from /run/virtiofs/{tag}
                let containerMounts = createdState.vm.mounts[containerID] ?? []
                let holdingTags = container.fileMountContext.holdingDirectoryTags
                var mounts: [ContainerizationOCI.Mount] =
                    containerMounts.dropFirst()
                    .filter { !holdingTags.contains($0.source) }
                    .map { attached -> ContainerizationOCI.Mount in
                        if attached.type == "virtiofs" {
                            // Transform to bind mount from holding directory
                            return ContainerizationOCI.Mount(
                                type: "none",
                                source: "/run/virtiofs/\(attached.source)",
                                destination: attached.destination,
                                options: ["bind"] + attached.options
                            )
                        }
                        return attached.to
                    }
                    + container.fileMountContext.ociBindMounts()

                // When useInit is enabled, bind mount vminitd from the VM's filesystem
                // into the container so it can be executed.
                if container.config.useInit {
                    mounts.append(
                        ContainerizationOCI.Mount(
                            type: "bind",
                            source: "/sbin/vminitd",
                            destination: "/.cz-init",
                            options: ["bind", "ro"]
                        ))
                }

                // Bind mount staged sockets into the container. Sockets relayed
                // .into the container are created in a staging directory outside
                // the rootfs to avoid symlink traversal and mount shadowing.
                for socket in container.config.sockets where socket.direction == .into {
                    mounts.append(
                        ContainerizationOCI.Mount(
                            type: "bind",
                            source: Self.guestSocketStagingPath(socket.id),
                            destination: socket.destination.path,
                            options: ["bind"]
                        ))
                }

                // Bind mount pod volumes into the container.
                // A subpath travels as a mount option; the guest agent resolves it
                // beneath the volume and replaces the source (see `VolumeSubpath`).
                for mount in container.config.mounts {
                    guard case .shared(let subpath) = mount.runtimeOptions else {
                        continue
                    }

                    var options = ["bind"] + mount.options
                    if let subpath {
                        options.append(VolumeSubpath.toMountOption(subpath))
                    }

                    mounts.append(
                        ContainerizationOCI.Mount(
                            type: "none",
                            source: Self.guestVolumePath(mount.source),
                            destination: mount.destination,
                            options: options
                        ))
                }

                spec.mounts = cleanAndSortMounts(mounts)

                // Configure namespaces for the container
                var namespaces: [LinuxNamespace] = [
                    LinuxNamespace(type: .cgroup),
                    LinuxNamespace(type: .ipc),
                    LinuxNamespace(type: .mount),
                    LinuxNamespace(type: .uts),
                ]

                // Either join pause container's pid ns or create a new one
                if self.config.shareProcessNamespace, let pausePID = state.pausePID {
                    let nsPath = "/proc/\(pausePID)/ns/pid"

                    self.logger?.debug(
                        "Container joining pause PID namespace",
                        metadata: [
                            "container": "\(containerID)",
                            "pausePID": "\(pausePID)",
                            "nsPath": "\(nsPath)",
                        ])

                    namespaces.append(LinuxNamespace(type: .pid, path: nsPath))
                } else {
                    namespaces.append(LinuxNamespace(type: .pid))
                }

                spec.linux?.namespaces = namespaces

                let stdio = IOUtil.setup(
                    portAllocator: self.hostVsockPorts,
                    stdin: container.config.process.stdin,
                    stdout: container.config.process.stdout,
                    stderr: container.config.process.stderr
                )

                let process = LinuxProcess(
                    containerID,
                    containerID: containerID,
                    spec: spec,
                    io: stdio,
                    portAllocator: self.hostVsockPorts,
                    ociRuntimePath: self.config.ociRuntimePath,
                    agent: agent,
                    vm: createdState.vm,
                    logger: self.logger
                )
                do {
                    try await process.start()
                } catch {
                    // The guest may have created, or even started, its container before the start failed.
                    // Deleting it there also unmounts the rootfs, and its relays stop first, so it can't be
                    // started again: stop and re-add it. One the guest never had, without relays, stays created.
                    let hadRelays = !container.sockets.isEmpty
                    do {
                        if try await Self.deleteGuestContainer(&container, agent: agent, relayManager: createdState.relayManager) {
                            container.rootfsMounted = false
                            container.state = .errored
                        }
                    } catch {
                        container.state = .errored
                    }
                    if hadRelays {
                        container.state = .errored
                    }
                    state.containers[containerID] = container
                    throw error
                }

                container.process = process
                container.processStage = .running
                container.state = .started
                state.containers[containerID] = container
            } catch {
                try? await agent.close()
                throw error
            }
        }
    }

    /// Stop a container from executing.
    public func stopContainer(_ containerID: String) async throws {
        let process = try await self.state.withLock { state -> LinuxProcess? in
            let createdState = try state.phase.createdState("stopContainer")

            guard var container = state.containers[containerID] else {
                throw ContainerizationError(
                    .notFound,
                    message: "container \(containerID) not found in pod"
                )
            }

            // With the VM gone, nothing is left to kill or unmount.
            if container.state != .stopped, Self.isGone(createdState.vm) {
                // The guest side of its relays went with the VM: stop the host side.
                for socket in container.sockets {
                    try? await createdState.relayManager.stop(socket: socket)
                }
                container.sockets = []
                // Only its host side is left to release: the guest is gone.
                await container.process?.releaseHostSide()
                container.state = .stopped
                container.process = nil
                container.processStage = .running
                container.rootfsMounted = false
                state.containers[containerID] = container
                return nil
            }

            switch (container.state, container.process) {
            case (.stopped, _):
                // Allow stop to be called multiple times
                return nil
            case (.created, nil), (.errored, nil):
                // Never started, or its stop failed after its process was gone
                do {
                    // A failed start may have left its container in the guest, keeping the rootfs busy.
                    let agent = try await createdState.vm.dialAgent()
                    do {
                        if try await Self.deleteGuestContainer(&container, agent: agent, relayManager: createdState.relayManager) {
                            container.rootfsMounted = false
                        }
                        try await agent.close()
                    } catch {
                        try? await agent.close()
                        throw error
                    }
                    try await Self.teardownContainer(&container, in: createdState)
                    container.state = .stopped
                    state.containers[containerID] = container
                } catch {
                    container.state = .errored
                    state.containers[containerID] = container
                    throw error
                }
                return nil
            case (.errored, let process?) where container.processStage != .running:
                // Its process is gone: finish the stop without killing it again.
                do {
                    try await Self.finishStop(&container, process: process, in: createdState)
                    state.containers[containerID] = container
                } catch {
                    state.containers[containerID] = container
                    throw error
                }
                return nil
            case (.started, let process?), (.errored, let process?):
                // An errored container's process may be alive: kill it again.
                return process
            case (.registered, _), (.created, _), (.started, nil):
                break
            }
            throw ContainerizationError(
                .invalidState,
                message: "container \(containerID) must be in started state to stop"
            )
        }
        guard let process else {
            return
        }

        // Outside the lock: a process in uninterruptible sleep would hold up the whole pod.
        do {
            try await process.kill(.kill)
        } catch {
            // It can't be signalled, e.g. the agent is gone: stopping or removing it again retries.
            if await self.markErrored(process, of: containerID) {
                throw error
            }
            return
        }
        do {
            // SIGKILL takes effect once the process leaves an uninterruptible sleep.
            _ = try await process.wait(timeoutInSeconds: 10)
        } catch {
            // Until the process is gone the container keeps its rootfs in place, so stopping can be retried.
            if await self.isRunning(process, of: containerID) {
                throw error
            }
            return
        }

        try await self.state.withLock { state in
            guard case .created(let createdState) = state.phase, var container = state.containers[containerID],
                container.process === process
            else {
                // Another stop got here first.
                return
            }
            container.processStage = .exited
            defer { state.containers[containerID] = container }
            try await Self.finishStop(&container, process: process, in: createdState)
        }
    }

    /// Takes a container whose process exited out of the guest and deletes the process. On
    /// failure the container is errored, and stopping or removing it again picks up from there.
    private static func finishStop(
        _ container: inout PodContainer,
        process: LinuxProcess,
        in createdState: Phase.CreatedState
    ) async throws {
        do {
            try await teardownContainer(&container, in: createdState)
            switch container.processStage {
            case .running, .exited:
                container.processStage = .deleteFailed
                try await process.delete()
            case .deleteFailed:
                // The process caches its failed delete: ask the guest directly. vminitd keeps
                // the container until a delete succeeds, so its ID can't be reused before.
                let id = container.id
                _ = try await createdState.vm.withAgent { agent in
                    try await Self.deleteGuestContainer(id, agent: agent)
                }
            }
        } catch {
            container.state = .errored
            throw error
        }
        container.process = nil
        container.processStage = .running
        container.state = .stopped
    }

    /// Stops the container's relays, which keep its rootfs busy, then kills and deletes it in the
    /// guest, which unmounts the rootfs; says whether the guest had it.
    private static func deleteGuestContainer(
        _ container: inout PodContainer,
        agent: any VirtualMachineAgent,
        relayManager: UnixSocketRelayManager
    ) async throws -> Bool {
        let relays = Mutex(container.sockets)
        defer { container.sockets = relays.withLock { $0 } }
        try await stopRelays(relays, agent: agent, relayManager: relayManager)
        return try await deleteGuestContainer(container.id, agent: agent)
    }

    /// Kills and deletes container `id` in the guest, and says whether the guest had it; one it
    /// doesn't have is deleted already.
    @discardableResult
    private static func deleteGuestContainer(_ id: String, agent: any VirtualMachineAgent) async throws -> Bool {
        // A start whose reply was lost may have left the process running.
        try? await agent.signalProcess(id: id, containerID: id, signal: SIGKILL)
        _ = try? await agent.waitProcess(id: id, containerID: id, timeoutInSeconds: 5)
        do {
            try await agent.deleteProcess(id: id, containerID: id)
            return true
        } catch let error as RPCError where error.code == .notFound {
            // Deleted already, or never created
            return false
        }
    }

    /// Whether `process` is still the running process of container `containerID`.
    private func isRunning(_ process: LinuxProcess, of containerID: String) async -> Bool {
        await self.state.withLock { state in
            guard case .created = state.phase else {
                return false
            }
            return state.containers[containerID]?.process === process
        }
    }

    /// Marks container `containerID` errored if `process` is still its running process, and says whether it was.
    private func markErrored(_ process: LinuxProcess, of containerID: String) async -> Bool {
        await self.state.withLock { state in
            guard case .created = state.phase, var container = state.containers[containerID], container.process === process else {
                return false
            }
            container.state = .errored
            state.containers[containerID] = container
            return true
        }
    }

    /// Remove a stopped container from the pod, so a container with its ID can be added again.
    /// A container whose stop failed is stopped again first; if that fails, it stays.
    public func removeContainer(_ containerID: String) async throws {
        let stopAgain = await self.state.withLock { state in
            guard case .created = state.phase else {
                return false
            }
            return state.containers[containerID]?.state == .errored
        }
        if stopAgain {
            // The ID is freed only once its process is deleted and its rootfs is out of the guest.
            try await self.stopContainer(containerID)
        }
        try await self.state.withLock { state in
            guard let container = state.containers[containerID] else {
                throw ContainerizationError(
                    .notFound,
                    message: "container \(containerID) not found in pod"
                )
            }
            var created = false
            if case .created = state.phase {
                created = true
            }
            switch container.state {
            case .registered, .stopped:
                state.containers.removeValue(forKey: containerID)
            case .errored where !created:
                // The VM is gone, and the container's process and devices with it.
                state.containers.removeValue(forKey: containerID)
            case .created, .started, .errored:
                throw ContainerizationError(
                    .invalidState,
                    message: "container \(containerID) must be stopped to be removed"
                )
            }
        }
    }

    /// Stops the container's relays and unmounts its rootfs, then releases its devices once unmounted.
    private static func teardownContainer(_ container: inout PodContainer, in createdState: Phase.CreatedState) async throws {
        var firstError: Error?
        if container.rootfsMounted || !container.sockets.isEmpty {
            do {
                try await unmountContainer(
                    container.id, sockets: &container.sockets, rootfsMounted: &container.rootfsMounted, in: createdState)
            } catch {
                firstError = error
            }
        }
        // A device can't go while the guest still has it mounted.
        if !container.rootfsMounted {
            do {
                try await releaseContainerDevices(container.id, vm: createdState.vm)
            } catch {
                firstError = firstError ?? error
            }
        }
        if let firstError {
            throw firstError
        }
    }

    /// Stops the container's socket relays, whose guest side keeps its rootfs busy, then unmounts the
    /// rootfs if `rootfsMounted`, even if a relay failed to stop. `sockets` keeps the relays still to
    /// stop and `rootfsMounted` turns false once unmounted.
    private static func unmountContainer(
        _ containerID: String,
        sockets: inout [UnixSocketConfiguration],
        rootfsMounted: inout Bool,
        in createdState: Phase.CreatedState
    ) async throws {
        let vm = createdState.vm
        // With a device per tag, the guest mounts each at /run/virtiofs/<tag>. Releasing the
        // container's shares removes the devices of tags no one else uses: unmount those first.
        let virtiofsTags: Set<String>
        if vm.virtiofsLayout == .perTag {
            let mounts = vm.mounts
            let others = mounts.filter { $0.key != containerID }.values.flatMap { $0 }.filter { $0.type == "virtiofs" }
            virtiofsTags = Set((mounts[containerID] ?? []).filter { $0.type == "virtiofs" }.map(\.source))
                .subtracting(others.map(\.source))
        } else {
            virtiofsTags = []
        }
        let relays = Mutex(sockets)
        defer { sockets = relays.withLock { $0 } }
        let relayManager = createdState.relayManager
        let mounted = rootfsMounted
        // Recorded as they happen: closing the agent can still fail after the umount.
        let outcome = Mutex<(unmounted: Bool, error: (any Error)?)>((!mounted, nil))
        do {
            try await vm.withAgent { agent in
                do {
                    try await Self.stopRelays(relays, agent: agent, relayManager: relayManager)
                } catch {
                    outcome.withLock { $0.error = $0.error ?? error }
                }
                if mounted {
                    do {
                        try await agent.umount(path: Self.guestRootfsPath(containerID), flags: 0)
                        outcome.withLock { $0.unmounted = true }
                    } catch let error as RPCError where error.code == .notFound {
                        // Not mounted, e.g. the reply to an earlier umount was lost.
                        outcome.withLock { $0.unmounted = true }
                    } catch {
                        outcome.withLock { $0.error = $0.error ?? error }
                    }
                }
                // The devices of these tags are released once the rootfs is unmounted, not before.
                if outcome.withLock({ $0.unmounted }) {
                    for tag in virtiofsTags {
                        // Best effort: a hotplugged virtiofs rootfs isn't mounted there.
                        try? await agent.umount(path: "/run/virtiofs/\(tag)", flags: 0)
                    }
                }
            }
        } catch {
            outcome.withLock { $0.error = $0.error ?? error }
        }
        let (unmounted, error) = outcome.withLock { $0 }
        if unmounted {
            rootfsMounted = false
        }
        if let error {
            throw error
        }
    }

    /// Whether `vm` has stopped or crashed. VZ reports a crashed VM, and a paused one, as unknown.
    private static func isGone(_ vm: any VirtualMachineInstance) -> Bool {
        switch vm.state {
        case .stopped, .stopping:
            return true
        case .starting, .running:
            return false
        case .unknown:
            #if os(macOS)
            return (vm as? VZVirtualMachineInstance)?.hasFailed ?? false
            #else
            return false
            #endif
        }
    }

    /// Stops the relays of `sockets`, dropping each once stopped. The guest side stops first, so a host
    /// port goes back to the allocator only once nothing in the guest can dial it.
    private static func stopRelays(
        _ sockets: borrowing Mutex<[UnixSocketConfiguration]>,
        agent: any VirtualMachineAgent,
        relayManager: UnixSocketRelayManager
    ) async throws {
        let pending = sockets.withLock { $0 }
        guard !pending.isEmpty else {
            return
        }
        guard let relayAgent = agent as? SocketRelayAgent else {
            throw ContainerizationError(.unsupported, message: "VirtualMachineAgent does not support relaySocket surface")
        }
        var firstError: Error?
        for socket in pending {
            do {
                // One the guest failed to close may still hold its socket in the rootfs: it stays
                // listed, with its host relay and port, for a retry to stop.
                try await stopGuestRelay(socket, agent: relayAgent)
            } catch {
                firstError = firstError ?? error
                continue
            }
            sockets.withLock { $0.removeAll { $0.id == socket.id } }
            // A host relay that fails to stop keeps its port reserved.
            try? await relayManager.stop(socket: socket)
        }
        if let firstError {
            throw firstError
        }
    }

    /// Stops the guest side of `socket`'s relay. Throws if the guest may still have it running: on
    /// `internalError` vminitd has dropped the relay but may have failed to close it, and older
    /// vminitd also answers so for an unknown relay.
    private static func stopGuestRelay(_ socket: UnixSocketConfiguration, agent: SocketRelayAgent) async throws {
        do {
            try await agent.stopSocketRelay(configuration: socket)
        } catch let error as RPCError where error.code == .notFound {
            // Never started, or stopped already
        }
    }

    /// Releases the container's hotplugged devices and virtiofs shares, both even if one fails.
    private static func releaseContainerDevices(_ containerID: String, vm: any VirtualMachineInstance) async throws {
        var firstError: Error?
        do {
            try await vm.releaseHotplug(id: containerID)
        } catch {
            firstError = error
        }
        do {
            try await vm.releaseVirtioFS(id: containerID)
        } catch {
            firstError = firstError ?? error
        }
        if let firstError {
            throw firstError
        }
    }

    /// Attaches and mounts a pod volume while the pod is running, as create()
    /// does for volumes declared in the configuration. Containers reference it
    /// via `Mount.sharedMount(name:destination:)`, and stop() unmounts it.
    public func attachVolume(_ volume: PodVolume) async throws {
        try await self.state.withLock { state in
            let createdState = try state.phase.createdState("attach volume")
            guard createdState.vm.state == .running else {
                throw ContainerizationError(
                    .invalidState,
                    message: "failed to attach volume: the pod's virtual machine is not running"
                )
            }
            let declared = self.config.volumes.contains { $0.name == volume.name }
            let attached = state.attachedVolumes.contains { $0.name == volume.name }
            guard !declared && !attached else {
                throw ContainerizationError(
                    .invalidArgument,
                    message: "duplicate pod volume name \"\(volume.name)\""
                )
            }

            let destination = Self.guestVolumePath(volume.name)
            switch volume.source {
            case .tmpfs(let sizeBytes):
                let options: [String]
                if let sizeBytes {
                    options = ["size=\(sizeBytes)"]
                } else {
                    options = []
                }
                try await createdState.vm.withAgent { agent in
                    try await agent.mount(
                        ContainerizationOCI.Mount(
                            type: "tmpfs",
                            source: "tmpfs",
                            destination: destination,
                            options: options
                        ))
                }
            case .diskImage(let path, let readOnly):
                let attachment = try await createdState.vm.hotplug(
                    .block(
                        format: volume.format,
                        source: path.absolutePath(),
                        destination: destination,
                        options: readOnly ? ["ro"] : []
                    ),
                    id: "pod-volume-\(volume.name)"
                )
                do {
                    try await createdState.vm.withAgent { agent in
                        try await agent.mount(
                            ContainerizationOCI.Mount(
                                type: volume.format,
                                source: attachment.source,
                                destination: destination,
                                options: attachment.options
                            ))
                    }
                } catch {
                    try? await createdState.vm.releaseHotplug(id: "pod-volume-\(volume.name)")
                    throw error
                }
            case .nbd, .virtiofs:
                throw ContainerizationError(
                    .unsupported,
                    message: "attaching nbd and virtiofs pod volumes at runtime is not supported"
                )
            }
            state.attachedVolumes.append(volume)
        }
    }

    /// Stop the pod's VM and all containers.
    ///
    /// Stopping a pod with nothing running (already stopped, or never
    /// created) is a no-op. A pod in the errored state throws its error.
    public func stop() async throws {
        try await self.state.withLock { state in
            if case .initialized = state.phase {
                return
            }
            // Teardown needs the guest running.
            if case .paused(let pausedState) = state.phase {
                do {
                    try await pausedState.vm.resume()
                } catch {
                    await state.closeIdleAgent()
                    try? await pausedState.vm.stop()
                    state.phase.setErrored(error: error)
                    throw error
                }
                state.phase = .created(pausedState)
            }
            let createdState = try state.phase.createdState("stop")
            await state.closeIdleAgent()

            do {
                // Stop all containers
                let containerIDs = Array(state.containers.keys)

                for containerID in containerIDs {
                    guard var container = state.containers[containerID], container.state != .stopped else {
                        continue
                    }
                    if createdState.vm.state != .stopped {
                        if let process = container.process, container.state == .started {
                            try? await process.kill(.kill)
                            _ = try? await process.wait(timeoutInSeconds: 3)
                        }
                        if container.rootfsMounted || !container.sockets.isEmpty {
                            // The VM takes the devices with it.
                            try? await Self.unmountContainer(
                                containerID, sockets: &container.sockets, rootfsMounted: &container.rootfsMounted, in: createdState)
                        }
                    }
                    try? await container.process?.delete()
                    container.process = nil
                    container.processStage = .running
                    container.state = .stopped
                    container.rootfsMounted = false
                    state.containers[containerID] = container
                }

                try await createdState.relayManager.stopAll()

                // Unmount pod-level volumes.
                let podVolumes = self.config.volumes + state.attachedVolumes
                if createdState.vm.state != .stopped && !podVolumes.isEmpty {
                    try? await createdState.vm.withAgent { agent in
                        for volume in podVolumes {
                            try? await agent.umount(
                                path: Self.guestVolumePath(volume.name),
                                flags: 0
                            )
                        }
                    }
                }

                try await createdState.vm.stop()
                state.bootDevices = [:]
                state.phase = .initialized
            } catch {
                try? await createdState.vm.stop()
                state.phase.setErrored(error: error)
                throw error
            }
        }
    }

    /// Send a signal to a container.
    public func killContainer(_ containerID: String, signal: Signal) async throws {
        try await self.state.withLock { state in
            try state.phase.checkNotPaused("killContainer")
            guard let container = state.containers[containerID], let process = container.process else {
                throw ContainerizationError(
                    .notFound,
                    message: "container \(containerID) not found or not started"
                )
            }
            try await process.kill(signal)
        }
    }

    /// Wait for a container to exit. Returns the exit code.
    @discardableResult
    public func waitContainer(_ containerID: String, timeoutInSeconds: Int64? = nil) async throws -> ExitStatus {
        let process = try await self.state.withLock { state in
            try state.phase.checkNotPaused("waitContainer")
            guard let container = state.containers[containerID], let process = container.process else {
                throw ContainerizationError(
                    .notFound,
                    message: "container \(containerID) not found or not started"
                )
            }
            return process
        }
        return try await process.wait(timeoutInSeconds: timeoutInSeconds)
    }

    /// Resize a container's terminal (if one was requested).
    public func resizeContainer(_ containerID: String, to: Terminal.Size) async throws {
        try await self.state.withLock { state in
            try state.phase.checkNotPaused("resizeContainer")
            guard let container = state.containers[containerID], let process = container.process else {
                throw ContainerizationError(
                    .notFound,
                    message: "container \(containerID) not found or not started"
                )
            }
            try await process.resize(to: to)
        }
    }

    /// Execute a new process in a container.
    public func execInContainer(
        _ containerID: String,
        processID: String,
        configuration: @Sendable @escaping (inout LinuxProcessConfiguration) throws -> Void
    ) async throws -> LinuxProcess {
        try await self.state.withLock { state in
            let createdState = try state.phase.createdState("execInContainer")

            guard let container = state.containers[containerID] else {
                throw ContainerizationError(
                    .notFound,
                    message: "container \(containerID) not found in pod"
                )
            }

            guard container.state == .started else {
                throw ContainerizationError(
                    .invalidState,
                    message: "container \(containerID) must be started to exec"
                )
            }

            var spec = try self.generateRuntimeSpec(
                containerID: containerID,
                config: container.config,
                rootfs: container.rootfs,
                seccomp: container.seccomp,
                purpose: .exec
            )
            // Inherit environment variables, working directory, user, capabilities, rlimits from container process.
            // Reset: process arguments, terminal, stdio as these are not supposed to be inherited.
            var config = container.config.process
            config.arguments = []
            config.terminal = false
            config.stdin = nil
            config.stdout = nil
            config.stderr = nil
            try configuration(&config)
            spec.process = config.toOCI()

            let stdio = IOUtil.setup(
                portAllocator: self.hostVsockPorts,
                stdin: config.stdin,
                stdout: config.stdout,
                stderr: config.stderr
            )
            let agent = try await createdState.vm.dialAgent()
            let process = LinuxProcess(
                processID,
                containerID: containerID,
                spec: spec,
                io: stdio,
                portAllocator: self.hostVsockPorts,
                ociRuntimePath: self.config.ociRuntimePath,
                agent: agent,
                vm: createdState.vm,
                logger: self.logger
            )
            return process
        }
    }

    /// List all container IDs in the pod.
    public func listContainers() async -> [String] {
        await self.state.withLock { state in
            Array(state.containers.keys)
        }
    }

    /// Get statistics for containers in the pod. Throws `.timeout` if the guest doesn't answer within `timeout`.
    public func statistics(
        containerIDs: [String]? = nil,
        categories: StatCategory = .all,
        timeout: Duration = .seconds(5)
    ) async throws -> [ContainerStatistics] {
        let (createdState, ids) = try await self.state.withLock { state in
            let createdState = try state.phase.createdState("statistics")
            let ids = containerIDs ?? Array(state.containers.keys)
            return (createdState, ids)
        }

        return try await createdState.vm.containerStatistics(containerIDs: ids, categories: categories, timeout: timeout)
    }

    /// Dial a vsock port in the pod's VM.
    public func dialVsock(port: UInt32) async throws -> FileHandle {
        try await self.state.withLock { state in
            let createdState = try state.phase.createdState("dialVsock")
            return try await createdState.vm.dial(port)
        }
    }

    /// Provides scoped access to the underlying virtual machine instance.
    ///
    /// Most users should prefer the higher level APIs on ``LinuxPod``
    /// directly. This is intended for advanced use cases that need to interact
    /// with the virtual machine outside of the pod abstraction.
    public func withVirtualMachineInstance<T: Sendable>(
        _ fn: @Sendable (any VirtualMachineInstance) async throws -> T
    ) async throws -> T {
        let vm = try await self.state.withLock { state in
            try state.phase.createdState("withVirtualMachineInstance").vm
        }
        return try await fn(vm)
    }

    // Perform filesystem operations in a container.
    public func filesystemOperation(_ containerID: String, operation: FilesystemOperation, path: String) async throws {
        let vm = try await self.state.withLock { state in
            let createdState = try state.phase.createdState("filesystemOperation")

            guard let container = state.containers[containerID] else {
                throw ContainerizationError(
                    .notFound,
                    message: "container \(containerID) not found in pod"
                )
            }
            guard container.state == .started else {
                throw ContainerizationError(
                    .invalidState,
                    message: "container \(containerID) must be started to perform filesystem operations"
                )
            }

            return createdState.vm
        }

        try await vm.withAgent { agent in
            guard let vminitd = agent as? Vminitd else {
                throw ContainerizationError(.unsupported, message: "filesystemOperation requires Vminitd agent")
            }
            try await vminitd.filesystemOperation(operation: operation, path: path, containerID: containerID)
        }
    }

    /// Perform a filesystem operation on the pod volume `volumeName` at its mount point in the guest.
    public func filesystemOperation(volume volumeName: String, operation: FilesystemOperation) async throws {
        let vm = try await self.state.withLock { state in
            let createdState = try state.phase.createdState("filesystemOperation")
            var volume = self.config.volumes.first { $0.name == volumeName }
            if volume == nil {
                volume = state.attachedVolumes.first { $0.name == volumeName }
            }
            guard let volume else {
                throw ContainerizationError(
                    .notFound,
                    message: "pod volume \"\(volumeName)\" not found"
                )
            }

            switch volume.source {
            case .diskImage, .nbd:
                break
            case .tmpfs, .virtiofs:
                throw ContainerizationError(
                    .unsupported,
                    message: "filesystem operations are not supported on tmpfs or virtiofs volumes"
                )
            }
            return createdState.vm
        }

        try await vm.withAgent { agent in
            guard let vminitd = agent as? Vminitd else {
                throw ContainerizationError(.unsupported, message: "filesystemOperation requires Vminitd agent")
            }
            try await vminitd.filesystemOperation(operation: operation, path: Self.guestVolumePath(volumeName))
        }
    }

    /// Pause the pod's virtual machine, and with it every container in the pod.
    /// Until ``resume()``, new operations that reach the guest fail, except
    /// ``stop()``, which resumes first. Operations already in flight, such as
    /// copies or waits, stall until then.
    public func pause() async throws {
        try await self.state.withLock { state in
            let createdState = try state.phase.createdState("pause")
            try await createdState.vm.pause()
            state.phase = .paused(createdState)
        }
    }

    /// Resume the pod's virtual machine.
    public func resume() async throws {
        try await self.state.withLock { state in
            guard case .paused(let createdState) = state.phase else {
                throw ContainerizationError(.invalidState, message: "failed to resume: pod is not paused")
            }
            try await createdState.vm.resume()
            state.phase = .created(createdState)
        }
    }

    /// Set a started container's memory limit (its cgroup's `memory.max`;
    /// the kernel rounds it down to a page multiple, other cgroup memory
    /// settings stay). Lowering it below the container's usage makes the
    /// kernel reclaim memory and may OOM-kill the container's processes.
    public func setContainerMemoryLimit(_ containerID: String, bytes: UInt64) async throws {
        try await self.state.withLock { state in
            let vm = try state.startedContainerVM(containerID, "setContainerMemoryLimit")
            try await self.writeCgroupFile("memory.max", of: containerID, value: bytes, vm: vm)
        }
    }

    private func writeCgroupFile(_ name: String, of containerID: String, value: UInt64, vm: any VirtualMachineInstance) async throws {
        let path = "/sys/fs/cgroup\(Self.cgroupsPath(containerID, podID: self.id))/\(name)"
        try await vm.withAgent { agent in
            try await agent.writeFile(path: path, data: Data("\(value)".utf8), flags: .init(), mode: 0)
        }
    }

    /// Ask the kernel to reclaim `bytes` of a started container's memory (its
    /// cgroup's `memory.reclaim`), file cache first. Without swap it can't take
    /// anything else than file cache and kernel caches. Throws if it reclaimed
    /// less than asked. It blocks a thread of the guest agent meanwhile, so
    /// reclaim a lot in steps.
    public func reclaimContainerMemory(_ containerID: String, bytes: UInt64) async throws {
        let vm = try await self.startedContainerVM(containerID, "reclaimContainerMemory")
        // Slow, so without the state lock.
        try await self.writeCgroupFile("memory.reclaim", of: containerID, value: bytes, vm: vm)
    }

    /// Copy a file or directory from the host into a started container.
    public func copyIn(
        _ containerID: String,
        from source: URL,
        to destination: URL,
        mode: UInt32 = 0o644,
        createParents: Bool = true,
        chunkSize: Int = LinuxContainer.defaultCopyChunkSize
    ) async throws {
        let vm = try await self.startedContainerVM(containerID, "copyIn")
        try await GuestCopy.copyIn(
            vm: vm, root: Self.guestRootfsPath(containerID), ports: self.hostVsockPorts, queue: self.copyQueue,
            from: source, to: destination, mode: mode, createParents: createParents, chunkSize: chunkSize)
    }

    /// Copy a file or directory from a started container to the host.
    public func copyOut(
        _ containerID: String,
        from source: URL,
        to destination: URL,
        createParents: Bool = true,
        chunkSize: Int = LinuxContainer.defaultCopyChunkSize
    ) async throws {
        let vm = try await self.startedContainerVM(containerID, "copyOut")
        try await GuestCopy.copyOut(
            vm: vm, root: Self.guestRootfsPath(containerID), ports: self.hostVsockPorts, queue: self.copyQueue,
            from: source, to: destination, createParents: createParents, chunkSize: chunkSize)
    }

    private func startedContainerVM(_ containerID: String, _ operation: String) async throws -> any VirtualMachineInstance {
        try await self.state.withLock { try $0.startedContainerVM(containerID, operation) }
    }

    /// Close a container's standard input to signal no more input is arriving.
    public func closeContainerStdin(_ containerID: String) async throws {
        try await self.state.withLock { state in
            try state.phase.checkNotPaused("closeContainerStdin")
            guard let container = state.containers[containerID], let process = container.process else {
                throw ContainerizationError(
                    .notFound,
                    message: "container \(containerID) not found or not started"
                )
            }
            try await process.closeStdin()
        }
    }

    /// Relay a unix socket for a container.
    public func relayUnixSocket(_ containerID: String, socket: UnixSocketConfiguration) async throws {
        try await self.state.withLock { state in
            let createdState = try state.phase.createdState("relayUnixSocket")

            guard var container = state.containers[containerID] else {
                throw ContainerizationError(
                    .notFound,
                    message: "container \(containerID) not found in pod"
                )
            }
            // A stopped container's relays would outlive it.
            guard container.state == .created || container.state == .started else {
                throw ContainerizationError(
                    .invalidState,
                    message: "container \(containerID) must be created or started to relay a socket"
                )
            }

            try await createdState.vm.withAgent { agent in
                try await self.relayUnixSocket(
                    socket: socket,
                    containerID: containerID,
                    relayManager: createdState.relayManager,
                    agent: agent
                )
            }
            container.sockets.append(socket)
            state.containers[containerID] = container
        }
    }

    private func relayUnixSocket(
        socket: UnixSocketConfiguration,
        containerID: String,
        relayManager: UnixSocketRelayManager,
        agent: any VirtualMachineAgent
    ) async throws {
        guard let relayAgent = agent as? SocketRelayAgent else {
            throw ContainerizationError(
                .unsupported,
                message: "VirtualMachineAgent does not support relaySocket surface"
            )
        }

        var socket = socket

        // Adjust paths to be relative to the container's rootfs
        let rootInGuest = URL(filePath: Self.guestRootfsPath(containerID))

        let port: UInt32
        if socket.direction == .into {
            // Held for the lifetime of the relay: the relay manager releases it.
            port = self.hostVsockPorts.allocate()
            socket.destination = URL(filePath: Self.guestSocketStagingPath(socket.id))
        } else {
            port = self.guestVsockPorts.wrappingAdd(1, ordering: .relaxed).oldValue
            socket.source = rootInGuest.appending(path: socket.source.path)
        }

        try await relayManager.start(port: port, socket: socket)
        do {
            try await relayAgent.relaySocket(port: port, configuration: socket)
        } catch {
            // The guest may have started its side before the call failed: the port goes back only once
            // that is known gone.
            let gone = (try? await Self.stopGuestRelay(socket, agent: relayAgent)) != nil
            try? await relayManager.stop(socket: socket, releasingPort: gone)
            throw error
        }
    }
}
