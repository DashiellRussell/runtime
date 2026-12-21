import Foundation
import IOKit.pwr_mgt
import ServiceManagement

// Holds an idle-sleep assertion while a session runs. macOS drops it automatically if Runtime
// quits or crashes, so the Mac can never be left stuck awake. The display may still sleep, and
// closing the lid still sleeps the Mac.
@MainActor final class SleepGuard {
    private var assertion: IOPMAssertionID = 0
    var held: Bool { assertion != 0 }

    func hold(_ reason: String) {
        guard assertion == 0 else { return }
        var id = IOPMAssertionID(0)
        let result = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                                                 IOPMAssertionLevel(kIOPMAssertionLevelOn), reason as CFString, &id)
        if result == kIOReturnSuccess { assertion = id }
    }

    func release() {
        guard assertion != 0 else { return }
        IOPMAssertionRelease(assertion)
        assertion = 0
    }
}

// Talks to the privileged helper that keeps the Mac awake with the lid closed.
// The helper only holds while this app keeps renewing a short lease.
@MainActor final class LidHelper: ObservableObject {
    enum State: Equatable { case off, needsApproval, ready, holding, failed(String) }
    @Published private(set) var state = State.off
    private var connection: NSXPCConnection?
    private var lastRenew: TimeInterval = -.infinity
    // RUNTIME_HELPER_DEV=<mach name> talks to a helper started by hand with --dry-run --mach.
    private let devService = ProcessInfo.processInfo.environment["RUNTIME_HELPER_DEV"]
    private var service: SMAppService { SMAppService.daemon(plistName: HelperLink.plistName) }

    var installed: Bool { devService != nil || service.status == .enabled }

    func refresh() {
        guard devService == nil else { if state == .off { state = .ready }; return }
        switch service.status {
        case .enabled: if state == .off || state == .needsApproval { state = .ready }
        case .requiresApproval: state = .needsApproval
        default: state = .off
        }
    }

    // Registers the helper. macOS then asks for approval in System Settings › Login Items.
    func install() {
        guard devService == nil else { state = .ready; return }
        do {
            try service.register()
        } catch {
            if service.status != .requiresApproval {
                state = .failed("Couldn’t install the helper: \(error.localizedDescription)")
                return
            }
        }
        refresh()
        if state == .needsApproval { SMAppService.openSystemSettingsLoginItems() }
    }

    func uninstall() {
        release()
        guard devService == nil else { state = .off; return }
        try? service.unregister()
        refresh()
    }

    // Call often; it renews at most every few seconds.
    func keepHolding(floor: Int, protectFromHeat: Bool) {
        guard installed else { refresh(); return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastRenew >= HelperLink.renewEvery || state != .holding else { return }
        lastRenew = now
        proxy()?.hold(seconds: HelperLink.leaseSeconds, floor: floor, protectFromHeat: protectFromHeat) { held, reason in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { [weak self] in
                    self?.state = held ? .holding : .failed(reason)
                    if !held { self?.lastRenew = -.infinity }
                }
            }
        }
    }

    func release() {
        lastRenew = -.infinity
        guard state == .holding || connection != nil else { return }
        proxy()?.release { _ in }
        if state == .holding { state = .ready }
    }

    private func proxy() -> RuntimeHelperProtocol? {
        if connection == nil {
            let c = devService.map { NSXPCConnection(machServiceName: $0) }
                ?? NSXPCConnection(machServiceName: HelperLink.machService, options: .privileged)
            c.remoteObjectInterface = NSXPCInterface(with: RuntimeHelperProtocol.self)
            if devService == nil {
                c.setCodeSigningRequirement("identifier \"\(HelperLink.helperIdentifier)\"")
            }
            c.invalidationHandler = { [weak self] in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self?.connection = nil
                        if self?.state == .holding { self?.state = .failed("Lost the helper") }
                        self?.lastRenew = -.infinity
                    }
                }
            }
            c.resume()
            connection = c
        }
        return connection?.remoteObjectProxyWithErrorHandler { [weak self] error in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.state = .failed("Helper didn’t answer") }
            }
        } as? RuntimeHelperProtocol
    }
}
