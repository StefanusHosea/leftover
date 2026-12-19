import Foundation

// Privileged helper (runs as root via launchd). Its only job is toggling
// "pmset disablesleep", which keeps the Mac awake with the lid closed on battery.

private func runPMSet(_ value: String) -> Bool {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
    p.arguments = ["-a", "disablesleep", value]
    do {
        try p.run()
        p.waitUntilExit()
        return p.terminationStatus == 0
    } catch {
        return false
    }
}

final class Service: NSObject, LeftoverHelperProtocol {
    func setSleepDisabled(_ disabled: Bool, reply: @escaping (Bool) -> Void) {
        reply(runPMSet(disabled ? "1" : "0"))
    }
}

final class Delegate: NSObject, NSXPCListenerDelegate {
    private let lock = NSLock()
    private var openConnections = 0

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.setCodeSigningRequirement("identifier \"\(leftoverAppBundleID)\" and anchor apple generic")
        connection.exportedInterface = NSXPCInterface(with: LeftoverHelperProtocol.self)
        connection.exportedObject = Service()

        lock.lock(); openConnections += 1; lock.unlock()

        // If the app disappears (quit, crash), restore normal sleep behaviour.
        let cleanup: () -> Void = { [weak self] in
            guard let self else { return }
            self.lock.lock()
            self.openConnections -= 1
            let none = self.openConnections <= 0
            self.lock.unlock()
            if none { _ = runPMSet("0") }
        }
        connection.invalidationHandler = cleanup

        connection.resume()
        return true
    }
}

let delegate = Delegate()
let listener = NSXPCListener(machServiceName: leftoverHelperMachName)
listener.delegate = delegate
listener.resume()
RunLoop.main.run()
