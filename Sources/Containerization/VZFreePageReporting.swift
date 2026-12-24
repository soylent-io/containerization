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
import ContainerizationOS
import Foundation
import Logging
import Security
import Synchronization
@preconcurrency import Virtualization
import notify

/// Lets the guest return memory it doesn't use to macOS on its own, without a balloon target. Append an
/// instance to the `extensions` of a pod or VM before boot, one for each. Experimental, and only for machines set
/// up for it.
///
/// It replaces the VM's memory balloon with a custom one that offers `VIRTIO_BALLOON_F_REPORTING`: Linux
/// then reports free memory a few seconds after it's freed, and takes it back by writing to it. macOS
/// reclaims reported memory when it needs some, so without memory pressure the VM's footprint stays.
/// File cache isn't free memory, so the guest has to drop it first.
///
/// Requirements, checked by `checkAvailability()`:
/// - an Intel Mac with macOS 26. The device uses Virtualization's private API.
/// - the `com.apple.private.virtualization` entitlement, which macOS only accepts with AMFI turned off.
/// - https://github.com/soylent-io/virtualization-madv-free installed. Pages the guest wrote can only be
///   freed from inside Virtualization's VM service, and its library does that.
///
/// If the guest's balloon driver or the VM service turns out not to support it, `statistics.stopReason` tells
/// why, and the VM keeps its memory. Without a balloon driver in the guest nothing happens. The VM has no other balloon, so `setTargetVirtualMachineMemory(size:)` throws `.unsupported`.
public final class VZFreePageReporting: VZInstanceExtension {
    /// Bytes reported so far, and whether reporting still works.
    public struct Statistics: Sendable, Equatable {
        public var reports: UInt64 = 0
        public var freedBytes: UInt64 = 0
        /// Why reporting stopped, or `nil` while it works.
        public var stopReason: String?
    }

    /// The smallest free block the guest reports is `4 KiB << order`.
    private let order: Int
    private let logger: Logger?
    private let device = Mutex<ReportingBalloon?>(nil)

    /// - Parameter order: The smallest free block the guest reports is `4 KiB << order`. A smaller block returns
    ///   more of a fragmented guest's memory, for more reports.
    public init(order: Int = 9, logger: Logger? = nil) {
        self.order = order
        self.logger = logger
    }

    /// Of the VM configured last.
    public var statistics: Statistics {
        device.withLock { $0?.statistics } ?? .init()
    }

    /// Throws `.unsupported` if this process can't use free page reporting.
    public static func checkAvailability() throws {
        func unsupported(_ why: String) -> ContainerizationError {
            ContainerizationError(.unsupported, message: "free page reporting is not available: \(why)")
        }
        #if arch(x86_64)
        guard PrivateVirtualization.isAvailable else {
            throw unsupported("this macOS has no private custom virtio device API")
        }
        let entitlement = "com.apple.private.virtualization"
        guard let task = SecTaskCreateFromSelf(nil),
            SecTaskCopyValueForEntitlement(task, entitlement as CFString, nil) as? Bool == true
        else {
            throw unsupported("the process lacks the \(entitlement) entitlement")
        }
        let folder = URL(filePath: "/Library/Application Support/virtualization-madv-free")
        let files = FileManager.default
        guard files.fileExists(atPath: folder.appending(path: "libvzunmap.dylib").path),
            !files.fileExists(atPath: folder.appending(path: "vzunmap.disable").path)
        else {
            throw unsupported("libvzunmap.dylib is not installed or is disabled")
        }
        #else
        throw unsupported("it only works on Intel")
        #endif
    }

    public func configureVZ(
        _ config: inout VZVirtualMachineConfiguration,
        allocator: any AddressAllocator<Character>,
        storageDeviceCount: Int,
        mountsByID: [String: [Mount]]
    ) throws {
        try Self.checkAvailability()
        guard let loader = config.bootLoader as? VZLinuxBootLoader else {
            throw ContainerizationError(.unsupported, message: "free page reporting needs a Linux boot loader")
        }
        // A new one each time: a pod can be created again after it stopped.
        let balloon = ReportingBalloon(memorySize: config.memorySize, logger: logger)
        try PrivateVirtualization.addBalloon(to: config, delegate: balloon, queue: balloon.queue)
        device.withLock { $0 = balloon }
        // The built-in balloon's pages are freed by replacing memory under the VM, which this device wouldn't see.
        config.memoryBalloonDevices = []
        // First, since arguments after "--" go to init.
        loader.commandLine = "page_reporting.page_reporting_order=\(order) " + loader.commandLine
    }

