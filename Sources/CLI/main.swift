import Foundation

// runtimectl: lets scripts, tools and AI agents drive Runtime.
// It posts a command to the running app and waits for the app to acknowledge it in its status file.

let usage = """
Usage: runtimectl <command> [options]

  status                     Show whether the Mac is being kept awake
  start [DURATION]           Keep awake for DURATION (90, 45m, 1h 30m, 1:30), or until stopped
  stop                       Let the Mac sleep again
  extend [DURATION]          Add time to a running countdown (default 1h)
  agent working|waiting|done Report a Claude or other agent session (keeps awake while working)
        [--id ID]            Session id (default: "default")
        [--hook]             Read the session id from Claude Code hook JSON on stdin; print nothing
  run -- COMMAND [ARGS…]     Keep awake while COMMAND runs, then exit with its status
  login on|off               Open Runtime when you log in, or stop doing so
  hooks                      Print a Claude Code hooks snippet that reports sessions to Runtime

Options:
  --json                     Print the full status as JSON
  --no-launch                Fail instead of opening Runtime when it isn't running

Exit status: 0 ok, 1 usage error, 2 Runtime not reachable, 3 refused (a safety cutoff applies).
"""

func fail(_ code: Int32, _ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

var args = Array(CommandLine.arguments.dropFirst())
@MainActor func flag(_ name: String) -> Bool {
    guard let i = args.firstIndex(of: name) else { return false }
    args.remove(at: i)
    return true
}
@MainActor func option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    let value = args[i + 1]
    args.removeSubrange(i...(i + 1))
    return value
}

var passthrough: [String] = []
if let dash = args.firstIndex(of: "--") {
    passthrough = Array(args[(dash + 1)...])
    args = Array(args[..<dash])
}
let json = flag("--json")
let noLaunch = flag("--no-launch")
let hook = flag("--hook")
let explicitID = option("--id")
if flag("--help") || flag("-h") { print(usage); exit(0) }
if args.isEmpty { print(usage); exit(1) }

let decoder: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()
let encoder: JSONEncoder = {
    let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted, .sortedKeys]; return e
}()

@MainActor func readStatus() -> RuntimeStatus? {
    guard let data = try? Data(contentsOf: RuntimeLink.statusURL) else { return nil }
    return try? decoder.decode(RuntimeStatus.self, from: data)
}

@MainActor func post(_ command: RuntimeCommand) {
    guard let data = try? JSONEncoder().encode(command), let text = String(data: data, encoding: .utf8) else { return }
    DistributedNotificationCenter.default().postNotificationName(
        RuntimeLink.command, object: nil, userInfo: ["json": text], deliverImmediately: true)
}

@MainActor func waitFor(_ request: String, seconds: Double) -> RuntimeStatus? {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
        if let status = readStatus(), status.request == request { return status }
        Thread.sleep(forTimeInterval: 0.05)
    }
    return nil
}

@MainActor func send(_ make: (String) -> RuntimeCommand) -> RuntimeStatus {
    let request = UUID().uuidString
    post(make(request))
    if let status = waitFor(request, seconds: 1.5) { return status }
    if noLaunch { fail(2, "Runtime isn't running. Open Runtime.app, or drop --no-launch.") }
    let open = Process()
    open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    open.arguments = ["-g", "-b", RuntimeLink.bundleID]
    open.standardError = FileHandle.nullDevice
    try? open.run()
    open.waitUntilExit()
    let retry = UUID().uuidString
    for _ in 0..<6 {
        post(make(retry))
        if let status = waitFor(retry, seconds: 1) { return status }
    }
    fail(2, "Runtime isn't responding. Open Runtime.app and try again.")
}

@MainActor func describe(_ s: RuntimeStatus) -> String {
    var line = s.status
    if s.awake, let end = s.endsAt {
        line += " (ends " + DateFormatter.localizedString(from: end, dateStyle: .none, timeStyle: .short) + ")"
    }
    var details = ["battery \(s.battery)%\(s.onBattery ? " on battery" : " on AC")", "thermal \(s.heat.lowercased())"]
    if let cpu = s.cpuCelsius { details.append(String(format: "CPU %.0f °C", cpu)) }
    if s.lowPower { details.append("Low Power Mode") }
    if !s.agents.isEmpty { details.append("\(s.agents.count) agent session\(s.agents.count == 1 ? "" : "s")") }
    return line + "\n" + details.joined(separator: " · ")
}

