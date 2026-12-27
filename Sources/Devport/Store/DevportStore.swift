import AppKit
import Foundation
import Observation
import ServiceManagement

@Observable
@MainActor
final class DevportStore {
    var projectGroups: [ProjectGroup] = []
    var dockerServices: [DevService] = []
    var backgroundServices: [DevService] = []
    var memoryHistory: [MemorySample] = []

    // Disk & Worktree Cleanup state (lazy on-demand scan)
    var diskItems: [WorktreeDiskItem] = []
    var isScanningDisk: Bool = false
    var hasScannedDisk: Bool = false
    var busyDiskIDs: Set<String> = []

    // AI coding agents
    private(set) var agents: [AgentSession] = []
    private(set) var finishedAgentIDs: Set<String> = []
    private(set) var menuBarWaitingAgents = 0
    private(set) var agentNotificationsEnabled = UserDefaults.standard.bool(forKey: "agentNotifications")

    var selectedTab: FilterTab = .all
    var searchQuery: String = ""
    var showBackgroundNoise: Bool = false
    var menuBarMode: MenuBarDisplayMode = .compact
    private(set) var menuBarPortCount = 0
    private(set) var menuBarMemoryText = ""
    var launchAtLogin: Bool = false
    var isDockerAvailable: Bool = false
    var isRefreshing: Bool = false
    var isPopoverVisible: Bool = false {
        didSet {
            if isPopoverVisible != oldValue {
                if isPopoverVisible {
                    publishPending()
                } else {
                    // Anything that finished has now been seen
                    finishedAgentIDs = []
                }
                startPolling()
            }
        }
    }
    var collapsedGroupIDs: Set<String> = []
    var busyServiceIDs: Set<String> = []
    var toastMessage: String?

    private let portScanner = PortScanner()
    private let dockerScanner = DockerScanner()
    private let diskScanner = WorktreeDiskScanner()
    private let agentScanner = AgentScanner()
    private let agentNotifier = AgentNotifier()
    @ObservationIgnored private var agentWatcher: AgentSessionWatcher?
    @ObservationIgnored private var latestAgents: [AgentSession]?
    @ObservationIgnored private var lastAgentReload: Date = .distantPast
    @ObservationIgnored private var isAgentScanInFlight = false
    @ObservationIgnored private var agentReloadQueued = false
    private var pollingTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var isScanInFlight = false
    private let maxHistoryPoints = 48

    private struct Snapshot {
        let projectGroups: [ProjectGroup]
        let dockerServices: [DevService]
        let backgroundServices: [DevService]
        let isDockerAvailable: Bool
    }

    // Background scans park their results here so the hidden popover isn't re-rendered
    @ObservationIgnored private var pendingSnapshot: Snapshot?
    @ObservationIgnored private var pendingSamples: [MemorySample] = []
    @ObservationIgnored private var isDisplayAsleep = false

    init() {
        if let saved = UserDefaults.standard.string(forKey: "menuBarMode"),
           let mode = MenuBarDisplayMode(rawValue: saved) {
            menuBarMode = mode
        }
        launchAtLogin = (SMAppService.mainApp.status == .enabled)
        observeDisplaySleep()
        agentWatcher = AgentSessionWatcher { [weak self] in
            Task { await self?.refreshAgents(reload: true) }
        }
        agentWatcher?.start()
        startPolling()
    }

