import Foundation

/// Finds running AI coding agents. Claude Code sessions come from `claude agents --json`, its
/// supported interface for reading session state; other agents are matched by process name.
actor AgentScanner {
    struct ClaudeSession: Equatable, Sendable {
        let sessionID: String
        let name: String?
        let cwd: String?
        let pid: Int32?
        let status: AgentStatus
    }

    private struct CPUSample {
        let nanoseconds: UInt64
        let timestamp: Date
    }

    private var claudeSessions: [ClaudeSession] = []
    private var previousCPU: [Int32: CPUSample] = [:]

    /// - Parameter reloadSessions: false only re-measures memory and CPU of the known sessions,
    ///   which avoids spawning the CLI on every popover tick.
    func scan(reloadSessions: Bool) async -> [AgentSession] {
        if reloadSessions, let fresh = await fetchClaudeSessions() {
            claudeSessions = fresh
        }

        var nextCPU: [Int32: CPUSample] = [:]
        var sessions: [AgentSession] = []

        for session in claudeSessions {
            if let pid = session.pid, !ProcessInspector.isAlive(pid: pid) { continue }
            sessions.append(makeSession(
                id: session.sessionID,
                kind: .claude,
                name: session.name,
                status: session.status,
                pid: session.pid,
                cwd: session.cwd,
                since: session.pid.flatMap(Self.statusSince(pid:)),
                nextCPU: &nextCPU
            ))
        }
        for (pid, kind) in Self.otherAgentProcesses() {
            sessions.append(makeSession(
                id: "pid-\(pid)",
                kind: kind,
                name: nil,
                status: .running,
                pid: pid,
                cwd: ProcessInspector.workingDirectory(for: pid),
                since: nil,
                nextCPU: &nextCPU
            ))
        }
        previousCPU = nextCPU

        return sessions.sorted { lhs, rhs in
            // Parked background sessions go last
            if (lhs.pid == nil) != (rhs.pid == nil) { return rhs.pid == nil }
            if lhs.status.sortOrder != rhs.status.sortOrder { return lhs.status.sortOrder < rhs.status.sortOrder }
            // Most recently active first
            if lhs.statusSince != rhs.statusSince {
                return (lhs.statusSince ?? .distantPast) > (rhs.statusSince ?? .distantPast)
            }
            return lhs.id < rhs.id
        }
    }

    private func makeSession(
        id: String, kind: AgentKind, name: String?, status: AgentStatus,
        pid: Int32?, cwd: String?, since: Date?, nextCPU: inout [Int32: CPUSample]
    ) -> AgentSession {
        var memory: UInt64 = 0
        var cpu: Double = 0
        if let pid {
            let usage = ProcessInspector.resourceUsage(for: pid)
            let now = Date()
            memory = usage.memoryBytes
            if let previous = previousCPU[pid], usage.cpuNanoseconds >= previous.nanoseconds {
                let wall = now.timeIntervalSince(previous.timestamp)
                if wall > 0.1 {
                    cpu = Double(usage.cpuNanoseconds - previous.nanoseconds) / 1_000_000_000 / wall * 100
                }
            }
            nextCPU[pid] = CPUSample(nanoseconds: usage.cpuNanoseconds, timestamp: now)
        }
        return AgentSession(
            id: id,
            kind: kind,
            name: name.flatMap { $0.isEmpty ? nil : $0 } ?? kind.displayName,
            status: status,
            pid: pid,
            workingDirectory: cwd,
            gitContext: GitWorktreeResolver.resolve(cwd: cwd),
            statusSince: since,
            memoryBytes: memory,
            cpuPercent: cpu
        )
    }

    // MARK: - Claude Code

    /// Nil when the CLI is missing or fails, so callers keep the last known sessions
    private func fetchClaudeSessions() async -> [ClaudeSession]? {
        guard let claude = ShellRunner.resolveExecutable("claude"),
              let output = await ShellRunner.run(executable: claude, arguments: ["agents", "--json"], timeout: 5.0),
              output.exitCode == 0 else { return nil }
        return Self.parseClaudeSessions(Data(output.stdout.utf8))
    }

    static func parseClaudeSessions(_ data: Data) -> [ClaudeSession]? {
        guard let entries = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return nil }
        return entries.compactMap { entry in
            guard let id = entry["sessionId"] as? String else { return nil }
            let status: AgentStatus
            switch (entry["status"] as? String, entry["state"] as? String) {
            case ("waiting", _): status = .waiting(reason: entry["waitingFor"] as? String)
            case ("busy", _): status = .busy
            case ("idle", _): status = .idle
            case (_, "blocked"): status = .waiting(reason: entry["waitingFor"] as? String)
            case (_, "working"): status = .busy
            case (_, "done"), (_, "failed"), (_, "stopped"): return nil
            default: status = .running
            }
            return ClaudeSession(
                sessionID: id,
                name: entry["name"] as? String,
                cwd: entry["cwd"] as? String,
                pid: (entry["pid"] as? NSNumber)?.int32Value,
                status: status
            )
        }
    }

    /// Best effort: when the status last changed is only in an undocumented file, so the UI must
    /// cope with this being nil
    private static func statusSince(pid: Int32) -> Date? {
        let path = AgentSessionWatcher.sessionsDirectory + "/\(pid).json"
        guard let data = FileManager.default.contents(atPath: path),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let milliseconds = json["statusUpdatedAt"] as? Double else { return nil }
        return Date(timeIntervalSince1970: milliseconds / 1000)
    }

    // MARK: - Other agents

    private static func otherAgentProcesses() -> [(Int32, AgentKind)] {
        ListeningSockets.allPIDs().compactMap { pid in
            let kind: AgentKind
            switch ListeningSockets.processName(pid) {
            case "codex": kind = .codex
            case "opencode": kind = .opencode
            default: return nil
            }
            return isHelper(commandLine: ProcessInspector.commandLine(for: pid).commandLine) ? nil : (pid, kind)
        }
    }

    /// Long-lived servers these tools run for their own UIs are not sessions
    static func isHelper(commandLine: String) -> Bool {
        let helperCommands: Set<Substring> = ["serve", "app-server", "mcp-server", "exec-server"]
        return commandLine.split(separator: " ").dropFirst().contains(where: helperCommands.contains)
    }
}