    public func willStop(_ instance: VZVirtualMachineInstance) async throws {
        device.withLock { $0?.vmWillStop() }
    }
}

/// The device behind `VZFreePageReporting`. Virtualization calls it on `queue`.
private final class ReportingBalloon: NSObject, @unchecked Sendable {
    let queue = DispatchQueue(label: "com.apple.containerization.free-page-reporting")

    private static let inflateAndDeflateQueues = 2
    private static let packedRingFeature: (index: UInt32, bit: UInt32) = (1, 1 << 2)

    private let memorySize: UInt64
    private let logger: Logger?
    private let stats = Mutex(VZFreePageReporting.Statistics())
    private let stopping = Atomic(false)
    // Used on `queue` only.
    private var ram: GuestRAM?
    private var locator = ReportedPagesLocator()
    private var discarder = VMServiceDiscarder()

    init(memorySize: UInt64, logger: Logger?) {
        self.memorySize = memorySize
        self.logger = logger
    }

    var statistics: VZFreePageReporting.Statistics {
        stats.withLock { $0 }
    }

    func vmWillStop() {
        stopping.store(true, ordering: .relaxed)
        queue.async { self.ram = nil }
    }

    /// Stops freeing pages for good. The device keeps answering the guest.
    private func disable(_ reason: String) {
        stats.withLock { $0.stopReason = $0.stopReason ?? reason }
        logger?.warning("free page reporting stopped", metadata: ["reason": "\(reason)"])
    }

    @objc(customVirtioConfiguration:didCreateDevice:)
    func didCreateDevice(_ configuration: AnyObject, device: AnyObject) {
        unsafeBitCast(device, to: (any PrivateVirtualization.Device).self).setDelegate(self)
    }

    @objc(customVirtioDeviceDidAcceptDriverOk:)
    func didAcceptDriverOk(_ device: AnyObject) {
        let device = unsafeBitCast(device, to: (any PrivateVirtualization.Device).self)
        let reporting = device.driverFeatures(at: 0, error: nil) & PrivateVirtualization.reportingFeature != 0
        let packed = device.driverFeatures(at: Self.packedRingFeature.index, error: nil) & Self.packedRingFeature.bit != 0
        if !reporting {
            disable("the guest's balloon driver doesn't support it")
        } else if !packed {
            disable("the guest's balloon driver doesn't use packed virtqueues")
        } else {
            // Not available before the VM runs.
            ram = GuestRAM(device: device, memorySize: memorySize)
            if ram == nil {
                disable("can't map the guest's memory")
            }
        }
    }

    @objc(customVirtioDeviceWillReset:)
    func willReset(_ device: AnyObject) {
        // The driver sets up a new queue.
        locator = .init()
    }

    @objc(customVirtioDevice:didReceiveNotificationForQueue:)
    func didReceiveNotification(_ device: AnyObject, queue: AnyObject) {
        let queue = unsafeBitCast(queue, to: (any PrivateVirtualization.Queue).self)
        while let object = queue.nextElement() {
            let element = unsafeBitCast(object, to: (any PrivateVirtualization.Element).self)
            let handled = queue.queueIndex() < Self.inflateAndDeflateQueues || autoreleasepool { free(element) }
            guard handled else {
                // The pages may still be being freed: the guest must not get them back. Virtualization raises an
                // exception when an element is deallocated that wasn't returned, so this one never is.
                _ = Unmanaged.passRetained(object)
                return
            }
            element.returnToQueue()
        }
    }

