import Foundation
import IOKit.pwr_mgt
import ServiceManagement

final class SleepGuard {
    private let daemon = SMAppService.daemon(plistName: "id.hosea.leftover.helper.plist")
    private var assertionIDs: [IOPMAssertionID] = []
    private var activity: NSObjectProtocol?
    private var connection: NSXPCConnection?

    // MARK: Helper registration

    var helperStatus: SMAppService.Status { daemon.status }

    func registerHelper() throws { try daemon.register() }

    func openLoginItemsSettings() { SMAppService.openSystemSettingsLoginItems() }

    // MARK: Lifecycle

    /// Holds power assertions and asks the helper to disable sleep. Returns whether the helper confirmed.
    func begin() async -> Bool {
        for type in ["PreventUserIdleSystemSleep", "PreventSystemSleep"] {
            var id = IOPMAssertionID(0)
            let result = IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(1),
                                                     "Leftover is armed" as CFString, &id)
            if result == kIOReturnSuccess { assertionIDs.append(id) }
        }
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleSystemSleepDisabled, .suddenTerminationDisabled, .automaticTerminationDisabled],
            reason: "Leftover is armed")
        return await setSleepDisabled(true)
    }

    func end() {
        Task { [weak self] in
            guard let self else { return }
            _ = await self.setSleepDisabled(false)
            self.connection?.invalidate()
            self.connection = nil
        }
        for id in assertionIDs { IOPMAssertionRelease(id) }
        assertionIDs = []
        if let a = activity { ProcessInfo.processInfo.endActivity(a); activity = nil }
    }

    // MARK: XPC

    private func proxy(onError: @escaping (Error) -> Void) -> LeftoverHelperProtocol? {
        if connection == nil {
            let c = NSXPCConnection(machServiceName: leftoverHelperMachName, options: .privileged)
            c.remoteObjectInterface = NSXPCInterface(with: LeftoverHelperProtocol.self)
            c.invalidationHandler = { [weak self] in self?.connection = nil }
            c.resume()
            connection = c
        }
        return connection?.remoteObjectProxyWithErrorHandler(onError) as? LeftoverHelperProtocol
    }

    private func setSleepDisabled(_ disabled: Bool) async -> Bool {
        await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            let gate = OnceGate(cont)
            guard let p = proxy(onError: { _ in _ = gate.finish(false) }) else {
                _ = gate.finish(false)
                return
            }
            // A registered helper that never launches can leave the call pending forever; give up after 4 s.
            DispatchQueue.global().asyncAfter(deadline: .now() + 4) { [weak self] in
                if gate.finish(false) {
                    DispatchQueue.main.async {
                        self?.connection?.invalidate()
                        self?.connection = nil
                    }
                }
            }
            p.setSleepDisabled(disabled) { ok in _ = gate.finish(ok) }
        }
    }
}

/// Resumes a continuation exactly once, whichever of reply, error or timeout comes first.
private final class OnceGate {
    private var cont: CheckedContinuation<Bool, Never>?
    private let lock = NSLock()
    init(_ cont: CheckedContinuation<Bool, Never>) { self.cont = cont }

    /// Returns true if this call was the one that resumed it.
    func finish(_ value: Bool) -> Bool {
        lock.lock()
        let c = cont
        cont = nil
        lock.unlock()
        c?.resume(returning: value)
        return c != nil
    }
}
