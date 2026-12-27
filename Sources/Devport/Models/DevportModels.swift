import Foundation
import SwiftUI

enum ServiceRole: String, CaseIterable, Sendable, Hashable {
    case frontend
    case backend
    case app
    case docker
    case database
    case tool
    case system

    var shortBadge: String {
        switch self {
        case .frontend: return "FE"
        case .backend: return "BE"
        case .app: return "APP"
        case .docker: return "SVC"
        case .database: return "DB"
        case .tool: return "DEV"
        case .system: return "SYS"
        }
    }

    var displayName: String {
        switch self {
        case .frontend: return "Frontend"
        case .backend: return "Backend"
        case .app: return "App"
        case .docker: return "Docker"
        case .database: return "Database"
        case .tool: return "Tool"
        case .system: return "System"
        }
    }

    var symbolName: String {
        switch self {
        case .frontend: return "globe"
        case .backend: return "server.rack"
        case .app: return "iphone"
        case .docker: return "shippingbox"
        case .database: return "cylinder.split.1x2"
        case .tool: return "wrench.and.screwdriver"
        case .system: return "gearshape"
        }
    }

    var tint: Color {
        switch self {
        case .frontend: return DevportTheme.sky
        case .backend: return DevportTheme.emerald
        case .app: return DevportTheme.violet
        case .docker: return DevportTheme.cyan
        case .database: return DevportTheme.amber
        case .tool: return DevportTheme.slate
        case .system: return DevportTheme.textMuted
        }
    }

    var sortOrder: Int {
        switch self {
        case .frontend: return 0
        case .app: return 1
        case .backend: return 2
        case .database: return 3
        case .docker: return 4
        case .tool: return 5
        case .system: return 6
        }
    }
}

struct PortBinding: Identifiable, Hashable, Sendable {
    let port: Int
    let host: String
    let isDebugPort: Bool

    var id: String { "\(host):\(port)" }

    var localhostURL: URL? {
        URL(string: "http://localhost:\(port)")
    }

    var isLikelyHTTP: Bool {
        if isDebugPort { return false }
        let nonHTTPPorts: Set<Int> = [5432, 5433, 3306, 6379, 6380, 27017, 1025, 5037, 5672, 9092, 11211, 22]
        return !nonHTTPPorts.contains(port)
    }
}

struct GitContext: Hashable, Sendable {
    let projectGroup: String
    let repoName: String
    let branch: String?
    let isWorktree: Bool
    let repoRoot: String
    let workspaceRoot: String
    let subpath: String?
    let packageName: String?
}

struct DevService: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let subtitle: String?
    let processName: String
    let command: String
    let role: ServiceRole
    let ports: [PortBinding]
    let pid: Int32?
    let containerID: String?
    let workingDirectory: String?
    let gitContext: GitContext?
    let composeProject: String?
    let memoryBytes: UInt64
    let cpuPercent: Double
    let isDocker: Bool
    let isBackgroundNoise: Bool

    var primaryPort: PortBinding? {
        ports.first(where: { !$0.isDebugPort }) ?? ports.first
    }

    var memoryMB: Double {
        Double(memoryBytes) / (1024.0 * 1024.0)
    }

    var openableURL: URL? {
        ports.first(where: { $0.isLikelyHTTP })?.localhostURL ?? primaryPort?.localhostURL
    }
}

struct ProjectGroup: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let branch: String?
    let isWorktree: Bool
    let rootPath: String?
    let services: [DevService]

    var totalMemoryBytes: UInt64 {
        services.reduce(0) { $0 + $1.memoryBytes }
    }

    var totalCPUPercent: Double {
        services.reduce(0) { $0 + $1.cpuPercent }
    }

    var totalPortCount: Int {
        services.reduce(0) { $0 + $1.ports.filter { !$0.isDebugPort }.count }
    }
}

struct MemorySample: Identifiable, Sendable {
    let id = UUID()
    let timestamp: Date
    let projectsMemoryMB: Double
    let dockerMemoryMB: Double
    let totalCPUPercent: Double

