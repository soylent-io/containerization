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

// Needs the macOS 27 SDK: its Virtualization is version 308, and macOS 26.5's is 259.
#if os(macOS) && arch(arm64) && canImport(Virtualization, _version: 300)
import ContainerizationError
import ContainerizationExtras
import ContainerizationOS
import Foundation
import Logging
import Synchronization
@preconcurrency import Virtualization

/// Lets the guest return memory it doesn't use to macOS on its own, without a balloon target. Append an
/// instance to the `extensions` of a pod or VM before boot, one for each.
///
/// It adds a virtio balloon that only offers `VIRTIO_BALLOON_F_REPORTING`: Linux then reports free memory a few
/// seconds after it's freed, and takes it back by writing to it. macOS reclaims reported memory when it needs
/// some, so without memory pressure the VM's footprint stays. File cache isn't free memory, so the guest has to
/// drop it first.
///
/// If the guest's balloon driver turns out not to support it, `statistics.stopReason` tells why, and the VM
/// keeps its memory.
@available(macOS 27.0, *)
public final class VZFreePageReporting: VZInstanceExtension {
    public struct Statistics: Sendable, Equatable {
        public var reports: UInt64 = 0
        public var freedBytes: UInt64 = 0
        /// Why reporting stopped, if it did.
        public var stopReason: String?
    }

    private let order: Int
    private let logger: Logger?
    private let device = Mutex<ReportingBalloon?>(nil)

    /// - Parameter order: The smallest free block the guest reports is `4 KiB << order`. A smaller block returns
    ///   more of a fragmented guest's memory, for more reports. At least 2, since a host page is 16 KiB.
    public init(order: Int = 9, logger: Logger? = nil) {
        self.order = max(order, 2)
        self.logger = logger
    }

    /// Of the VM configured last.
    public var statistics: Statistics {
        device.withLock { $0?.statistics } ?? .init()
    }

    public func configureVZ(
        _ config: inout VZVirtualMachineConfiguration,
        allocator: any AddressAllocator<Character>,
        storageDeviceCount: Int,
        mountsByID: [String: [Mount]]
    ) throws {
        guard let loader = config.bootLoader as? VZLinuxBootLoader else {
            throw ContainerizationError(.unsupported, message: "free page reporting needs a Linux boot loader")
        }
        guard config.memoryBalloonDevices.isEmpty else {
            throw ContainerizationError(.invalidState, message: "free page reporting can't be combined with another memory balloon")
        }
        // A new one each time: a pod can be created again after it stopped.
        let balloon = ReportingBalloon(memorySize: config.memorySize, logger: logger)
        config.customVirtioDevices.append(balloon.configuration())
        device.withLock { $0 = balloon }
        // First, since arguments after "--" go to init.
        loader.commandLine = "page_reporting.page_reporting_order=\(order) " + loader.commandLine
    }
}

/// The device behind `VZFreePageReporting`. Virtualization calls it on `queue`.
@available(macOS 27.0, *)
private final class ReportingBalloon: NSObject, VZCustomVirtioDeviceConfigurationDelegate, VZCustomVirtioDeviceDelegate, @unchecked Sendable {
    private static let deviceID: UInt16 = 5
    private static let reportingFeature: UInt32 = 1 << 5
    /// `VIRTIO_F_RING_PACKED`, bit 34.
    private static let packedRingFeature: UInt32 = 1 << 2
    private static let reportingQueue: UInt16 = 2

    private let queue = DispatchQueue(label: "com.apple.containerization.free-page-reporting")
    private let memorySize: UInt64
    private let logger: Logger?
    private let stats = Mutex(VZFreePageReporting.Statistics())
    // Used on `queue` only.
    private var ram: GuestRAM?
    private var locator: ReportedPagesLocator?

    init(memorySize: UInt64, logger: Logger?) {
        self.memorySize = memorySize
        self.logger = logger
    }

    var statistics: VZFreePageReporting.Statistics {
        stats.withLock { $0 }
    }

    func configuration() -> VZCustomVirtioDeviceConfiguration {
        let device = VZCustomVirtioDeviceConfiguration()
        device.deviceID = Self.deviceID
        device.pciClassID = 0xff
        device.virtioQueueCount = 3  // inflate, deflate, reporting
        device.optionalFeatures.subset0 = Self.reportingFeature
        device.supportsSaveRestore = false
        // The number of pages to inflate and the number inflated, 4 bytes each, then unused fields.
        device.deviceSpecificConfiguration = VZVirtioDeviceSpecificConfiguration(configurationData: Data(count: 16))
        device.provider = VZCustomVirtioDeviceDelegateProvider(deviceQueue: queue, delegate: self)
        return device
    }

