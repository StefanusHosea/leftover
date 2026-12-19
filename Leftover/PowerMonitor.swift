import Foundation
import IOKit.ps

final class PowerMonitor {
    var onChange: ((Bool) -> Void)?
    private(set) var isOnAC: Bool = PowerMonitor.readAC()
    private var source: CFRunLoopSource?
    private var timer: Timer?

    static func readAC() -> Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else {
            return true
        }
        return (type as String) == kIOPSACPowerValue
    }

    func start() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let src = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            Unmanaged<PowerMonitor>.fromOpaque(ctx).takeUnretainedValue().refresh()
        }, context)?.takeRetainedValue() {
            source = src
            CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        }
        // Polling backup in case a notification is missed.
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func refresh() {
        let now = PowerMonitor.readAC()
        if now != isOnAC {
            isOnAC = now
            onChange?(now)
        }
    }
}
