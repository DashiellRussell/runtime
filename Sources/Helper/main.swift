import Foundation
import Security

// runtime-helper: a launchd daemon that runs as root and does exactly one thing, turning system
// sleep off and on (pmset disablesleep), so the Mac can stay awake with the lid closed.
//
// Safety rules:
// - Sleep is only off while a verified Runtime app holds a lease of at most 90 seconds.
// - The lease ends when the app disconnects, stops renewing, or asks to release.
// - The helper checks battery and macOS thermal state itself every 5 seconds.
// - A marker file records that the helper turned sleep off. At launch (after a crash or a
//   reboot) and on SIGTERM, the helper turns sleep back on if the marker is there.
// - Every change is read back from pmset; a failed write is reported, never assumed.
//
// --dry-run keeps the setting in memory instead of calling pmset, for testing without root.

let dryRun = CommandLine.arguments.contains("--dry-run")
let machName = CommandLine.arguments.firstIndex(of: "--mach").map { CommandLine.arguments[$0 + 1] } ?? HelperLink.machService
let marker = URL(fileURLWithPath: dryRun ? NSTemporaryDirectory() + "runtime-helper-dry.hold" : "/var/db/local.runtime.helper.hold")

func log(_ text: String) {
    FileHandle.standardError.write(Data("runtime-helper: \(text)\n".utf8))
}

@MainActor final class SleepSwitch {
    private var dryValue = false

    var disabled: Bool {
        if dryRun { return dryValue }
        let out = run(["-g"]) ?? ""
        return out.split(separator: "\n").contains { line in
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            return parts.count == 2 && parts[0] == "SleepDisabled" && parts[1] == "1"
        }
    }

    // Returns true when the readback matches.
    @discardableResult func set(_ off: Bool) -> Bool {
        if off { FileManager.default.createFile(atPath: marker.path, contents: Data()) }
        if dryRun { dryValue = off } else { _ = run(["-a", "disablesleep", off ? "1" : "0"]) }
        let ok = disabled == off
        if ok && !off { try? FileManager.default.removeItem(at: marker) }
        log("\(off ? "sleep disabled" : "sleep restored")\(ok ? "" : " — readback FAILED")")
        return ok
    }

    private func run(_ args: [String]) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return p.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
    }
}

@MainActor final class Helper: NSObject, NSXPCListenerDelegate {
    let sleep = SleepSwitch()
    var lease = Lease()
    var holder: NSXPCConnection?
    var reason = "Not holding"
    var timer: Timer?
    nonisolated let clientRequirement: String

    override init() {
        // Require the Runtime app, signed by the same team as this helper when it has one.
        if let team = Helper.ownTeam() {
            clientRequirement = "identifier \"\(HelperLink.appIdentifier)\" and anchor apple generic and certificate leaf[subject.OU] = \"\(team)\""
        } else {
            clientRequirement = "identifier \"\(HelperLink.appIdentifier)\""
            log("no team ID (ad hoc signature); accepting clients by identifier only")
        }
        super.init()
    }

    static func ownTeam() -> String? {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return nil }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let dict = info as? [String: Any] else { return nil }
        return dict[kSecCodeInfoTeamIdentifier as String] as? String
    }

    func start() {
        if FileManager.default.fileExists(atPath: marker.path) || (dryRun && sleep.disabled) {
            log("found a hold left from before; restoring sleep")
            sleep.set(false)
        }
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { _ in
            MainActor.assumeIsolated { self.evaluate() }
        }
    }

    // Called on the listener's queue, not the main thread.
    nonisolated func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        if !dryRun { connection.setCodeSigningRequirement(clientRequirement) }
        connection.exportedInterface = NSXPCInterface(with: RuntimeHelperProtocol.self)
        connection.exportedObject = Endpoint(helper: self, connection: connection)
        let id = ObjectIdentifier(connection)
        connection.invalidationHandler = { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, let holder = self.holder, ObjectIdentifier(holder) == id else { return }
                    self.end("Runtime disconnected")
                }
            }
        }
        connection.resume()
        return true
    }

    func hold(_ terms: LeaseTerms, from connection: NSXPCConnection) -> (Bool, String) {
        holder = connection
        lease.grant(terms, at: ProcessInfo.processInfo.systemUptime)
        evaluate()
        return (sleep.disabled, reason)
    }

    func end(_ why: String) {
        lease.revoke()
        holder = nil
        reason = why
        if sleep.disabled { sleep.set(false) }
    }

    func evaluate() {
        let decision = lease.decision(at: ProcessInfo.processInfo.systemUptime, power: PowerReader.read(), heat: .current)
        switch decision {
        case .hold:
            reason = "Holding"
            if !sleep.disabled && !sleep.set(true) {
                reason = "Couldn't change the sleep setting"
                sleep.set(false)
            }
        case .release(let why):
            if lease.terms != nil { log("releasing: \(why.message)") }
            if why != .off { lease.revoke(); holder = nil }
            reason = why.message
            if sleep.disabled { sleep.set(false) }
        }
    }
}

// One per connection, so the helper knows which client holds the lease.
final class Endpoint: NSObject, RuntimeHelperProtocol, @unchecked Sendable {
    weak var helper: Helper?
    weak var connection: NSXPCConnection?
    init(helper: Helper, connection: NSXPCConnection) {
        self.helper = helper
        self.connection = connection
    }
    func hold(seconds: Int, floor: Int, protectFromHeat: Bool, reply: @escaping @Sendable (Bool, String) -> Void) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                guard let helper = self.helper, let connection = self.connection else { reply(false, "Helper unavailable"); return }
                let (held, reason) = helper.hold(LeaseTerms(seconds: seconds, floor: floor, protectFromHeat: protectFromHeat), from: connection)
                reply(held, reason)
            }
        }
    }
    func release(reply: @escaping @Sendable (Bool) -> Void) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.helper?.end("Sleep allowed")
                reply(!(self.helper?.sleep.disabled ?? true))
            }
        }
    }
    func status(reply: @escaping @Sendable (Bool, String) -> Void) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                reply(self.helper?.sleep.disabled ?? false, self.helper?.reason ?? "Helper unavailable")
            }
        }
    }
}

let helper = MainActor.assumeIsolated { Helper() }
MainActor.assumeIsolated { helper.start() }

var signalSources: [any DispatchSourceSignal] = []
for sig in [SIGTERM, SIGINT, SIGHUP] {
    signal(sig, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
    source.setEventHandler {
        MainActor.assumeIsolated {
            log("stopping; restoring sleep")
            helper.end("Helper stopped")
        }
        exit(0)
    }
    source.resume()
    signalSources.append(source)
}

let listener = NSXPCListener(machServiceName: machName)
listener.delegate = helper
listener.resume()
log("listening on \(machName)\(dryRun ? " (dry run)" : "")")
RunLoop.main.run()
