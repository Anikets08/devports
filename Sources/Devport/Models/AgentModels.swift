import Foundation

enum AgentKind: String, Sendable, Hashable {
    case claude
    case codex
    case opencode

    var displayName: String {
        switch self {
        case .claude: return "Claude Code"
        case .codex: return "Codex"
        case .opencode: return "OpenCode"
        }
    }

    var shortBadge: String {
        switch self {
        case .claude: return "CC"
        case .codex: return "CDX"
        case .opencode: return "OC"
        }
    }
}

enum AgentStatus: Sendable, Hashable {
    /// Blocked on the user; the reason is e.g. "permission prompt"
    case waiting(reason: String?)
    case busy
    case idle
    /// The process is alive but its tool doesn't report a status
    case running

    var isWaiting: Bool {
        if case .waiting = self { return true }
        return false
    }

    var sortOrder: Int {
        switch self {
        case .waiting: return 0
        case .busy: return 1
        case .running: return 2
        case .idle: return 3
        }
    }
}

struct AgentSession: Identifiable, Hashable, Sendable {
    let id: String
    let kind: AgentKind
    let name: String
    let status: AgentStatus
    /// Nil for background sessions whose process isn't currently running
    let pid: Int32?
    let workingDirectory: String?
    let gitContext: GitContext?
    let statusSince: Date?
    let memoryBytes: UInt64
    let cpuPercent: Double

    /// The user is actually being held up by a live session, not one parked long ago
    var needsAttention: Bool { status.isWaiting && pid != nil }

    var locationLabel: String? {
        gitContext?.projectGroup ?? workingDirectory.map { URL(fileURLWithPath: $0).lastPathComponent }
    }
}

struct AgentChanges: Equatable {
    var startedWaiting: [AgentSession] = []
    var finishedIDs: Set<String> = []

    /// Sessions seen for the first time never count as changes, so launching the app stays quiet
    init(from old: [AgentSession], to new: [AgentSession]) {
        let previous = Dictionary(old.map { ($0.id, $0.status) }) { first, _ in first }
        for session in new {
            guard let before = previous[session.id] else { continue }
            if session.status.isWaiting && !before.isWaiting {
                startedWaiting.append(session)
            } else if session.status == .idle && before == .busy {
                finishedIDs.insert(session.id)
            }
        }
    }
}

struct AgentGroup: Identifiable {
    let id: String
    let name: String
    let path: String?
    let isWorktree: Bool
    /// Set only when every agent in the group is on the same branch
    let branch: String?
    let agents: [AgentSession]

    /// Keeps the incoming order, so the project with the most urgent agent comes first
    static func grouped(_ agents: [AgentSession]) -> [AgentGroup] {
        var order: [String] = []
        var members: [String: [AgentSession]] = [:]
        for agent in agents {
            let key = (agent.gitContext?.workspaceRoot ?? agent.workingDirectory ?? "").lowercased()
            if members[key] == nil { order.append(key) }
            members[key, default: []].append(agent)
        }
        return order.map { key in
            let agents = members[key] ?? []
            let branches = Set(agents.map { $0.gitContext?.branch })
            return AgentGroup(
                id: key,
                name: agents.first?.locationLabel ?? "Other",
                path: agents.first.flatMap { $0.gitContext?.workspaceRoot ?? $0.workingDirectory },
                isWorktree: agents.contains { $0.gitContext?.isWorktree == true },
                branch: branches.count == 1 ? branches.first ?? nil : nil,
                agents: agents
            )
        }
    }
}