    /// Frees the pages of a reported element. Returns `false` if the guest must not get them back.
    private func free(_ element: any PrivateVirtualization.Element) -> Bool {
        guard !stopping.load(ordering: .relaxed), let ram, statistics.stopReason == nil else {
            return true
        }
        let total = element.writeBuffersByteCount()
        // The device may change reported pages, since it doesn't offer VIRTIO_BALLOON_F_PAGE_POISON.
        var marker = UInt64.random(in: .min ... .max)
        guard element.write(&marker, length: UInt64(MemoryLayout.size(ofValue: marker)), error: nil),
            let blocks = locator.locate(total: total, marker: marker, in: ram)
        else {
            disable("can't find the reported pages")
            return true
        }
        switch discarder.discard(blocks, in: ram, unless: { self.stopping.load(ordering: .relaxed) }) {
        case .freed:
            stats.withLock {
                $0.reports += 1
                $0.freedBytes += total
            }
        case .stopped:
            break
        case .failed(let reason):
            disable(reason)
        case .unknown:
            guard !stopping.load(ordering: .relaxed) else { return false }
            disable("the VM service didn't finish freeing pages")
            return false
        }
        return true
    }
}

extension GuestRAM {
    /// Maps a VM's RAM through the private custom device API. Returns `nil` if it isn't where it's expected.
    fileprivate init?(device: any PrivateVirtualization.Device, memorySize: UInt64) {
        // Virtualization on Intel leaves the last GiB below 4 GiB to devices.
        let ranges = memorySize <= 3.gib() ? [0..<memorySize] : [0..<3.gib(), 4.gib()..<memorySize + 1.gib()]
        let memory = ranges.compactMap { device.guestMemory(at: $0.lowerBound, length: UInt64($0.count)) }
        let bases = memory.compactMap { unsafeBitCast($0, to: (any PrivateVirtualization.GuestMemory).self).mutableBytes() }
        guard bases.count == ranges.count else { return nil }
        self.init(ranges: ranges, bases: bases, owner: memory as NSArray)
    }
}

/// Asks the library in the VM service to free guest pages, over the protocol in `vzunmap_mailbox.h` of
/// virtualization-madv-free: the request goes into the first page to free, and a notification's state
/// tells where it is.
private struct VMServiceDiscarder {
    enum Outcome {
        case freed
        /// The VM is stopping.
        case stopped
        case failed(String)
        /// The library took the request, but didn't finish it.
        case unknown
    }

    private enum State {
        static let request: UInt32 = 1
        static let busy: UInt32 = 2
        static let done: UInt32 = 3
        static let cancelled: UInt32 = 5
    }

    /// `vzunmap_mailbox_t`: magic, nonce, state, count, then address and length pairs.
    private enum Mailbox {
        static let magic: UInt64 = 0x5655_5a4d_6169_6c31
        static let nonce = 8
        static let state = 16
        static let count = 20
        static let blocks = 24
        static let maxBlocks = 128
        static let size = UInt64(blocks + maxBlocks * 16)
    }

    private static let notification = "io.soylent.vzunmap.free"
    private static let acceptTimeout: Duration = .seconds(5)
    private static let finishTimeout: Duration = .seconds(60)

    private var token: Int32?

    mutating func discard(_ blocks: [ReportedPagesLocator.Block], in ram: GuestRAM, unless stopping: () -> Bool) -> Outcome {
        guard let token = token ?? Self.register() else {
            return .failed("can't register the notification")
        }
        self.token = token
        guard let page = blocks.first?.address, blocks.count <= Mailbox.maxBlocks else {
            return .failed("can't free \(blocks.count) blocks at once")
        }
        return ram.withMemory(at: page, length: Mailbox.size) { mailbox in
            let nonce = UInt64.random(in: .min ... .max)
            mailbox.storeBytes(of: Mailbox.magic, as: UInt64.self)
            mailbox.storeBytes(of: nonce, toByteOffset: Mailbox.nonce, as: UInt64.self)
            mailbox.storeBytes(of: UInt32(blocks.count), toByteOffset: Mailbox.count, as: UInt32.self)
            for (index, block) in blocks.enumerated() {
                mailbox.storeBytes(of: block.address, toByteOffset: Mailbox.blocks + index * 16, as: UInt64.self)
                mailbox.storeBytes(of: block.length, toByteOffset: Mailbox.blocks + index * 16 + 8, as: UInt64.self)
            }
            let state = (mailbox + Mailbox.state).assumingMemoryBound(to: Atomic<UInt32>.self)
            state.pointee.store(State.request, ordering: .sequentiallyConsistent)
            return Self.wait(for: state, stopping: stopping) {
                notify_set_state(token, nonce << 32 | page / ReportedPagesLocator.pageSize)
                notify_post(Self.notification)
            }
        } ?? .failed("can't write the request")
    }

