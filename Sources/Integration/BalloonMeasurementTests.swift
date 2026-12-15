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
            let buffer = BufferWriter()
            let exec = try await pod.execInContainer("c1", processID: UUID().uuidString) { config in
                config.arguments = ["/bin/sh", "-c", cmd]
                config.stdout = buffer
                config.stderr = buffer
            }
            try await exec.start()
            let status = try await exec.wait()
            try await exec.delete()
            let output = String(decoding: buffer.data, as: UTF8.self)
            guard status.exitCode == 0 else {
                throw IntegrationError.assert(msg: "'\(cmd)' exited \(status.exitCode): \(output)")
            }
            return output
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
}

extension String {
    fileprivate var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
#endif