    /// Stops freeing pages for good. The device keeps answering the guest.
    private func disable(_ reason: String) {
        stats.withLock { $0.stopReason = reason }
        logger?.warning("free page reporting stopped", metadata: ["reason": "\(reason)"])
        forgetGuest()
    }

    private func forgetGuest() {
        locator = nil
        ram = nil
    }

    func customVirtioConfiguration(_ configuration: VZCustomVirtioDeviceConfiguration, didCreateDevice device: VZCustomVirtioDevice) {
        device.delegate = self
    }

    func customVirtioDeviceDidAcceptDriverOk(_ device: VZCustomVirtioDevice) {
        guard statistics.stopReason == nil else { return }
        guard let features = device.negotiatedFeatures, features.subset0 & Self.reportingFeature != 0 else {
            disable("the guest's balloon driver doesn't support it")
            return
        }
        guard features.subset1 & Self.packedRingFeature != 0 else {
            disable("the guest's balloon driver doesn't use packed virtqueues")
            return
        }
        ram = GuestRAM(device: device, memorySize: memorySize)
        if ram == nil {
            disable("can't map the guest's memory")
        }
    }

    func customVirtioDeviceWillReset(_ device: VZCustomVirtioDevice) {
        // The driver sets up a new queue. Mappings don't outlive a reboot.
        forgetGuest()
    }

    func customVirtioDeviceWillStop(_ device: VZCustomVirtioDevice) {
        forgetGuest()
    }

    func customVirtioDevice(_ device: VZCustomVirtioDevice, didReceiveNotificationFor queue: VZVirtioQueue) {
        while let element = queue.nextElement() {
            if queue.queueIndex == Self.reportingQueue {
                autoreleasepool { free(element, queueSize: Int(queue.queueSize)) }
            }
            element.returnToQueue()
        }
    }

    private func free(_ element: VZVirtioQueueElement, queueSize: Int) {
        guard let ram else { return }
        let total = UInt64(element.writeBuffersByteCount)
        // The device may change reported pages, since it doesn't offer VIRTIO_BALLOON_F_PAGE_POISON.
        let marker = UInt64.random(in: .min ... .max)
        if locator == nil {
            locator = ReportedPagesLocator(queueSize: queueSize)
        }
        guard (try? element.write(withUnsafeBytes(of: marker) { Data($0) })) != nil,
            let blocks = locator?.locate(total: total, marker: marker, in: ram)
        else {
            disable("can't find the reported pages")
            return
        }

        var freed: UInt64 = 0
        for block in blocks {
            guard let bytes = ram.discard(block) else {
                disable("madvise failed: errno \(errno)")
                return
            }
            freed += bytes
        }
        stats.withLock {
            $0.reports += 1
            $0.freedBytes += freed
        }
    }
}

extension GuestRAM {
    /// Maps a VM's RAM, which is one range. Where it starts isn't documented, so this looks for it below 4 GiB.
    /// Returns `nil` if it isn't found.
    @available(macOS 27.0, *)
    fileprivate init?(device: VZCustomVirtioDevice, memorySize: UInt64) {
        for start in stride(from: UInt64(0), through: 4.gib(), by: Int(16.mib())) {
            guard let mapping = device.guestMemoryMapping(atPhysicalAddress: start, length: Int(memorySize)) else { continue }
            self.init(range: start..<start + memorySize, base: mapping.mutableBytes, owner: mapping)
            return
        }
        return nil
    }

    /// Marks the host pages inside `block` as reusable, and returns their size. Returns `nil` if that failed.
    ///
    /// One page at a time: for a longer range the kernel leaves the guest's modified bits set, and then
    /// compresses the pages instead of dropping them.
    fileprivate func discard(_ block: ReportedPagesLocator.Block) -> UInt64? {
        let page = UInt64(getpagesize())
        let first = (block.address + page - 1) / page * page
        let end = (block.address + block.length) / page * page
        guard first < end else { return 0 }
        return withMemory(at: first, length: end - first) { base -> UInt64? in
            for offset in stride(from: 0, to: Int(end - first), by: Int(page)) {
                guard madvise(base + offset, Int(page), MADV_FREE_REUSABLE) == 0 else { return nil }
            }
            return end - first
        } ?? nil
    }
}
#endif
