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

import Containerization
import Foundation

#if os(macOS)
extension IntegrationSuite {
    /// Measures whether inflating the memory balloon returns memory to the host.
    /// Prints the VM process footprint and the guest's MemFree at each step and
    /// asserts nothing about the footprint, which depends on Virtualization.framework.
    ///
    /// Opt-in: set `CZ_BALLOON_MEASURE=1`. `CZ_BALLOON_PRESSURE=1` also applies host
    /// memory pressure with `memory_pressure` after the inflate; it can grow swap by
    /// several GiB.
    func testBalloonMeasurement() async throws {
        let env = ProcessInfo.processInfo.environment
        guard env["CZ_BALLOON_MEASURE"] == "1" else {
            throw SkipTest(reason: "set CZ_BALLOON_MEASURE=1 to run")
        }
        let id = "test-balloon-measurement"
        let bs = try await bootstrap(id)
        let pod = try LinuxPod(id, vmm: bs.vmm, vm: VMResources(cpus: 2, memoryInBytes: 1024.mib())) { config in
            config.bootLog = bs.bootLog
        }
        try await pod.addContainer("c1", rootfs: bs.rootfs) { config in
            config.process.arguments = ["/bin/sleep", "1000"]
        }
        try await pod.create()
        try await pod.startContainer("c1")

        func guest(_ cmd: String) async throws -> String {
            try await runInGuest(pod, cmd)
        }
        func report(_ step: String) async throws {
            let probe = Process()
            probe.executableURL = URL(filePath: "/bin/sh")
            probe.arguments = [
                "-c",
                "footprint -p $(pgrep -n -f com.apple.Virtualization.VirtualMachine) | awk '/Footprint:/ {print $5, $6; exit}'",
            ]
            let pipe = Pipe()
            probe.standardOutput = pipe
            try probe.run()
            probe.waitUntilExit()
            let footprint = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            let memFree = try await guest("awk '/MemFree/ {print int($2 / 1024) \" MiB\"}' /proc/meminfo")
            print("balloon \(step): host footprint \(footprint.trimmed), guest MemFree \(memFree.trimmed)")
        }
        func setTarget(_ mib: UInt64) async throws {
            try await pod.withVirtualMachineInstance { vm in
                guard let vm = vm as? VZVirtualMachineInstance else {
                    throw SkipTest(reason: "the VM has no memory balloon")
                }
                try await vm.setTargetVirtualMachineMemory(size: mib.mib())
            }
        }
        let touch = "dd if=/dev/zero of=/dev/null bs=600M count=1 2>/dev/null"

        try await report("booted")
        _ = try await guest(touch)
        try await report("600 MiB used and freed")
        try await setTarget(300)
        for seconds in [5, 30] {
            try await Task.sleep(for: .seconds(seconds == 5 ? 5 : 25))
            try await report("target 300 MiB +\(seconds)s")
        }
        if env["CZ_BALLOON_PRESSURE"] == "1" {
            let pressure = Process()
            pressure.executableURL = URL(filePath: "/usr/bin/memory_pressure")
            pressure.arguments = ["-p", "10", "-y", "15", "-Q"]
            try pressure.run()
            pressure.waitUntilExit()
            try await report("after host memory pressure")
        }
        try await setTarget(1024)
        try await Task.sleep(for: .seconds(5))
        try await report("deflated")
        _ = try await guest(touch)
        try await report("600 MiB used again")

        try await pod.killContainer("c1", signal: .kill)
        try await pod.waitContainer("c1")
        try await pod.stop()
    }

    /// Two VMs report free pages at once while their workloads check file contents. The second has memory
    /// above 4 GiB. Skipped where free page reporting isn't available:
    /// build with `VZ_ENTITLEMENTS=signing/vz-private.entitlements`.
    func testFreePageReporting() async throws {
        do {
            try VZFreePageReporting.checkAvailability()
        } catch {
            throw SkipTest(reason: "\(error)")
        }
        try await withThrowingTaskGroup(of: Void.self) { group in
            for mib: UInt64 in [1024, 4096] {
                group.addTask { try await self.reportFreePages(mib: mib) }
            }
            try await group.waitForAll()
        }
    }

