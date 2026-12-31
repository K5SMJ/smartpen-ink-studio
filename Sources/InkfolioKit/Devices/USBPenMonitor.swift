import DiskArbitration
import Foundation

public enum USBPenEvent {
    case available(device: String, mount: URL?)
    case disappeared(device: String)
}

/// Disk Arbitration callbacks are delivered on the main run loop.
public final class USBPenMonitor {
    public var onEvent: ((USBPenEvent) -> Void)?
    private let session: DASession
    private var devices = Set<String>()

    public init() throws {
        guard let session = DASessionCreate(kCFAllocatorDefault) else {
            throw LegacyError.invalidData("Could not create Disk Arbitration session")
        }
        self.session = session
    }

    public func start() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        DARegisterDiskAppearedCallback(session, nil, { disk, context in
            guard let context else { return }
            Unmanaged<USBPenMonitor>.fromOpaque(context).takeUnretainedValue().update(disk)
        }, context)
        DARegisterDiskDescriptionChangedCallback(session, nil, nil, { disk, _, context in
            guard let context else { return }
            Unmanaged<USBPenMonitor>.fromOpaque(context).takeUnretainedValue().update(disk)
        }, context)
        DARegisterDiskDisappearedCallback(session, nil, { disk, context in
            guard let context, let name = DADiskGetBSDName(disk) else { return }
            let monitor = Unmanaged<USBPenMonitor>.fromOpaque(context).takeUnretainedValue()
            let device = String(cString: name)
            if monitor.devices.remove(device) != nil { monitor.onEvent?(.disappeared(device: device)) }
        }, context)
        DASessionScheduleWithRunLoop(session, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
    }

    deinit {
        DASessionUnscheduleFromRunLoop(session, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
    }

    private func update(_ disk: DADisk) {
        guard let description = DADiskCopyDescription(disk) as? [String: Any],
              let name = DADiskGetBSDName(disk),
              description[kDADiskDescriptionDeviceProtocolKey as String] as? String == "USB",
              description[kDADiskDescriptionDeviceInternalKey as String] as? Bool == false,
              let model = description[kDADiskDescriptionMediaNameKey as String] as? String,
              model.contains("NWP-F110") else { return }
        let device = String(cString: name)
        devices.insert(device)
        onEvent?(.available(device: device, mount: description[kDADiskDescriptionVolumePathKey as String] as? URL))
    }
}
