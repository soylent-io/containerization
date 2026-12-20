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

struct StatisticsTimeoutTests {
    @Test func returnsTheGuestsStatistics() async throws {
        let vm = FakeVirtualMachineInstance(hang: false)
        let stats = try await containerStatistics(categories: .all, timeout: .seconds(60)) { (vm, ["c"]) }
        #expect(stats.map(\.id) == ["c"])
    }

    @Test func timesOutWhenGuestHangs() async throws {
        let vm = FakeVirtualMachineInstance(hang: true)
        let start = ContinuousClock.now
        await #expect {
            try await containerStatistics(categories: .all, timeout: .milliseconds(100)) { (vm, ["c"]) }
        } throws: { error in
            (error as? ContainerizationError)?.code == .timeout
        }
        // Well below the five minutes the guest hangs, also on a busy machine.
        #expect(ContinuousClock.now - start < .seconds(200))
    }

    @Test func timesOutWhileWaitingForALock() async throws {
        let vm = FakeVirtualMachineInstance(hang: false)
        let lock = AsyncLock()
        let (released, release) = AsyncStream<Void>.makeStream()
        let (held, hold) = AsyncStream<Void>.makeStream()
        let holder = Task {
            await lock.withLock { _ in
                hold.finish()
                for await _ in released {}
            }
        }
        for await _ in held {}
        await #expect {
            try await containerStatistics(categories: .all, timeout: .milliseconds(100)) {
                await lock.withLock { _ in (vm, ["c"]) }
            }
        } throws: { error in
            (error as? ContainerizationError)?.code == .timeout
        }
        release.finish()
        await holder.value
    }
}

private final class FakeVirtualMachineInstance: VirtualMachineInstance {
    typealias Agent = FakeVirtualMachineAgent

    let hang: Bool

    init(hang: Bool) {
        self.hang = hang
    }

    var state: VirtualMachineInstanceState { .running }
    var mounts: [String: [AttachedFilesystem]] { [:] }

    func dialAgent() async throws -> FakeVirtualMachineAgent { FakeVirtualMachineAgent(hang: hang) }
    func dial(_ port: UInt32) async throws -> FileHandle {
        throw ContainerizationError(.unsupported, message: "dial")
    }
    func listen(_ port: UInt32) throws -> VsockListener {
        throw ContainerizationError(.unsupported, message: "listen")
    }
    func start() async throws {}
    func stop() async throws {}
}

/// With `hang`, doesn't answer for five minutes and ignores cancellation, like a starved guest.
private final class FakeVirtualMachineAgent: VirtualMachineAgent {
    let hang: Bool

    init(hang: Bool) {
        self.hang = hang
    }

    func containerStatistics(containerIDs: [String], categories: StatCategory) async throws -> [ContainerStatistics] {
        if hang {
            await withCheckedContinuation { continuation in
                DispatchQueue.global().asyncAfter(deadline: .now() + 300) { continuation.resume() }
            }
        }
        return containerIDs.map { ContainerStatistics(id: $0) }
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
