import Foundation
import IOKit.hid

/// Reads the battery interfaces of the dongle. They are separate from its
/// keyboard interface, which this app never opens.
final class HIDSource {
    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    private(set) var devices: Set<IOHIDDevice> = []

    var onReport: ((UInt8, Reading) -> Void)?
    var onDevicesChanged: (() -> Void)?
    var log: ((String) -> Void)?

    func start() {
        IOHIDManagerSetDeviceMatching(manager, [
            kIOHIDVendorIDKey: Dongle.vendorID,
            kIOHIDProductIDKey: Dongle.productID,
            kIOHIDDeviceUsagePageKey: Dongle.usagePage,
            kIOHIDDeviceUsageKey: Dongle.usage,
        ] as CFDictionary)

        let me = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { ctx, _, _, device in
            let source = Unmanaged<HIDSource>.fromOpaque(ctx!).takeUnretainedValue()
            source.devices.insert(device)
            source.log?("battery interface found, report IDs \(source.reportIDs(of: device).map { String($0, radix: 16) })")
            source.onDevicesChanged?()
            source.read(device)
        }, me)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { ctx, _, _, device in
            let source = Unmanaged<HIDSource>.fromOpaque(ctx!).takeUnretainedValue()
            source.devices.remove(device)
            source.log?("battery interface removed")
            source.onDevicesChanged?()
        }, me)
        IOHIDManagerRegisterInputReportCallback(manager, { ctx, _, _, _, _, bytes, length in
            let source = Unmanaged<HIDSource>.fromOpaque(ctx!).takeUnretainedValue()
            source.handle(Array(UnsafeBufferPointer(start: bytes, count: length)), origin: "pushed")
        }, me)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)

        let result = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        if result != kIOReturnSuccess {
            log?("could not open the battery interfaces: 0x" + String(UInt32(bitPattern: result), radix: 16))
        }
    }

    /// Asks the dongle for its current levels. It only pushes changes.
    func refresh() { devices.forEach(read) }

    private func read(_ device: IOHIDDevice) {
        for id in reportIDs(of: device) {
            var buffer = [UInt8](repeating: 0, count: 8)
            var length = buffer.count
            let result = IOHIDDeviceGetReport(device, kIOHIDReportTypeInput, CFIndex(id), &buffer, &length)
            if result == kIOReturnSuccess {
                handle(Array(buffer.prefix(length)), origin: "read")
            } else {
                log?("read of report \(String(id, radix: 16)) failed: 0x" + String(UInt32(bitPattern: result), radix: 16))
            }
        }
    }

    private func reportIDs(of device: IOHIDDevice) -> [UInt8] {
        let elements = IOHIDDeviceCopyMatchingElements(device, nil, IOOptionBits(kIOHIDOptionsTypeNone))
            as? [IOHIDElement] ?? []
        let ids = Set(elements.map { UInt8(truncatingIfNeeded: IOHIDElementGetReportID($0)) })
        return Dongle.halfReportIDs.filter(ids.contains)
    }

    private func handle(_ report: [UInt8], origin: String) {
        log?("\(origin): \(report.map { String(format: "%02x", $0) }.joined(separator: " "))")
        if let reading = Reading(report: report) { onReport?(report[0], reading) }
    }
}