    private static func register() -> Int32? {
        var token: Int32 = 0
        return notify_register_check(notification, &token) == NOTIFY_STATUS_OK ? token : nil
    }

    private static func wait(for state: UnsafeMutablePointer<Atomic<UInt32>>, stopping: () -> Bool, post: () -> Void) -> Outcome {
        // Doesn't count while the Mac sleeps.
        let start = SuspendingClock.now
        var nextPost = start
        // Freeing usually takes about a millisecond.
        var pause: UInt32 = 50
        while true {
            let now = SuspendingClock.now
            switch state.pointee.load(ordering: .sequentiallyConsistent) {
            case State.done:
                return .freed
            case State.request:
                if stopping() || now - start > acceptTimeout {
                    guard
                        state.pointee.compareExchange(
                            expected: State.request, desired: State.cancelled, ordering: .sequentiallyConsistent
                        ).exchanged
                    else { continue }
                    return stopping() ? .stopped : .failed("the VM service doesn't answer: is libvzunmap.dylib loaded?")
                }
                if now >= nextPost {
                    // Every VM shares the notification's state, so another may have overwritten it.
                    post()
                    nextPost = now + .milliseconds(Int.random(in: 8...16))
                }
            case State.busy:
                if stopping() || now - start > finishTimeout {
                    return .unknown
                }
            default:
                return .failed("the VM service couldn't free the pages")
            }
            usleep(pause)
            if now - start > .milliseconds(2) {
                pause = min(pause * 2, 1000)
            }
        }
    }
}

/// Virtualization's private custom virtio device API, as found in macOS 26.
private enum PrivateVirtualization {
    static let reportingFeature: UInt32 = 1 << 5
    private static let mustTellHostFeature: UInt32 = 1 << 0
    private static let balloonDeviceID: UInt16 = 5

    @objc protocol Device {
        @objc(guestMemoryAtPhysicalAddress:length:) func guestMemory(at address: UInt64, length: UInt64) -> AnyObject?
        @objc(driverFeaturesAt:error:) func driverFeatures(at index: UInt32, error: NSErrorPointer) -> UInt32
        @objc(setDelegate:) func setDelegate(_ delegate: AnyObject?)
    }

    @objc protocol GuestMemory {
        @objc(mutableBytes) func mutableBytes() -> UnsafeMutableRawPointer?
    }

    @objc protocol Queue {
        @objc(queueIndex) func queueIndex() -> UInt16
        @objc(nextElement) func nextElement() -> AnyObject?
    }

    @objc protocol Element {
        @objc(writeBuffersByteCount) func writeBuffersByteCount() -> UInt64
        @objc(writeData:length:error:) func write(_ data: UnsafeRawPointer, length: UInt64, error: NSErrorPointer) -> Bool
        @objc(returnToQueue) func returnToQueue()
    }

    @objc private protocol DeviceConfiguration {
        @objc(setDeviceID:) func setDeviceID(_ id: UInt16)
        @objc(setPCIClassID:) func setPCIClassID(_ id: UInt8)
        @objc(setVirtioQueueCount:) func setVirtioQueueCount(_ count: UInt16)
        @objc(_setSupportsSaveRestore:) func setSupportsSaveRestore(_ supported: Bool)
        @objc(setOptionalFeatures:atIndex:) func setOptionalFeatures(_ features: UInt32, at index: UInt64)
        @objc(setProvider:) func setProvider(_ provider: AnyObject)
        @objc(setDeviceSpecificConfiguration:) func setDeviceSpecificConfiguration(_ configuration: AnyObject)
    }

