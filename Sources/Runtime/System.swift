import os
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

    var installed: Bool { devService != nil || service.status == .enabled || registeredHereButUnlisted }
    // After an app move macOS can keep reporting a working helper as notFound. If we registered it
    // from this copy, try it anyway: a helper that isn't there just fails to answer.
    private var registeredHereButUnlisted: Bool {
        service.status == .notFound && UserDefaults.standard.string(forKey: Self.pathKey) == Bundle.main.bundlePath
    }

    func refresh() {
        guard devService == nil else { if state == .off { state = .ready }; return }
        switch service.status {
        case .enabled: if state == .off || state == .needsApproval { state = .ready }
        case .notFound where registeredHereButUnlisted: if state == .off || state == .needsApproval { state = .ready }
        case .requiresApproval: state = .needsApproval
        default: state = .off
        }
    }

    // The helper is registered against the app's location. If the app has moved since,
    // register it again from here so it doesn't point at the old copy.
    func followMove() {
        Self.log.notice("helper status \(String(describing: self.service.status.rawValue), privacy: .public), registered at \(UserDefaults.standard.string(forKey: Self.pathKey) ?? "-", privacy: .public)")
        // After a move macOS can report it as notFound: its record still points at the old copy.
        guard devService == nil, service.status != .notRegistered,
              UserDefaults.standard.string(forKey: Self.pathKey) != Bundle.main.bundlePath else { return }
        do { try service.unregister() } catch { Self.log.error("unregister failed: \(String(describing: error), privacy: .public)") }
        install()
    }
    private static let log = Logger(subsystem: "local.runtime.preview", category: "helper")
    private static let pathKey = "helperRegisteredAt"

    // Registers the helper. macOS then asks for approval in System Settings › Login Items.
    func install() {
        guard devService == nil else { state = .ready; return }
        defer { UserDefaults.standard.set(Bundle.main.bundlePath, forKey: Self.pathKey) }
        do {
            try service.register()
        } catch {
            Self.log.error("register failed: \(String(describing: error), privacy: .public), status \(self.service.status.rawValue, privacy: .public)")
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