    /// Runs a shell script in container `c1`, returns its output and throws if it fails.
    @discardableResult
    private func runInGuest(_ pod: LinuxPod, _ script: String) async throws -> String {
        let buffer = BufferWriter()
        let exec = try await pod.execInContainer("c1", processID: UUID().uuidString) { config in
            config.arguments = ["/bin/sh", "-c", script]
            config.stdout = buffer
            config.stderr = buffer
        }
        try await exec.start()
        let status = try await exec.wait()
        try await exec.delete()
        let output = String(decoding: buffer.data, as: UTF8.self)
        guard status.exitCode == 0 else {
            throw IntegrationError.assert(msg: "\(pod.id): '\(script)' exited \(status.exitCode): \(output)")
        }
        return output
    }

    private func reportFreePages(mib: UInt64) async throws {
        let memory: UInt64 = mib.mib()
        let id = "test-free-page-reporting-\(mib)"
        let bs = try await bootstrap(id)
        let reporting = VZFreePageReporting(order: 0)
        let pod = try LinuxPod(id, vmm: bs.vmm, vm: VMResources(cpus: 4, memoryInBytes: memory)) { config in
            config.bootLog = bs.bootLog
            config.extensions.append(reporting)
        }
        try await pod.addContainer("c1", rootfs: bs.rootfs) { config in
            config.memoryInBytes = memory
            config.process.arguments = ["/bin/sleep", "1000"]
            config.mounts.append(.any(type: "tmpfs", source: "tmpfs", destination: "/work", options: ["size=90%"]))
        }
        do {
            try await pod.create()
            try await pod.startContainer("c1")
            // Fill most of the RAM, free it, and give the guest time to report it.
            try await runInGuest(pod, "set -e; dd if=/dev/zero of=/work/fill bs=1M count=\(mib * 3 / 4) 2>/dev/null; rm /work/fill")
            let expected = memory / 2
            for _ in 0..<60 where reporting.statistics.freedBytes < expected && reporting.statistics.stopReason == nil {
                try await Task.sleep(for: .seconds(1))
            }
            let filled = reporting.statistics
            guard filled.stopReason == nil, filled.freedBytes >= expected else {
                throw IntegrationError.assert(msg: "\(id): expected \(expected) bytes freed, got \(filled)")
            }
            // Reuse reported pages, and free more, while others are being reported.
            try await runInGuest(
                pod,
                """
                set -e
                worker() {
                    for round in $(seq 1 15); do
                        dd if=/dev/urandom of=/work/a$1 bs=1M count=$((20 + round)) 2>/dev/null
                        cp /work/a$1 /work/b$1; sleep 1
                        cmp /work/a$1 /work/b$1; rm /work/a$1
                        cp /work/b$1 /work/c$1; cmp /work/b$1 /work/c$1; rm /work/b$1 /work/c$1
                    done
                }
                worker 1 & one=$!; worker 2 & two=$!; worker 3 & three=$!
                wait $one; wait $two; wait $three
                """)
            let worked = reporting.statistics
            print("\(id): \(worked)")
            guard worked.stopReason == nil, worked.freedBytes > filled.freedBytes else {
                throw IntegrationError.assert(msg: "\(id): reporting stalled: \(worked)")
            }
            try await pod.killContainer("c1", signal: .kill)
            try await pod.waitContainer("c1")
            try await pod.stop()

            // Reports again in the pod's next VM.
            try await pod.create()
            for _ in 0..<60 where reporting.statistics.reports == 0 && reporting.statistics.stopReason == nil {
                try await Task.sleep(for: .seconds(1))
            }
            let recreated = reporting.statistics
            guard recreated.stopReason == nil, recreated.reports > 0, recreated.freedBytes < worked.freedBytes else {
                throw IntegrationError.assert(msg: "\(id): recreated pod: \(recreated)")
            }
            try await pod.stop()
        } catch {
            try? await pod.stop()
            throw error
        }
    }
}

extension String {
    fileprivate var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
#endif
