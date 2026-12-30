import os
import Foundation
import IOKit.pwr_mgt
import ServiceManagement

// macOS remembers where the app was when it first registered a helper or login item, and keeps
// using that place even after the app moves. So only register from an Applications folder.
enum InstallLocation {
    static let advice = "Move Runtime to Applications first"
    static var isPermanent: Bool {
        let path = Bundle.main.bundlePath
        return path.hasPrefix("/Applications/") || path.hasPrefix(NSHomeDirectory() + "/Applications/")
    }
}

// Something a running session promised but couldn't do.
struct HoldProblem: Equatable {
    var short: String   // menu bar
    var detail: String  // menu and runtimectl
}

// Keeps the Mac and its screen on while a session runs. macOS drops the assertions automatically
// if Runtime quits or crashes, so the Mac can never be left stuck awake. Closing the lid still
// sleeps the Mac. Call hold often: it retries whatever macOS refused last time.
@MainActor final class SleepGuard {
    private static let log = Logger(subsystem: "local.runtime.app", category: "sleep")
    private var system: IOPMAssertionID = 0
    private var display: IOPMAssertionID = 0
    private(set) var problem: HoldProblem?
    var held: Bool { system != 0 && display != 0 }

    func hold(_ reason: String) {
        guard !held else { return }
        let systemResult = take(kIOPMAssertionTypePreventUserIdleSystemSleep, reason, &system)
        let displayResult = take(kIOPMAssertionTypePreventUserIdleDisplaySleep, reason, &display)
        let before = problem
        if systemResult != kIOReturnSuccess {
            problem = HoldProblem(short: "Not awake", detail: "macOS refused to stay awake")
        } else if displayResult != kIOReturnSuccess {
            problem = HoldProblem(short: "Screen may sleep", detail: "macOS refused to keep the screen on")
        } else {
            problem = nil
        }
        if let problem, problem != before {
            Self.log.error("\(problem.detail, privacy: .public): system \(systemResult, privacy: .public), display \(displayResult, privacy: .public)")
        }
    }

    func release() {
        for id in [system, display] where id != 0 { IOPMAssertionRelease(id) }
        system = 0
        display = 0
        problem = nil
    }

    private func take(_ type: String, _ reason: String, _ id: inout IOPMAssertionID) -> IOReturn {
        guard id == 0 else { return kIOReturnSuccess }
        var new = IOPMAssertionID(0)
        let result = IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                 reason as CFString, &new)
        if result == kIOReturnSuccess { id = new }
        return result
    }
}

// Talks to the privileged helper that keeps the Mac awake with the lid closed.
// The helper only holds while this app keeps renewing a short lease.
@MainActor final class LidHelper: ObservableObject {
    enum State: Equatable { case off, needsApproval, ready, holding, failed(String) }
    @Published private(set) var state = State.off
    private var connection: NSXPCConnection?
    private var lastRenew: TimeInterval = -.infinity
    private var repaired = false
    private var reinstalling = false
    private var askedAt: TimeInterval?  // the oldest request the helper hasn't answered
    // RUNTIME_HELPER_DEV=<mach name> talks to a helper started by hand with --dry-run --mach.
    private let devService = ProcessInfo.processInfo.environment["RUNTIME_HELPER_DEV"]
    private var service: SMAppService { SMAppService.daemon(plistName: HelperLink.plistName) }

