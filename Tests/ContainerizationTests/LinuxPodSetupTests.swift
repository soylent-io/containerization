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

import ContainerizationError
import ContainerizationExtras
import ContainerizationOCI
import Foundation
import Synchronization
import Testing

@testable import Containerization

struct LinuxPodSetupTests {
    private let rootfs = Containerization.Mount.block(format: "ext4", source: "/nonexistent/rootfs.ext4", destination: "/")

    private func makePod(_ vm: SetupVirtualMachine) throws -> LinuxPod {
        try LinuxPod("pod", vmm: SetupVirtualMachineManager(vm: vm)) { config in
            config.dns = DNS(nameservers: ["192.0.2.1"])
        }
    }

    @Test func startReusesSetupConnection() async throws {
        let vm = SetupVirtualMachine()
        let pod = try makePod(vm)
        try await pod.addContainer("a", rootfs: rootfs) { _ in }
        try await pod.addContainer("b", rootfs: rootfs) { _ in }
        try await pod.create()
        #expect(vm.counts == .init(dialed: 1, closed: 0))
        try await pod.startContainer("a")
        #expect(vm.counts.dialed == 1)
        // The first start took the connection for its process.
        try await pod.startContainer("b")
        #expect(vm.counts.dialed == 2)
    }

    @Test func addContainerReusesConnection() async throws {
        let vm = SetupVirtualMachine()
        let pod = try makePod(vm)
        try await pod.create()
        try await pod.addContainer("a", rootfs: rootfs) { _ in }
        try await pod.startContainer("a")
        #expect(vm.counts == .init(dialed: 1, closed: 0))
        try await pod.addContainer("b", rootfs: rootfs) { _ in }
        try await pod.startContainer("b")
        #expect(vm.counts == .init(dialed: 2, closed: 0))
    }

    @Test func stopClosesSetupConnection() async throws {
        let vm = SetupVirtualMachine()
        let pod = try makePod(vm)
        try await pod.create()
        try await pod.stop()
        #expect(vm.counts == .init(dialed: 1, closed: 1))
    }

    @Test func failedSetupFinishesEveryStepAndCloses() async throws {
        let vm = SetupVirtualMachine(failingDNS: true)
        let pod = try makePod(vm)
        try await pod.addContainer("a", rootfs: rootfs) { _ in }
        await #expect {
            try await pod.create()
        } throws: { error in
            (error as? ContainerizationError)?.message == SetupVirtualMachine.dnsError.message
        }
        #expect(vm.mounted)
        #expect(vm.counts == .init(dialed: 1, closed: 1))
    }
}

private struct SetupVirtualMachineManager: VirtualMachineManager {
    let vm: SetupVirtualMachine

    func create(config: some VMCreationConfig) async throws -> any VirtualMachineInstance {
        vm.attach(config.configuration.mountsByID)
        return vm
    }
}

/// Counts agent connections. With `failingDNS`, configuring DNS fails at once, while mounts take a while.
private final class SetupVirtualMachine: VirtualMachineInstance {
    struct Counts: Equatable {
        var dialed = 0
        var closed = 0
    }

    static let dnsError = ContainerizationError(.internalError, message: "dns")

    let failingDNS: Bool
    private let state_ = Mutex((counts: Counts(), mounts: [String: [AttachedFilesystem]](), mounted: false))

    init(failingDNS: Bool = false) {
        self.failingDNS = failingDNS
    }

    var counts: Counts { state_.withLock { $0.counts } }
    var mounted: Bool { state_.withLock { $0.mounted } }
    func didClose() { state_.withLock { $0.counts.closed += 1 } }
    func didMount() { state_.withLock { $0.mounted = true } }

    func attach(_ mountsByID: [String: [Containerization.Mount]]) {
        state_.withLock { $0.mounts = mountsByID.mapValues { $0.map(Self.attached) } }
    }

    private static func attached(_ mount: Containerization.Mount) -> AttachedFilesystem {
        AttachedFilesystem(type: mount.type, source: mount.source, destination: mount.destination, options: mount.options)
    }

    var state: VirtualMachineInstanceState { .running }
    var mounts: [String: [AttachedFilesystem]] { state_.withLock { $0.mounts } }
    var supportsHotplug: Bool { true }

    func hotplug(_ block: Containerization.Mount, id: String) async throws -> AttachedFilesystem { Self.attached(block) }
    func dialAgent() async throws -> SetupAgent {
        state_.withLock { $0.counts.dialed += 1 }
        return SetupAgent(vm: self)
    }
    func dial(_ port: UInt32) async throws -> FileHandle {
        throw ContainerizationError(.unsupported, message: "dial")
    }
    func listen(_ port: UInt32) throws -> VsockListener {
        throw ContainerizationError(.unsupported, message: "listen")
    }
    func start() async throws {}
    func stop() async throws {}
}

private struct SetupAgent: VirtualMachineAgent {
    let vm: SetupVirtualMachine

    func close() async throws { vm.didClose() }
    func mount(_ mount: ContainerizationOCI.Mount) async throws {
        if vm.failingDNS {
            try await Task.sleep(for: .milliseconds(100))
        }
        vm.didMount()
    }
    func configureDNS(config: DNS, location: String) async throws {
        if vm.failingDNS {
            throw SetupVirtualMachine.dnsError
        }
    }

    func createProcess(
        id: String,
        containerID: String?,
        stdinPort: UInt32?,
        stdoutPort: UInt32?,
        stderrPort: UInt32?,
        ociRuntimePath: String?,
        configuration: ContainerizationOCI.Spec,
        options: Data?
    ) async throws {}
    func startProcess(id: String, containerID: String?) async throws -> Int32 { 1 }
    func deleteProcess(id: String, containerID: String?) async throws {}
    func standardSetup() async throws {}
    func filesystemOperation(operation: FilesystemOperation, path: String, containerID: String?) async throws {}
    func getenv(key: String) async throws -> String { "" }
    func setenv(key: String, value: String) async throws {}
    func umount(path: String, flags: Int32) async throws {}
    func mkdir(path: String, all: Bool, perms: UInt32) async throws {}
    @discardableResult
    func kill(pid: Int32, signal: Int32) async throws -> Int32 { 0 }
    func signalProcess(id: String, containerID: String?, signal: Int32) async throws {}
    func resizeProcess(id: String, containerID: String?, columns: UInt32, rows: UInt32) async throws {}
    func waitProcess(id: String, containerID: String?, timeoutInSeconds: Int64?) async throws -> Containerization.ExitStatus {
        Containerization.ExitStatus(exitCode: 0)
    }
    func up(name: String, mtu: UInt32?) async throws {}
    func down(name: String) async throws {}
    func addressAdd(name: String, address: InterfaceAddress) async throws {}
    func routeAddLink(name: String, route: LinkRoute) async throws {}
    func routeAddDefault(name: String, route: DefaultRoute) async throws {}
}