    @objc private protocol MachineConfiguration {
        @objc(_setCustomVirtioDevices:) func setCustomVirtioDevices(_ devices: [AnyObject])
    }

    private static let configurationClass: AnyClass? = NSClassFromString("_VZCustomVirtioDeviceConfiguration")
    private static let providerClass: AnyClass? = NSClassFromString("_VZCustomVirtioDeviceDelegateProvider")
    private static let specificsClass: AnyClass? = NSClassFromString("_VZVirtioGenericDeviceSpecificConfiguration")

    /// Whether every class and method used here exists.
    static let isAvailable: Bool = {
        func has(_ type: AnyClass?, _ used: Protocol) -> Bool {
            var count: UInt32 = 0
            guard let methods = protocol_copyMethodDescriptionList(used, true, true, &count) else { return false }
            defer { free(methods) }
            return (0..<Int(count)).allSatisfy { class_getInstanceMethod(type, methods[$0].name!) != nil }
        }
        return has(VZVirtualMachineConfiguration.self, MachineConfiguration.self)
            && has(configurationClass, DeviceConfiguration.self)
            && has(NSClassFromString("_VZCustomVirtioDevice"), Device.self)
            && has(NSClassFromString("_VZVirtioQueue"), Queue.self)
            && has(NSClassFromString("_VZVirtioQueueElement"), Element.self)
            && class_getInstanceMethod(providerClass, NSSelectorFromString("initWithDeviceQueue:delegate:")) != nil
            && class_getInstanceMethod(specificsClass, NSSelectorFromString("initWithConfigurationData:")) != nil
    }()

    /// Adds a balloon device with free page reporting, driven by `delegate` on `queue`.
    static func addBalloon(to machine: VZVirtualMachineConfiguration, delegate: NSObject, queue: DispatchQueue) throws {
        typealias ProviderInit = @convention(c) (UnsafeMutableRawPointer, Selector, AnyObject, AnyObject) -> UnsafeMutableRawPointer?
        typealias SpecificsInit = @convention(c) (UnsafeMutableRawPointer, Selector, AnyObject) -> UnsafeMutableRawPointer?
        // The number of pages to inflate and the number inflated, 4 bytes each, then unused fields.
        let config = NSMutableData(length: 16)!
        guard let object = (configurationClass as? NSObject.Type)?.init(),
            let provider = create(
                providerClass, "initWithDeviceQueue:delegate:", as: ProviderInit.self, { $0($1, $2, queue, delegate) }),
            let specifics = create(
                specificsClass, "initWithConfigurationData:", as: SpecificsInit.self, { $0($1, $2, config) })
        else {
            throw ContainerizationError(.unsupported, message: "can't create a custom virtio device")
        }
        let device = unsafeBitCast(object, to: (any DeviceConfiguration).self)
        device.setDeviceID(balloonDeviceID)
        device.setPCIClassID(0xff)
        device.setVirtioQueueCount(3)  // inflate, deflate, reporting
        device.setSupportsSaveRestore(false)
        device.setOptionalFeatures(mustTellHostFeature | reportingFeature, at: 0)
        device.setProvider(provider)
        device.setDeviceSpecificConfiguration(specifics)
        unsafeBitCast(machine, to: (any MachineConfiguration).self).setCustomVirtioDevices([object])
    }

    /// Allocates a `type` and calls its initializer `selector`, which consumes the allocation.
    private static func create<Function>(
        _ type: AnyClass?, _ selector: String, as: Function.Type,
        _ call: (Function, UnsafeMutableRawPointer, Selector) -> UnsafeMutableRawPointer?
    ) -> AnyObject? {
        let selector = NSSelectorFromString(selector)
        guard let type, let method = class_getInstanceMethod(type, selector), let object = class_createInstance(type, 0) else {
            return nil
        }
        let allocated = Unmanaged.passRetained(object as AnyObject).toOpaque()
        return call(unsafeBitCast(method_getImplementation(method), to: Function.self), allocated, selector)
            .map { Unmanaged<AnyObject>.fromOpaque($0).takeRetainedValue() }
    }
}
#endif
