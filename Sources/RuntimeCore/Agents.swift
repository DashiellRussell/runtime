import Foundation

// Tracks Claude sessions reported over the command line. Any working session keeps the Mac
// awake; a session that stops reporting, or whose process has exited, is dropped.
struct AgentRegistry: Sendable, Equatable {
    struct Entry: Sendable, Equatable {
        var phase: AgentPhase
        var updated: TimeInterval
        var pid: Int32?
    }
    static let staleAfter: TimeInterval = 2 * 3600
    private(set) var entries: [String: Entry] = [:]

    mutating func report(_ id: String, _ phase: AgentPhase, at now: TimeInterval, pid: Int32? = nil) {
        if phase == .idle { entries[id] = nil; return }
        entries[id] = Entry(phase: phase, updated: now, pid: pid ?? entries[id]?.pid)
    }
    mutating func prune(at now: TimeInterval, alive: (Int32) -> Bool) {
        entries = entries.filter { _, entry in
            now - entry.updated < Self.staleAfter && (entry.pid.map(alive) ?? true)
        }
    }
    // nil when no session is active.
    var phase: AgentPhase? {
        if entries.values.contains(where: { $0.phase == .working }) { return .working }
        if entries.values.contains(where: { $0.phase == .waiting }) { return .waiting }
        return nil
    }
}