    var totalMemoryMB: Double {
        projectsMemoryMB + dockerMemoryMB
    }
}

enum FilterTab: String, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case agents = "Agents"
    case projects = "Projects"
    case docker = "Services"
    case disk = "Disk"

    var id: String { rawValue }
}

struct ReclaimableCache: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let path: String
    let sizeBytes: UInt64
}

struct WorktreeDiskItem: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let path: String
    let mainRepoPath: String?
    let branch: String?
    let isWorktree: Bool
    let isDirty: Bool
    let isMerged: Bool
    var isActiveServer: Bool
    let lastModified: Date
    var caches: [ReclaimableCache]
    /// The workspace this checkout belongs to, e.g. a feature folder holding frontend + backend
    let groupName: String
    let groupPath: String
    /// Caches exist but their size couldn't be read, so the total is incomplete
    var hasUnmeasuredCaches = false

    /// True when any of these working directories is inside this checkout, or contains it
    func isInUse(by activePaths: Set<String>) -> Bool {
        let own = path.lowercased()
        return activePaths.contains {
            let active = URL(fileURLWithPath: $0).standardizedFileURL.path.lowercased()
            return active == own || active.hasPrefix(own + "/") || own.hasPrefix(active + "/")
        }
    }

    var displayName: String { groupName == name ? name : "\(groupName) / \(name)" }

    /// Main repos below this are not worth listing; linked worktrees always are
    static let minimumMainRepoBytes: UInt64 = 25 * 1_048_576

    var reclaimableBytes: UInt64 {
        caches.reduce(0) { $0 + $1.sizeBytes }
    }

    var staleDays: Int {
        max(0, Calendar.current.dateComponents([.day], from: lastModified, to: Date()).day ?? 0)
    }

    var isStale: Bool {
        staleDays >= 7 && !isActiveServer
    }

    var canSafelyRemoveWorktree: Bool {
        isWorktree && !isDirty && !isActiveServer && mainRepoPath != nil
    }
}

struct DiskGroup: Identifiable {
    let id: String
    let name: String
    let items: [WorktreeDiskItem]

    var reclaimableBytes: UInt64 { items.reduce(0) { $0 + $1.reclaimableBytes } }

    static func grouped(_ items: [WorktreeDiskItem]) -> [DiskGroup] {
        Dictionary(grouping: items, by: \.groupPath)
            .map { DiskGroup(id: $0.key, name: $0.value[0].groupName, items: $0.value) }
            .sorted {
                $0.reclaimableBytes != $1.reclaimableBytes
                    ? $0.reclaimableBytes > $1.reclaimableBytes
                    : $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
    }
}

enum DevportFormat {
    static func memory(_ bytes: UInt64) -> String {
        let mb = Double(bytes) / (1024.0 * 1024.0)
        return memoryMB(mb)
    }

    static func memoryMB(_ mb: Double) -> String {
        if mb >= 1024 {
            return String(format: "%.2f GB", mb / 1024.0)
        } else if mb >= 100 {
            return String(format: "%.0f MB", mb)
        } else if mb >= 1 {
            return String(format: "%.1f MB", mb)
        } else if mb > 0 {
            return "<1 MB"
        } else {
            return "0 MB"
        }
    }

    static func compactMemoryMB(_ mb: Double) -> String {
        if mb >= 1024 {
            return String(format: "%.1fG", mb / 1024.0)
        } else {
            return String(format: "%.0fM", max(0, mb))
        }
    }

    /// Compact age like "now", "5m", "3h" or "4d"
    static func age(since date: Date, now: Date = Date()) -> String {
        let minutes = Int(max(0, now.timeIntervalSince(date)) / 60)
        if minutes < 1 { return "now" }
        if minutes < 60 { return "\(minutes)m" }
        if minutes < 24 * 60 { return "\(minutes / 60)h" }
        return "\(minutes / (24 * 60))d"
    }

    static func cpu(_ percent: Double) -> String {
        if percent < 0.1 {
            return "0%"
        } else if percent < 10 {
            return String(format: "%.1f%%", percent)
        } else {
            return String(format: "%.0f%%", percent)
        }
    }
}