@MainActor func finish(_ status: RuntimeStatus, expectAwake: Bool? = nil) -> Never {
    if hook { exit(0) }
    if json, let data = try? encoder.encode(status), let text = String(data: data, encoding: .utf8) { print(text) }
    else { print(describe(status)) }
    if let expectAwake, expectAwake != status.awake { exit(3) }
    exit(0)
}

@MainActor func duration(_ text: String?, default fallback: Int?) -> Int? {
    guard let text else { return fallback }
    guard let seconds = DurationInput.seconds(text) else { fail(1, "Can't read duration \"\(text)\". Try 90, 45m, 1h 30m or 1:30.") }
    return seconds
}

@MainActor func hookSessionID() -> String? {
    guard isatty(STDIN_FILENO) == 0 else { return nil }
    let data = FileHandle.standardInput.readDataToEndOfFile()
    let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    return object?["session_id"] as? String
}

let verb = args.removeFirst()
switch verb {
case "status":
    finish(send { RuntimeCommand(action: .status, request: $0) })
case "start":
    let seconds = duration(args.first, default: nil)
    finish(send { RuntimeCommand(action: .start, request: $0, seconds: seconds) }, expectAwake: true)
case "stop":
    finish(send { RuntimeCommand(action: .stop, request: $0) })
case "extend":
    let seconds = duration(args.first, default: 3600)
    finish(send { RuntimeCommand(action: .extend, request: $0, seconds: seconds) })
case "agent":
    guard let phase = args.first, ["working", "waiting", "done"].contains(phase) else {
        fail(1, "agent needs working, waiting or done.")
    }
    let id = explicitID ?? (hook ? hookSessionID() : nil) ?? "default"
    let status = send { RuntimeCommand(action: .agent, request: $0, id: id, phase: phase) }
    finish(status, expectAwake: phase == "working" ? true : nil)
case "login":
    guard let value = args.first, ["on", "off"].contains(value) else { fail(1, "login needs on or off.") }
    let status = send { RuntimeCommand(action: .login, request: $0, phase: value) }
    print("Open at login: \(status.openAtLogin == true ? "on" : "off")")
    exit(status.openAtLogin == (value == "on") ? 0 : 3)
case "run":
    guard !passthrough.isEmpty else { fail(1, "run needs a command after --, for example: runtimectl run -- make test") }
    let id = "run-\(getpid())"
    let status = send { RuntimeCommand(action: .agent, request: $0, id: id, phase: "working", pid: getpid()) }
    if !status.awake { FileHandle.standardError.write(Data("runtimectl: not keeping awake: \(status.status)\n".utf8)) }
    let child = Process()
    child.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    child.arguments = passthrough
    do { try child.run() } catch { fail(1, "Couldn't run \(passthrough[0]): \(error.localizedDescription)") }
    signal(SIGINT, SIG_IGN)
    child.waitUntilExit()
    _ = send { RuntimeCommand(action: .agent, request: $0, id: id, phase: "done") }
    exit(child.terminationReason == .exit ? child.terminationStatus : 128 + child.terminationStatus)
case "hooks":
    let me = CommandLine.arguments[0].hasPrefix("/") ? CommandLine.arguments[0] : "runtimectl"
    func entry(_ phase: String) -> String {
        "[{\"hooks\": [{\"type\": \"command\", \"command\": \"\(me) agent \(phase) --hook\"}]}]"
    }
    print("""
    {
      "hooks": {
        "UserPromptSubmit": \(entry("working")),
        "Notification": \(entry("waiting")),
        "Stop": \(entry("done")),
        "SessionEnd": \(entry("done"))
      }
    }
    """)
default:
    fail(1, "Unknown command \"\(verb)\".\n\n" + usage)
}
