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
import Foundation
import Logging

package actor UnixSocketRelayManager {
    private let vm: any VirtualMachineInstance
    private var relays: [String: UnixSocketRelay]
    /// Where the host ports of `.into` relays come from and go back to when they stop, if anywhere.
    private let hostPorts: VsockPortAllocator?
    private var heldPorts: [String: UInt32]
    private let log: Logger?

    init(vm: any VirtualMachineInstance, hostPorts: VsockPortAllocator? = nil, log: Logger? = nil) {
        self.vm = vm
        self.relays = [:]
        self.hostPorts = hostPorts
        self.heldPorts = [:]
        self.log = log
    }
}

extension UnixSocketRelayManager {
    /// Starts a relay for `socket` on `port`. An `.into` relay's port, taken from `hostPorts`,
    /// goes back when the relay fails to start or stops cleanly; callers stop the guest side first.
    func start(port: UInt32, socket: UnixSocketConfiguration) async throws {
        let ownsPort = hostPorts != nil && socket.direction == .into
        guard relays[socket.id] == nil else {
            if ownsPort {
                hostPorts?.release(port)
            }
            throw ContainerizationError(
                .invalidState,
                message: "socket relay \(socket.id) already started"
            )
        }

        do {
            let relay = try UnixSocketRelay(
                port: port,
                socket: socket,
                vm: vm,
                log: log
            )
            relays[socket.id] = relay
            if ownsPort {
                heldPorts[socket.id] = port
            }
            try await relay.start()
        } catch {
            relays.removeValue(forKey: socket.id)
            heldPorts.removeValue(forKey: socket.id)
            if ownsPort {
                hostPorts?.release(port)
            }
            throw error
        }
    }

    /// Stops the relay of `socket`. Its port stays reserved if the relay fails to stop, or unless `releasingPort`.
    func stop(socket: UnixSocketConfiguration, releasingPort: Bool = true) async throws {
        guard let storedRelay = relays.removeValue(forKey: socket.id) else {
            throw ContainerizationError(
                .notFound,
                message: "failed to stop socket relay"
            )
        }
        try storedRelay.stop()
        if releasingPort {
            releasePort(of: socket.id)
        } else {
            heldPorts.removeValue(forKey: socket.id)
        }
    }

    func stopAll() async throws {
        var firstError: Error?
        for (id, relay) in relays {
            do {
                try relay.stop()
                releasePort(of: id)
            } catch {
                firstError = firstError ?? error
            }
        }
        relays.removeAll()
        if let firstError {
            throw firstError
        }
    }

    private func releasePort(of socketID: String) {
        if let port = heldPorts.removeValue(forKey: socketID) {
            hostPorts?.release(port)
        }
    }
}