    var installed: Bool { devService != nil || service.status == .enabled || registeredHereButUnlisted }
    // After an app move macOS can keep reporting a working helper as notFound. If we registered it
    // from this copy, try it anyway: a helper that isn't there just fails to answer.
    private var registeredHereButUnlisted: Bool {
        service.status == .notFound && UserDefaults.standard.string(forKey: Self.pathKey) == Self.registration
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

    // The helper is registered against the app's location, and macOS keeps the old one running
    // when the app is replaced. After a move or an update, register it again so the current one runs.
    func followMove() {
        Self.log.notice("helper status \(String(describing: self.service.status.rawValue), privacy: .public), registered at \(UserDefaults.standard.string(forKey: Self.pathKey) ?? "-", privacy: .public)")
        // After a move macOS can report it as notFound: its record still points at the old copy.
        guard devService == nil, InstallLocation.isPermanent, service.status != .notRegistered,
              UserDefaults.standard.string(forKey: Self.pathKey) != Self.registration else { return }
        reinstall()
    }
    // macOS refuses to register the helper until the old one has finished shutting down,
    // so wait for that and then try for a few seconds.
    private func reinstall() {
        guard !reinstalling else { return }
        reinstalling = true
        connection?.invalidate()
        connection = nil
        service.unregister { @Sendable error in
            if let error { Self.log.error("unregister failed: \(String(describing: error), privacy: .public)") }
            DispatchQueue.main.async { MainActor.assumeIsolated { [weak self] in self?.registerAgain(tries: 10) } }
        }
    }
    private func registerAgain(tries: Int) {
        guard reinstalling else { return }  // turned off in the meantime
        do { try service.register() } catch {
            if service.status != .requiresApproval && tries > 1 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    MainActor.assumeIsolated { [weak self] in self?.registerAgain(tries: tries - 1) }
                }
                return
            }
        }
        reinstalling = false
        state = .off
        lastRenew = -.infinity
        if service.status == .enabled {
            UserDefaults.standard.set(Self.registration, forKey: Self.pathKey)
            Self.log.notice("helper registered again")
            refresh()
        } else {
            install()
        }
    }
    nonisolated private static let log = Logger(subsystem: "local.runtime.app", category: "helper")
    private static let pathKey = "helperRegisteredAt"
    private static var registration: String {
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "-"
        return "\(Bundle.main.bundlePath) (\(build))"
    }

    // Registers the helper. macOS then asks for approval in System Settings › Login Items.
    func install() {
        guard devService == nil else { state = .ready; return }
        guard !reinstalling else { return }
        guard InstallLocation.isPermanent else { state = .failed(InstallLocation.advice); return }
        do {
            try service.register()
        } catch {
            Self.log.error("register failed: \(String(describing: error), privacy: .public), status \(self.service.status.rawValue, privacy: .public)")
            if service.status != .requiresApproval {
                state = .failed("Couldn’t install the helper: \(error.localizedDescription)")
                return
            }
        }
        UserDefaults.standard.set(Self.registration, forKey: Self.pathKey)
        refresh()
        if state == .needsApproval { SMAppService.openSystemSettingsLoginItems() }
    }

    // Asks the helper for its status, so one that's missing is found at launch, not at lid close.
    func check() {
        guard installed, !reinstalling else { return }
        proxy()?.status { _, _ in }
    }

    // After an update or a restart macOS can drop the helper while still listing it.
    // Registering it again brings it back. Tried once until the helper answers.
    private func unreachable(missing: Bool) {
        askedAt = nil
        lastRenew = -.infinity
        state = .failed("Helper didn’t answer")
        guard missing, !repaired, devService == nil, InstallLocation.isPermanent else { return }
        repaired = true
        Self.log.notice("helper is missing; registering it again")
        reinstall()
    }

    func uninstall() {
        reinstalling = false
        release()
        guard devService == nil else { state = .off; return }
        try? service.unregister()
        refresh()
    }

    // Call often; it renews at most every few seconds.
    func keepHolding(floor: Int, protectFromHeat: Bool) {
        guard !reinstalling else { return }
        guard installed else { refresh(); return }
        let now = ProcessInfo.processInfo.systemUptime
        // If launchd can't start the helper, requests just wait, with no error.
        if let askedAt, now - askedAt > 5 {
            let silent = State.failed("Helper isn’t starting")
            if state != silent { state = silent }
        }
        guard now - lastRenew >= HelperLink.renewEvery || state != .holding else { return }
        lastRenew = now
        askedAt = askedAt ?? now
        proxy()?.hold(seconds: HelperLink.leaseSeconds, floor: floor, protectFromHeat: protectFromHeat) { held, reason in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { [weak self] in
                    self?.state = held ? .holding : .failed(reason)
                    self?.repaired = false
                    self?.askedAt = nil
                    if !held { self?.lastRenew = -.infinity }
                }
            }
        }
    }

    func release() {
        lastRenew = -.infinity
        askedAt = nil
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
            // XPC calls these handlers on its own queue, so they must not be main-actor closures.
            c.invalidationHandler = { @Sendable [weak self] in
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
        return connection?.remoteObjectProxyWithErrorHandler { @Sendable [weak self] error in
            let missing = (error as NSError).domain == NSCocoaErrorDomain
                && (error as NSError).code == NSXPCConnectionInvalid
            Self.log.error("helper call failed: \(String(describing: error), privacy: .public)")
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.unreachable(missing: missing) }
            }
        } as? RuntimeHelperProtocol
    }
}
