import SwiftUI

struct PopoverRootView: View {
    @Bindable var store: DevportStore
    let updater: AppUpdater
    @State private var showSearch = false
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        ZStack(alignment: .bottom) {
            // Translucent smoked macOS glass backdrop
            ZStack {
                GlassBackdrop(material: .hudWindow, blendingMode: .behindWindow)
                DevportTheme.smokeVeil
                RadialGradient(
                    colors: [DevportTheme.topSpecularGlow, Color.clear],
                    center: .topLeading,
                    startRadius: 10,
                    endRadius: 320
                )
            }
            .ignoresSafeArea()

            mainContent

            if let toast = store.toastMessage {
                Text(toast)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DevportTheme.textPrimary)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 6.5)
                    .background(DevportTheme.cardElevated, in: Capsule())
                    .overlay(
                        Capsule()
                            .strokeBorder(DevportTheme.emerald.opacity(0.45), lineWidth: 0.8)
                    )
                    .shadow(color: .black.opacity(0.45), radius: 10, y: 4)
                    .padding(.bottom, 14)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(width: 416, height: 580)
        .preferredColorScheme(.dark)
        .animation(.easeInOut(duration: 0.18), value: store.toastMessage)
        .background(WindowVisibilityObserver { isVisible in
            store.isPopoverVisible = isVisible
        })
    }

    private var mainContent: some View {
        VStack(spacing: 0) {
            headerBar
                .padding(.horizontal, 14)
                .padding(.top, 13)
                .padding(.bottom, 9)

            tabBar
                .padding(.horizontal, 14)
                .padding(.bottom, 9)

            if showSearch {
                searchBar
                    .padding(.horizontal, 14)
                    .padding(.bottom, 9)
            }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 11) {
                    if store.selectedTab == .disk {
                        DiskCleanupView(store: store)
                    } else if store.selectedTab == .agents {
                        AgentsView(store: store)
                    } else {
                        if store.selectedTab == .all {
                            let active = store.activeAgents
                            if !active.isEmpty {
                                sectionHeader(title: "ACTIVE AGENTS", count: active.count)
                                AgentGroupList(store: store, agents: active)
                            }
                        }

                        // Live memory sparkline + top consumers
                        if store.activeServiceCount > 0 {
                            MemoryGraphCard(
                                history: store.memoryHistory,
                                projectsMemoryBytes: store.totalProjectsMemoryBytes,
                                dockerMemoryBytes: store.totalDockerMemoryBytes,
                                totalCPUPercent: store.totalDevCPUPercent,
                                topConsumers: store.topMemoryConsumers
                            )
                        }

                        // Projects & Worktrees
                        if !store.filteredProjectGroups.isEmpty {
                            sectionHeader(
                                title: "PROJECTS & WORKTREES",
                                count: store.filteredProjectGroups.reduce(0) { $0 + $1.services.count }
                            )

                            VStack(spacing: 8) {
                                ForEach(store.filteredProjectGroups) { group in
                                    ProjectGroupCard(
                                        group: group,
                                        isCollapsed: store.collapsedGroupIDs.contains(group.id),
                                        busyServiceIDs: store.busyServiceIDs,
                                        onToggleCollapse: { store.toggleGroupCollapsed(group.id) },
                                        onRevealProject: { store.revealInFinder(path: group.rootPath) },
                                        onOpenPort: { store.openPort($0) },
                                        onCopyPort: { store.copyPortURL($0) },
                                        onRevealServiceFolder: { store.revealInFinder(path: $0.workingDirectory) },
                                        onStopService: { service, force in store.stopService(service, force: force) }
                                    )
                                }
                            }
                        }

                        // Docker & Dev Services
                        if !store.filteredDockerServices.isEmpty {
                            sectionHeader(
                                title: "DOCKER & DEV SERVICES",
                                count: store.filteredDockerServices.count
                            )

                            dockerCard
                        }

                        // Empty state when filtered or nothing running
                        if store.filteredProjectGroups.isEmpty && store.filteredDockerServices.isEmpty && store.filteredBackgroundServices.isEmpty {
                            emptyState
                        }

                        // Optional system / background listeners
                        if store.selectedTab == .all && !store.backgroundServices.isEmpty {
                            systemToggle
                        }
                        if !store.filteredBackgroundServices.isEmpty {
                            backgroundCard
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 14)
            }
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 7) {
                Circle()
                    .fill(store.activeServiceCount > 0 ? DevportTheme.emerald : DevportTheme.textMuted)
                    .frame(width: 7.5, height: 7.5)
                    .shadow(color: store.activeServiceCount > 0 ? DevportTheme.emerald.opacity(0.75) : .clear, radius: 4)

                Text("Devports")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(DevportTheme.textPrimary)

                Text("\(store.activePortCount) \(store.activePortCount == 1 ? "port" : "ports")")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(DevportTheme.cyan)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(DevportTheme.cyan.opacity(0.14), in: Capsule())
                    .overlay(
                        Capsule()
                            .strokeBorder(DevportTheme.cyan.opacity(0.32), lineWidth: 0.7)
                    )
            }

            Spacer()

            UpdateButton(updater: updater)

            // Search toggle
            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    showSearch.toggle()
                    if !showSearch {
                        store.searchQuery = ""
                    } else {
                        isSearchFocused = true
                    }
                }
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(showSearch ? DevportTheme.sky : DevportTheme.textSecondary)
                    .frame(width: 25, height: 25)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(showSearch ? DevportTheme.sky.opacity(0.16) : Color.clear)
                    )
            }
            .buttonStyle(.plain)
            .help("Filter ports, agents or projects")
            .accessibilityLabel("Search")

            // Refresh button
            RefreshButton(store: store)

            settingsMenu
        }
    }

    private var settingsMenu: some View {
        Menu {
            Picker("Menu bar shows", selection: Binding(get: { store.menuBarMode }, set: { store.setMenuBarMode($0) })) {
                ForEach(MenuBarDisplayMode.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            Toggle("Agent alerts", isOn: Binding(get: { store.agentNotificationsEnabled }, set: { _ in store.toggleAgentNotifications() }))
            Toggle("Launch at login", isOn: Binding(get: { store.launchAtLogin }, set: { _ in store.toggleLaunchAtLogin() }))
            Divider()
            if updater.isAvailable {
                Button("Check for Updates…") { updater.checkForUpdates() }
            }
            Button("Source Code on GitHub") {
                NSWorkspace.shared.open(URL(string: "https://github.com/Anikets08/devports")!)
            }
            Button("Quit Devports") { NSApplication.shared.terminate(nil) }
        } label: {
            Image(systemName: "gearshape")
                .font(.system(size: 11.5, weight: .semibold))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .foregroundStyle(DevportTheme.textSecondary)
        .frame(width: 25, height: 25)
        .help("Settings")
        .accessibilityLabel("Settings")
    }

    private var systemToggle: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.15)) { store.showBackgroundNoise.toggle() }
        } label: {
            HStack(spacing: 5) {
                Text("\(store.showBackgroundNoise ? "Hide" : "Show") \(store.backgroundServices.count) system and background listeners")
                Image(systemName: store.showBackgroundNoise ? "chevron.up" : "chevron.down")
                    .font(.system(size: 8.5, weight: .bold))
            }
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(DevportTheme.textMuted)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var tabBar: some View {
        HStack(spacing: 2) {
            ForEach(FilterTab.allCases) { tab in
                let isSelected = store.selectedTab == tab
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        store.selectedTab = tab
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(tab.rawValue)
                            .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? DevportTheme.textPrimary : DevportTheme.textSecondary)
                        if tab == .agents && store.menuBarWaitingAgents > 0 {
                            Text(String(store.menuBarWaitingAgents))
                                .font(.system(size: 9, weight: .bold, design: .rounded))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 5)
                                .background(DevportTheme.amber, in: Capsule())
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4.5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isSelected ? DevportTheme.cardElevated : Color.clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(isSelected ? DevportTheme.borderStrong : Color.clear, lineWidth: 0.6)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2.5)
        .background(DevportTheme.controlWell, in: RoundedRectangle(cornerRadius: 8.5, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                .strokeBorder(DevportTheme.border, lineWidth: 0.6)
        )
    }

    private var searchBar: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(DevportTheme.textMuted)
            TextField("Filter by project, branch, service, agent, or port…", text: $store.searchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(DevportTheme.textPrimary)
                .focused($isSearchFocused)

            if !store.searchQuery.isEmpty {
                Button {
                    store.searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(DevportTheme.textMuted)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(DevportTheme.controlWell)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(DevportTheme.borderStrong, lineWidth: 0.75)
        )
    }

    // MARK: - Sections

    private func sectionHeader(title: String, count: Int) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 9.5, weight: .bold))
                .tracking(0.9)
                .foregroundStyle(DevportTheme.textMuted)
            Spacer()
            Text(String(count))
                .font(.system(size: 10, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(DevportTheme.textMuted)
        }
        .padding(.horizontal, 3)
        .padding(.top, 2)
    }

    private var dockerCard: some View {
        VStack(spacing: 2) {
            ForEach(store.filteredDockerServices) { service in
                ServiceRowView(
                    service: service,
                    isBusy: store.busyServiceIDs.contains(service.id),
                    onOpenPort: { store.openPort($0) },
                    onCopyPort: { store.copyPortURL($0) },
                    onRevealFolder: { store.revealInFinder(path: service.workingDirectory) },
                    onStop: { force in store.stopService(service, force: force) },
                    onRestartDocker: service.isDocker ? { store.restartDockerService(service) } : nil
                )
            }
        }
        .padding(4)
        .glassCard(cornerRadius: 12)
    }

    private var backgroundCard: some View {
        VStack(spacing: 2) {
            ForEach(store.filteredBackgroundServices) { service in
                ServiceRowView(
                    service: service,
                    isBusy: store.busyServiceIDs.contains(service.id),
                    onOpenPort: { store.openPort($0) },
                    onCopyPort: { store.copyPortURL($0) },
                    onRevealFolder: { store.revealInFinder(path: service.workingDirectory) },
                    onStop: { force in store.stopService(service, force: force) },
                    onRestartDocker: nil
                )
            }
        }
        .padding(4)
        .glassCard(cornerRadius: 12, opacity: 0.72)
    }

    private var emptyState: some View {
        VStack(spacing: 7) {
            Image(systemName: "waveform.path.ecg")
                .font(.system(size: 22))
                .foregroundStyle(DevportTheme.textMuted)
            Text(store.searchQuery.isEmpty ? "No active dev servers found" : "No matches for \"\(store.searchQuery)\"")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(DevportTheme.textSecondary)
            Text("Start a frontend, backend, or Docker service and it will appear here automatically.")
                .font(.system(size: 11))
                .foregroundStyle(DevportTheme.textMuted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 270)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
    }
}

/// Own view so the `isRefreshing` toggles on every poll don't re-evaluate the whole popover
private struct RefreshButton: View {
    let store: DevportStore

    var body: some View {
        Button {
            Task {
                if store.selectedTab == .disk {
                    await store.scanDisk()
                } else if store.selectedTab == .agents {
                    await store.refreshAgents(reload: true)
                } else {
                    await store.refreshNow()
                }
            }
        } label: {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(store.isRefreshing ? DevportTheme.sky : DevportTheme.textSecondary)
                .opacity(store.isRefreshing ? 0.6 : 1.0)
                .frame(width: 25, height: 25)
        }
        .buttonStyle(.plain)
        .help("Refresh now")
    }
}

struct UpdateButton: View {
    let updater: AppUpdater

    var body: some View {
        if let version = updater.availableVersion {
            Button { updater.checkForUpdates() } label: {
                Text("Update available")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(DevportTheme.emerald, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("See what's new in Devports \(version)")
        }
    }
}
