import SwiftUI
import LocalAuthentication
import ServiceManagement

enum LeftoverState {
    case disarmed, armed, alarming
}

/// Read by the app delegate to block Quit (and logout/shutdown requests) while armed.
enum ArmFlag {
    static var active = false
}

@MainActor
final class LeftoverModel: ObservableObject {
    @Published private(set) var state: LeftoverState = .disarmed {
        didSet { ArmFlag.active = (state != .disarmed) }
    }
    @Published private(set) var onAC: Bool
    @Published private(set) var sleepProtected = false
    @Published var notice: String?
    @Published private(set) var needsApproval = false

    private let power = PowerMonitor()
    private let alarm = AlarmPlayer()
    private let sleep = SleepGuard()
    private var unlockObserver: NSObjectProtocol?
    private var working = false

    init() {
        onAC = PowerMonitor.readAC()
        power.onChange = { [weak self] ac in
            Task { @MainActor in self?.powerChanged(ac) }
        }
        power.start()
        unlockObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.screenUnlocked() }
        }
    }

    // MARK: Actions

    func toggle() {
        guard !working else { return }
        switch state {
        case .disarmed:
            working = true
            Task {
                await activate()
                working = false
            }
        case .armed, .alarming:
            deactivate()
        }
    }

    private func activate() async {
        notice = nil
        needsApproval = false
        guard onAC else {
            notice = "Connect the power adapter to activate."
            return
        }
        guard prepareHelper() else { return }
        sleepProtected = await sleep.begin()
        if !sleepProtected, await sleep.repairHelper() {
            sleepProtected = await sleep.retryHelper()
        }
        if !sleepProtected {
            notice = "Could not keep the Mac awake with the lid closed. The alarm still works with the lid open."
        }
        state = .armed
        if !onAC { trigger() }
    }

    private func deactivate() {
        working = true
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            notice = error?.localizedDescription ?? "Authentication is not available."
            working = false
            return
        }
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Deactivate Leftover") { ok, err in
            Task { @MainActor in
                self.working = false
                if ok {
                    self.disarm()
                } else if let e = err as? LAError, e.code != .userCancel, e.code != .appCancel, e.code != .systemCancel {
                    self.notice = e.localizedDescription
                }
            }
        }
    }

    // MARK: State changes

    private func disarm() {
        alarm.stop()
        sleep.end()
        sleepProtected = false
        notice = nil
        state = .disarmed
    }

    private func trigger() {
        guard state == .armed else { return }
        state = .alarming
        alarm.start()
        NSApp.activate(ignoringOtherApps: true)
        NSApp.windows.first?.makeKeyAndOrderFront(nil)
    }

    private func powerChanged(_ ac: Bool) {
        onAC = ac
        if state == .armed && !ac { trigger() }
    }

    private func screenUnlocked() {
        // Unlocking the Mac required Touch ID or the user password.
        if state == .alarming { disarm() }
    }

    /// Removes the helper registration so the next Activate sets it up from scratch.
    func resetPermissions() {
        guard state == .disarmed, !working else {
            notice = "Deactivate Leftover before resetting permissions."
            return
        }
        working = true
        Task {
            do {
                try await sleep.unregisterHelper()
                notice = "Permissions reset. Press Activate to set up the helper again."
            } catch {
                notice = "Reset failed: \(error.localizedDescription)"
            }
            needsApproval = false
            working = false
        }
    }

    // MARK: Helper setup

    private func prepareHelper() -> Bool {
        if sleep.helperStatus == .enabled { return true }
        do {
            try sleep.registerHelper()
        } catch {
            if sleep.helperStatus != .requiresApproval {
                notice = "Helper setup failed: \(error.localizedDescription)"
                return false
            }
        }
        switch sleep.helperStatus {
        case .enabled:
            return true
        case .requiresApproval:
            notice = "Allow Leftover in System Settings > General > Login Items & Extensions, then press Activate again."
            needsApproval = true
            sleep.openLoginItemsSettings()
            return false
        default:
            notice = "The Leftover helper is not available. Check code signing for both targets."
            return false
        }
    }
}