    private func observeDisplaySleep() {
        let center = NSWorkspace.shared.notificationCenter
        for (name, asleep) in [(NSWorkspace.screensDidSleepNotification, true), (NSWorkspace.screensDidWakeNotification, false)] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.isDisplayAsleep = asleep
                    if asleep { self.pollingTask?.cancel() } else { self.startPolling() }
                }
            }
        }
    }

    func setMenuBarMode(_ mode: MenuBarDisplayMode) {
        menuBarMode = mode
        UserDefaults.standard.set(mode.rawValue, forKey: "menuBarMode")
    }

    func toggleLaunchAtLogin() {
        do {
            if launchAtLogin {
                try SMAppService.mainApp.unregister()
                launchAtLogin = false
                showToast("Launch at login disabled")
            } else {
                try SMAppService.mainApp.register()
                launchAtLogin = true
                showToast("Launch at login enabled")
            }
        } catch {
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
            showToast("Move Devports.app to /Applications first")
        }
    }

    func startPolling() {
        pollingTask?.cancel()
        guard !isDisplayAsleep else { return }
        pollingTask = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            await self.refreshAll()
            while !Task.isCancelled {
                // Fast live updates only while popover is open; ultra-low-energy when closed
                let interval: Duration
                if self.isPopoverVisible {
                    interval = .seconds(3) // 3s live graph
                } else if self.menuBarMode == .iconOnly {
                    interval = .seconds(60) // 60s when icon-only (near-zero battery)
                } else {
                    interval = .seconds(15) // 15s calm background refresh
                }
                // Tolerance lets macOS coalesce our wakeups with others
                try? await Task.sleep(for: interval, tolerance: interval / 10)
                if Task.isCancelled { break }
                if !self.isPopoverVisible { await self.refreshAgents() }
                // Skip background port scans while user is in iconOnly mode and popover is closed
                if !self.isPopoverVisible && self.menuBarMode == .iconOnly { continue }
                if self.isPopoverVisible { await self.refreshAll() } else { await self.refreshNow() }
            }
        }
    }

    private func refreshAll() async {
        async let ports: Void = refreshNow()
        async let agents: Void = refreshAgents()
        _ = await (ports, agents)
    }

    /// The session watcher drives reloads; the timed ones only cover changes it might miss
    func refreshAgents(reload: Bool = false) async {
        let maxAge: TimeInterval = isPopoverVisible ? 30 : 300
        let shouldReload = reload || Date().timeIntervalSince(lastAgentReload) >= maxAge
        // Without a reload there is only live memory/CPU to update, which nobody sees while closed
        guard shouldReload || isPopoverVisible else { return }
        guard !isAgentScanInFlight else {
            agentReloadQueued = agentReloadQueued || shouldReload
            return
        }
        isAgentScanInFlight = true
        if shouldReload { lastAgentReload = Date() }
        let scanned = await agentScanner.scan(reloadSessions: shouldReload)
        isAgentScanInFlight = false

        apply(agents: scanned)
        if agentReloadQueued {
            agentReloadQueued = false
            await refreshAgents(reload: true)
        }
    }

    private func apply(agents scanned: [AgentSession]) {
        if let previous = latestAgents {
            let changes = AgentChanges(from: previous, to: scanned)
            let resumed = finishedAgentIDs.filter { id in scanned.contains { $0.id == id && $0.status != .idle } }
            let finished = finishedAgentIDs.subtracting(resumed).union(changes.finishedIDs)
            if finished != finishedAgentIDs { finishedAgentIDs = finished }
            if agentNotificationsEnabled { changes.startedWaiting.forEach(agentNotifier.notifyWaiting) }
        }
        latestAgents = scanned

        let waiting = scanned.count { $0.needsAttention }
        if menuBarWaitingAgents != waiting { menuBarWaitingAgents = waiting }
        if isPopoverVisible && agents != scanned {
            agents = scanned
            syncDiskActivity()
        }
    }

    func refreshNow() async {
        guard !isScanInFlight else { return }
        isScanInFlight = true
        if isPopoverVisible { isRefreshing = true }
        defer {
            isScanInFlight = false
            if isRefreshing { isRefreshing = false }
        }

        let dockerResult = await dockerScanner.scan(includeStats: isPopoverVisible)
        let hostServices = await portScanner.scan(dockerPublishedPorts: dockerResult.publishedPorts)

        var projectsBuckets: [String: [DevService]] = [:]
        var localInfra: [DevService] = []
        var background: [DevService] = []

        for service in hostServices {
            if service.isBackgroundNoise {
                background.append(service)
            } else if service.gitContext != nil {
                let groupKey = service.gitContext!.workspaceRoot.lowercased()
                projectsBuckets[groupKey, default: []].append(service)
            } else if service.role == .database || service.role == .docker {
                localInfra.append(service)
            } else {
                let fallbackKey = service.workingDirectory?.lowercased() ?? "standalone-\(service.name.lowercased())"
                projectsBuckets[fallbackKey, default: []].append(service)
            }
        }

        let builtGroups: [ProjectGroup] = projectsBuckets.map { key, services in
            let sortedServices = services.sorted { lhs, rhs in
                if lhs.role.sortOrder != rhs.role.sortOrder {
                    return lhs.role.sortOrder < rhs.role.sortOrder
                }
                if lhs.memoryBytes != rhs.memoryBytes {
                    return lhs.memoryBytes > rhs.memoryBytes
                }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }

            let primaryGit = sortedServices.compactMap(\.gitContext).first
            let groupName = primaryGit?.projectGroup
                ?? sortedServices.first?.name
                ?? "Workspace"
            let branch = primaryGit?.branch
            let isWorktree = sortedServices.contains(where: { $0.gitContext?.isWorktree == true })
            let rootPath = primaryGit?.workspaceRoot ?? sortedServices.first?.workingDirectory

            return ProjectGroup(
                id: key,
                name: groupName,
                branch: branch,
                isWorktree: isWorktree,
                rootPath: rootPath,
                services: sortedServices
            )
        }
        .sorted { lhs, rhs in
            if lhs.totalMemoryBytes != rhs.totalMemoryBytes {
                return lhs.totalMemoryBytes > rhs.totalMemoryBytes
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }

        let combinedServices = (dockerResult.services + localInfra).sorted { lhs, rhs in
            if lhs.memoryBytes != rhs.memoryBytes {
                return lhs.memoryBytes > rhs.memoryBytes
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }

        let sortedBackground = background.sorted { lhs, rhs in
            if lhs.memoryBytes != rhs.memoryBytes {
                return lhs.memoryBytes > rhs.memoryBytes
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }

        let active = builtGroups.flatMap(\.services) + combinedServices
        let sample = MemorySample(
            timestamp: Date(),
            projectsMemoryMB: Double(builtGroups.reduce(0) { $0 + $1.totalMemoryBytes }) / (1024.0 * 1024.0),
            dockerMemoryMB: Double(combinedServices.reduce(0) { $0 + $1.memoryBytes }) / (1024.0 * 1024.0),
            totalCPUPercent: active.reduce(0) { $0 + $1.cpuPercent }
        )

        // Assign only on change: every write redraws the menu bar item
        let portCount = builtGroups.reduce(0) { $0 + $1.totalPortCount } + combinedServices.reduce(0) { $0 + $1.ports.count }
        let memoryText = sample.totalMemoryMB >= 1 ? DevportFormat.compactMemoryMB(sample.totalMemoryMB) : ""
        if menuBarPortCount != portCount { menuBarPortCount = portCount }
        if menuBarMemoryText != memoryText { menuBarMemoryText = memoryText }

        pendingSnapshot = Snapshot(
            projectGroups: builtGroups,
            dockerServices: combinedServices,
            backgroundServices: sortedBackground,
            isDockerAvailable: dockerResult.isDockerAvailable
        )
        pendingSamples = (pendingSamples + [sample]).suffix(maxHistoryPoints)
        if isPopoverVisible { publishPending() }
    }

    private func publishPending() {
        if let latestAgents, agents != latestAgents { agents = latestAgents }
        guard let snapshot = pendingSnapshot else { return }
        projectGroups = snapshot.projectGroups
        syncDiskActivity()
        dockerServices = snapshot.dockerServices
        backgroundServices = snapshot.backgroundServices
        isDockerAvailable = snapshot.isDockerAvailable
        memoryHistory = (memoryHistory + pendingSamples).suffix(maxHistoryPoints)
        pendingSnapshot = nil
        pendingSamples = []
    }

    // MARK: - Computed Metrics

    var allActiveDevServices: [DevService] {
        projectGroups.flatMap(\.services) + dockerServices
    }

    var totalProjectsMemoryBytes: UInt64 {
        projectGroups.reduce(0) { $0 + $1.totalMemoryBytes }
    }

    var totalDockerMemoryBytes: UInt64 {
        dockerServices.reduce(0) { $0 + $1.memoryBytes }
    }

    var totalDevMemoryBytes: UInt64 {
        totalProjectsMemoryBytes + totalDockerMemoryBytes
    }

    var totalDevMemoryMB: Double {
        Double(totalDevMemoryBytes) / (1024.0 * 1024.0)
    }

    var totalDevCPUPercent: Double {
        allActiveDevServices.reduce(0) { $0 + $1.cpuPercent }
    }

    var activeServiceCount: Int {
        allActiveDevServices.count
    }

    var activePortCount: Int {
        let projectPorts = projectGroups.reduce(0) { $0 + $1.totalPortCount }
        let dockerPorts = dockerServices.reduce(0) { $0 + $1.ports.count }
        return projectPorts + dockerPorts
    }

    var topMemoryConsumers: [DevService] {
        Array(
            allActiveDevServices
                .filter { $0.memoryBytes > 0 }
                .sorted { $0.memoryBytes > $1.memoryBytes }
                .prefix(4)
        )
    }

    // MARK: - Disk Cleanup Metrics & Actions

    var filteredDiskItems: [WorktreeDiskItem] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return diskItems }
        return diskItems.filter { item in
            item.displayName.lowercased().contains(query)
                || (item.branch?.lowercased().contains(query) ?? false)
                || item.caches.contains(where: { $0.name.lowercased().contains(query) })
        }
    }

    var totalReclaimableBytes: UInt64 {
        diskItems.reduce(0) { $0 + $1.reclaimableBytes }
    }

    var inactiveReclaimableBytes: UInt64 {
        diskItems.filter { !$0.isActiveServer }.reduce(0) { $0 + $1.reclaimableBytes }
    }

    var linkedWorktreeCount: Int {
        diskItems.filter(\.isWorktree).count
    }

    var staleWorktreeCount: Int {
        diskItems.filter { $0.isWorktree && ($0.isMerged || $0.isStale) }.count
    }

    func scanDiskIfNeeded() {
        if !hasScannedDisk && !isScanningDisk {
            Task { await scanDisk() }
        }
    }

    func scanDisk() async {
        guard !isScanningDisk else { return }
        isScanningDisk = true
        defer {
            isScanningDisk = false
            hasScannedDisk = true
        }

        diskItems = await diskScanner.scan(activePaths: activeDiskPaths)
        // Something may have started while the sizes were being measured
        syncDiskActivity()
    }

    private var activeDiskPaths: Set<String> {
        Set(
            projectGroups.compactMap(\.rootPath) +
            projectGroups.flatMap(\.services).compactMap(\.workingDirectory) +
            // Don't offer to clean dependencies out from under an agent that's mid-task
            agents.filter { $0.status != .idle }.compactMap(\.workingDirectory)
        )
    }

    /// Disk sizes are scanned rarely, but what's in use changes all the time
    private func syncDiskActivity() {
        let active = activeDiskPaths
        for index in diskItems.indices {
            let inUse = diskItems[index].isInUse(by: active)
            if diskItems[index].isActiveServer != inUse { diskItems[index].isActiveServer = inUse }
        }
    }

    func trashCaches(for item: WorktreeDiskItem) {
        guard !item.caches.isEmpty else { return }
        busyDiskIDs.insert(item.id)
        Task {
            let result = await diskScanner.trashCaches(item.caches)
            busyDiskIDs.remove(item.id)
            if !result.trashedIDs.isEmpty {
                showToast("Moved \(DevportFormat.memory(result.freedBytes)) to Trash")
                dropCaches(result.trashedIDs)
            } else {
                showToast("Could not move caches to Trash")
            }
        }
    }

    func trashSingleCache(_ cache: ReclaimableCache, in item: WorktreeDiskItem) {
        busyDiskIDs.insert(item.id)
        Task {
            let result = await diskScanner.trashCaches([cache])
            busyDiskIDs.remove(item.id)
            if !result.trashedIDs.isEmpty {
                showToast("Trashed \(cache.name) (\(DevportFormat.memory(result.freedBytes)))")
                dropCaches(result.trashedIDs)
            } else {
                showToast("Could not trash \(cache.name)")
            }
        }
    }

    func trashAllInactiveCaches() {
        syncDiskActivity()
        let inactiveCaches = diskItems.filter { !$0.isActiveServer }.flatMap(\.caches)
        guard !inactiveCaches.isEmpty else {
            showToast("No inactive caches to clean")
            return
        }
        isScanningDisk = true
        Task {
            let result = await diskScanner.trashCaches(inactiveCaches)
            isScanningDisk = false
            if !result.trashedIDs.isEmpty {
                showToast("Moved \(DevportFormat.memory(result.freedBytes)) to Trash")
                dropCaches(result.trashedIDs)
            } else {
                showToast("Nothing moved to Trash")
            }
        }
    }

    func removeWorktree(_ staleItem: WorktreeDiskItem) {
        syncDiskActivity()
        let item = diskItems.first { $0.id == staleItem.id } ?? staleItem
        guard item.canSafelyRemoveWorktree else {
            showToast(item.isDirty ? "Worktree has uncommitted changes" : "Stop active servers first")
            return
        }
        busyDiskIDs.insert(item.id)
        Task {
            let ok = await diskScanner.removeWorktree(item)
            busyDiskIDs.remove(item.id)
            showToast(ok ? "Removed worktree \(item.displayName)" : "Could not remove worktree")
            if ok { diskItems.removeAll { $0.id == item.id } }
        }
    }

    /// Updates the list in place after trashing, instead of re-measuring every repo
    private func dropCaches(_ ids: Set<String>) {
        diskItems = diskItems.compactMap { item in
            var item = item
            item.caches.removeAll { ids.contains($0.id) }
            let isWorthListing = item.isWorktree || item.reclaimableBytes >= WorktreeDiskItem.minimumMainRepoBytes
            return isWorthListing ? item : nil
        }
        .sorted { $0.reclaimableBytes > $1.reclaimableBytes }
    }

    // MARK: - Filtering

    var filteredProjectGroups: [ProjectGroup] {
        guard selectedTab == .all || selectedTab == .projects else { return [] }
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return projectGroups }

        return projectGroups.compactMap { group in
            let groupMatches = group.name.lowercased().contains(query)
                || (group.branch?.lowercased().contains(query) ?? false)
            if groupMatches { return group }

            let matchedServices = group.services.filter { matches($0, query: query) }
            guard !matchedServices.isEmpty else { return nil }
            return ProjectGroup(
                id: group.id,
                name: group.name,
                branch: group.branch,
                isWorktree: group.isWorktree,
                rootPath: group.rootPath,
                services: matchedServices
            )
        }
    }

    var filteredDockerServices: [DevService] {
        guard selectedTab == .all || selectedTab == .docker else { return [] }
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return dockerServices }
        return dockerServices.filter { matches($0, query: query) }
    }

    var filteredBackgroundServices: [DevService] {
        guard showBackgroundNoise && selectedTab == .all else { return [] }
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return backgroundServices }
        return backgroundServices.filter { matches($0, query: query) }
    }

    /// Agents worth showing outside their own tab: waiting on the user, working or just finished
    var activeAgents: [AgentSession] {
        filteredAgents.filter { $0.needsAttention || $0.status == .busy || finishedAgentIDs.contains($0.id) }
    }

    var filteredAgents: [AgentSession] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return agents }
        return agents.filter { agent in
            [agent.name, agent.kind.displayName, agent.locationLabel, agent.gitContext?.branch]
                .contains { $0?.lowercased().contains(query) == true }
        }
    }

    private func matches(_ service: DevService, query: String) -> Bool {
        if service.name.lowercased().contains(query) { return true }
        if service.processName.lowercased().contains(query) { return true }
        if service.subtitle?.lowercased().contains(query) == true { return true }
        if service.role.displayName.lowercased().contains(query) { return true }
        if service.composeProject?.lowercased().contains(query) == true { return true }
        if service.ports.contains(where: { String($0.port).contains(query) }) { return true }
        return false
    }

    // MARK: - Actions

    func toggleGroupCollapsed(_ id: String) {
        if collapsedGroupIDs.contains(id) {
            collapsedGroupIDs.remove(id)
        } else {
            collapsedGroupIDs.insert(id)
        }
    }

    func openPort(_ binding: PortBinding) {
        guard let url = binding.localhostURL else { return }
        NSWorkspace.shared.open(url)
    }

    func copyPortURL(_ binding: PortBinding) {
        let text = "http://localhost:\(binding.port)"
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        showToast("Copied \(text)")
    }

    func revealInFinder(path: String?) {
        guard let path, !path.isEmpty else { return }
        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: path)
    }

    func toggleAgentNotifications() {
        if agentNotificationsEnabled {
            setAgentNotifications(false)
            return
        }
        Task {
            if await agentNotifier.requestPermission() {
                setAgentNotifications(true)
                showToast("You'll be notified when an agent needs you")
            } else {
                showToast("Allow Devports in System Settings › Notifications")
            }
        }
    }

    private func setAgentNotifications(_ enabled: Bool) {
        agentNotificationsEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: "agentNotifications")
    }

    func focusAgent(_ agent: AgentSession) {
        guard let pid = agent.pid, AgentHost.activate(for: pid) else {
            showToast("Couldn't find the app running this agent")
            return
        }
    }

    func stopAgent(_ agent: AgentSession, force: Bool) {
        guard let pid = agent.pid else { return }
        // Stopping mid-turn loses work, so it takes a deliberate ⌥-click
        guard agent.status == .idle || force else {
            showToast("Not idle: ⌥-click to stop it anyway")
            return
        }
        busyServiceIDs.insert(agent.id)
        Task {
            let ok = ProcessInspector.terminate(pid: pid)
            showToast(ok ? "Stopped \(agent.name)" : "Could not stop PID \(pid)")
            try? await Task.sleep(for: .seconds(1))
            busyServiceIDs.remove(agent.id)
            await refreshAgents(reload: true)
        }
    }

    func stopService(_ service: DevService, force: Bool = false) {
        busyServiceIDs.insert(service.id)
        Task {
            if let containerID = service.containerID {
                let ok = await dockerScanner.stopContainer(id: containerID)
                showToast(ok ? "Stopped \(service.name)" : "Failed to stop \(service.name)")
            } else if let pid = service.pid {
                let ok = ProcessInspector.terminate(pid: pid, force: force)
                showToast(ok ? "Stopped \(service.name) (PID \(pid))" : "Could not stop PID \(pid)")
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
            busyServiceIDs.remove(service.id)
            await refreshNow()
        }
    }

    func restartDockerService(_ service: DevService) {
        guard let containerID = service.containerID else { return }
        busyServiceIDs.insert(service.id)
        Task {
            let ok = await dockerScanner.restartContainer(id: containerID)
            showToast(ok ? "Restarted \(service.name)" : "Failed to restart \(service.name)")
            try? await Task.sleep(nanoseconds: 500_000_000)
            busyServiceIDs.remove(service.id)
            await refreshNow()
        }
    }

    func showToast(_ message: String) {
        toastTask?.cancel()
        toastMessage = message
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if !Task.isCancelled {
                toastMessage = nil
            }
        }
    }
}
