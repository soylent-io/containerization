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
import Testing

@testable import Containerization

struct MemoryBalloonStatisticsTests {
    private func statistics(guest: ContainerStatistics.MemoryBalloonStatistics?, target: UInt64?, categories: StatCategory = .all) async throws
        -> ContainerStatistics.MemoryBalloonStatistics?
    {
        let vm = BalloonVirtualMachineInstance(guest: guest, target: target)
        return try await vm.containerStatistics(containerIDs: ["c"], categories: categories, timeout: .seconds(5)).first?.memoryBalloon
    }

    @Test func addsTargetToGuestSize() async throws {
        #expect(try await statistics(guest: .init(sizeBytes: 100), target: 200) == .init(targetBytes: 200, sizeBytes: 100))
    }

    @Test func addsTargetWithoutGuestSize() async throws {
        #expect(try await statistics(guest: nil, target: 200) == .init(targetBytes: 200))
    }

    @Test func keepsGuestSizeWithoutTarget() async throws {
        #expect(try await statistics(guest: .init(sizeBytes: 100), target: nil) == .init(sizeBytes: 100))
        #expect(try await statistics(guest: nil, target: nil) == nil)
    }

    @Test func skipsTargetWhenNotRequested() async throws {
        #expect(try await statistics(guest: nil, target: 200, categories: .memory) == nil)
    }

    @Test func keepsGuestMemoryWithTarget() async throws {
        let guest = ContainerStatistics.MemoryBalloonStatistics(sizeBytes: 100, memAvailableBytes: 300, memTotalBytes: 400)
        #expect(
            try await statistics(guest: guest, target: 200)
                == .init(targetBytes: 200, sizeBytes: 100, memAvailableBytes: 300, memTotalBytes: 400))
    }

    @Test func readsGuestMemoryFromProto() {
        let proto = Com_Apple_Containerization_Sandbox_V3_MemoryBalloonStats.with {
            $0.sizeBytes = 1
            $0.memAvailableBytes = 2
            $0.memTotalBytes = 3
        }
        #expect(ContainerStatistics.MemoryBalloonStatistics(proto) == .init(sizeBytes: 1, memAvailableBytes: 2, memTotalBytes: 3))
    }

    @Test func olderGuestReportsNoMemory() {
        let proto = Com_Apple_Containerization_Sandbox_V3_MemoryBalloonStats.with { $0.sizeBytes = 1 }
        #expect(ContainerStatistics.MemoryBalloonStatistics(proto) == .init(sizeBytes: 1))
    }

    @Test func timesOutWhenGuestHangs() async throws {
        let vm = BalloonVirtualMachineInstance(guest: nil, target: nil, hang: true)
        let start = ContinuousClock.now
        await #expect {
            try await vm.containerStatistics(containerIDs: ["c"], categories: .all, timeout: .milliseconds(100))
        } throws: { error in
            (error as? ContainerizationError)?.code == .timeout
        }
        #expect(ContinuousClock.now - start < .seconds(60))
    }

    @Test func balloonCategoryIsRequested() {
        #expect(StatCategory.all.contains(.memoryBalloon))
        #expect(StatCategory.memoryBalloon.toProtoCategories() == [.memoryBalloon])
    }
}

private final class BalloonVirtualMachineInstance: VirtualMachineInstance {
    typealias Agent = BalloonVirtualMachineAgent

    let guest: ContainerStatistics.MemoryBalloonStatistics?
    let target: UInt64?
    let hang: Bool

    init(guest: ContainerStatistics.MemoryBalloonStatistics?, target: UInt64?, hang: Bool = false) {
        self.guest = guest
        self.target = target
        self.hang = hang
    }

    var state: VirtualMachineInstanceState { .running }
    var mounts: [String: [AttachedFilesystem]] { [:] }

    func memoryBalloonTarget() async -> UInt64? { target }
    func dialAgent() async throws -> BalloonVirtualMachineAgent { BalloonVirtualMachineAgent(guest: guest, hang: hang) }
    func dial(_ port: UInt32) async throws -> FileHandle {
        throw ContainerizationError(.unsupported, message: "dial")
    }
    func listen(_ port: UInt32) throws -> VsockListener {
        throw ContainerizationError(.unsupported, message: "listen")
    }
    func start() async throws {}
    func stop() async throws {}
}

/// Reports `guest` as the balloon, as vminitd does when the memory balloon category is requested.
/// With `hang`, doesn't answer for five minutes and ignores cancellation, like a starved guest.
private final class BalloonVirtualMachineAgent: VirtualMachineAgent {
    let guest: ContainerStatistics.MemoryBalloonStatistics?
    let hang: Bool

    init(guest: ContainerStatistics.MemoryBalloonStatistics?, hang: Bool) {
        self.guest = guest
        self.hang = hang
    }

    func containerStatistics(containerIDs: [String], categories: StatCategory) async throws -> [ContainerStatistics] {
        if hang {
            await withCheckedContinuation { continuation in
                DispatchQueue.global().asyncAfter(deadline: .now() + 300) { continuation.resume() }
            }
        }
        return containerIDs.map { ContainerStatistics(id: $0, memoryBalloon: categories.contains(.memoryBalloon) ? guest : nil) }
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
    func close() async throws {}
    func standardSetup() async throws {}
    func filesystemOperation(operation: FilesystemOperation, path: String, containerID: String?) async throws {}
    func getenv(key: String) async throws -> String { "" }
    func setenv(key: String, value: String) async throws {}
    func mount(_ mount: ContainerizationOCI.Mount) async throws {}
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
    func configureDNS(config: DNS, location: String) async throws {}
}
