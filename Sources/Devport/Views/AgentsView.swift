import SwiftUI

struct AgentsView: View {
    let store: DevportStore

    var body: some View {
        VStack(spacing: 9) {
            summaryCard

            if store.filteredAgents.isEmpty {
                emptyState
            } else {
                AgentGroupList(store: store, agents: store.filteredAgents)
            }
        }
    }

    private var summaryCard: some View {
        HStack(spacing: 14) {
            count(store.agents.count { $0.needsAttention }, "need you", DevportTheme.amber)
            count(store.agents.count { $0.status == .busy }, "working", DevportTheme.emerald)
            count(store.agents.count { $0.status == .idle }, "idle", DevportTheme.slate)
            Spacer()
            Text(DevportFormat.memory(store.agents.reduce(0) { $0 + $1.memoryBytes }))
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(DevportTheme.textPrimary)
                .help("Memory used by all agents")
            Button { store.toggleAgentNotifications() } label: {
                Image(systemName: store.agentNotificationsEnabled ? "bell.fill" : "bell.slash")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(store.agentNotificationsEnabled ? DevportTheme.amber : DevportTheme.textSecondary)
                    .frame(width: 25, height: 25)
                    .background(DevportTheme.cardElevated, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
            .help(store.agentNotificationsEnabled ? "Alerts are on" : "Notify me when an agent is waiting on me")
            .accessibilityLabel("Agent alerts")
            .accessibilityValue(store.agentNotificationsEnabled ? "On" : "Off")
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 9)
        .glassCard(cornerRadius: 13)
    }

    private func count(_ value: Int, _ label: String, _ tint: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(String(value))
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(value > 0 ? tint : DevportTheme.textMuted)
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(DevportTheme.textSecondary)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 7) {
            Image(systemName: "sparkles")
                .font(.system(size: 22))
                .foregroundStyle(DevportTheme.textMuted)
            Text(store.searchQuery.isEmpty ? "No agents running" : "No matches for \"\(store.searchQuery)\"")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(DevportTheme.textSecondary)
            Text("Claude Code, Codex and OpenCode sessions appear here automatically.")
                .font(.system(size: 11))
                .foregroundStyle(DevportTheme.textMuted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 270)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
    }
}

/// Agents under one card per project
struct AgentGroupList: View {
    let store: DevportStore
    let agents: [AgentSession]

    var body: some View {
        let groups = AgentGroup.grouped(agents)
        // Colors come from every agent, so a project looks the same in filtered lists
        let tints = DevportTheme.projectTints(AgentGroup.grouped(store.agents).map(\.name))
        VStack(spacing: 8) {
            ForEach(groups) { group in
                AgentGroupCard(store: store, group: group, tint: tints[group.name] ?? DevportTheme.sky)
            }
        }
    }
}

private struct AgentGroupCard: View {
    let store: DevportStore
    let group: AgentGroup
    let tint: Color

    private var collapseID: String { "agents:\(group.id)" }
    private var isCollapsed: Bool { store.collapsedGroupIDs.contains(collapseID) }

    var body: some View {
        VStack(spacing: 0) {
            Button { store.toggleGroupCollapsed(collapseID) } label: {
                HStack(spacing: 7) {
                    Image(systemName: group.isWorktree ? "arrow.triangle.branch" : "folder.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(tint)
                        .frame(width: 16)
                    Text(group.name)
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(DevportTheme.textPrimary)
                        .layoutPriority(1)
                    if let branch = group.branch {
                        Text(branch)
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(DevportTheme.textMuted)
                            .truncationMode(.middle)
                    }
                    Spacer(minLength: 6)
                    if isCollapsed {
                        Text("\(group.agents.count) \(group.agents.count == 1 ? "agent" : "agents")")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(DevportTheme.textSecondary)
                            .fixedSize()
                    }
                    Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(DevportTheme.textMuted)
                        .frame(width: 10)
                }
                .lineLimit(1)
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(group.path ?? group.name)

            if !isCollapsed {
                ForEach(group.agents) { agent in
                    AgentRowView(
                        agent: agent,
                        // The header already names the branch when the whole group shares it
                        showsBranch: group.branch == nil,
                        isFinished: store.finishedAgentIDs.contains(agent.id),
                        isBusy: store.busyServiceIDs.contains(agent.id),
                        onFocus: { store.focusAgent(agent) },
                        onReveal: { store.revealInFinder(path: agent.workingDirectory) },
                        onStop: { store.stopAgent(agent, force: $0) }
                    )
                }
            }
        }
        .padding(4)
        .glassCard(cornerRadius: 12)
    }
}

private struct AgentRowView: View {
    let agent: AgentSession
    let showsBranch: Bool
    let isFinished: Bool
    let isBusy: Bool
    let onFocus: () -> Void
    let onReveal: () -> Void
    let onStop: (Bool) -> Void

    @State private var isHovered = false

    private var isQuiet: Bool { agent.pid == nil || (agent.status == .idle && !isFinished) }

    private var statusText: String {
        if agent.pid == nil { return agent.status.isWaiting ? "Parked, waiting for input" : "Parked" }
        switch agent.status {
        case .waiting(let reason): return reason.map { "Needs you: \($0)" } ?? "Needs you"
        case .busy: return "Working"
        case .idle: return isFinished ? "Finished" : "Idle"
        case .running: return "Running"
        }
    }

    private var tint: Color {
        if agent.pid == nil { return DevportTheme.textMuted }
        switch agent.status {
        case .waiting: return DevportTheme.amber
        case .busy: return DevportTheme.emerald
        case .running: return DevportTheme.cyan
        case .idle: return isFinished ? DevportTheme.sky : DevportTheme.textMuted
        }
    }

    /// Plain idle agents stay on one line, so the ones doing something stand out
    private var detail: [String] {
        var parts: [String] = []
        if !isQuiet || agent.pid == nil { parts.append(statusText) }
        if agent.kind != .claude { parts.append(agent.kind.displayName) }
        if showsBranch, let branch = agent.gitContext?.branch { parts.append(branch) }
        return parts
    }

    var body: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(tint)
                .frame(width: 6.5, height: 6.5)
                .shadow(color: isQuiet ? .clear : tint.opacity(0.8), radius: 3)
                .frame(width: 16)

            Button(action: onFocus) {
                VStack(alignment: .leading, spacing: 1.5) {
                    Text(agent.name)
                        .font(.system(size: 12, weight: isQuiet ? .medium : .semibold))
                        .foregroundStyle(isQuiet ? DevportTheme.textSecondary : DevportTheme.textPrimary)
                    if !detail.isEmpty {
                        Text(detail.joined(separator: " · "))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(tint)
                    }
                }
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .allowsHitTesting(agent.pid != nil)

            trailing
        }
        .frame(minHeight: 22)
        .padding(.horizontal, 9)
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isHovered ? DevportTheme.cardHover : Color.clear)
        )
        .onHover { isHovered = $0 }
        .help(tooltip)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(agent.name), \(statusText)")
    }

    private var tooltip: String {
        [
            agent.name,
            statusText + (agent.statusSince.map { " for \(DevportFormat.age(since: $0))" } ?? ""),
            agent.pid.map { "\(agent.kind.displayName) · PID \($0)" },
            agent.pid == nil ? nil : "Click to open the app it's running in"
        ].compactMap { $0 }.joined(separator: "\n")
    }

    @ViewBuilder
    private var trailing: some View {
        if isBusy {
            ProgressView().controlSize(.mini)
        } else if isHovered {
            HStack(spacing: 4) {
                if agent.workingDirectory != nil {
                    actionIcon("folder", DevportTheme.sky, "Reveal in Finder", onReveal)
                }
                if agent.pid != nil {
                    actionIcon("xmark.circle.fill", DevportTheme.rose, agent.status == .idle ? "Stop agent" : "⌥-click to stop this agent") {
                        onStop(NSEvent.modifierFlags.contains(.option))
                    }
                }
            }
        } else {
            HStack(spacing: 8) {
                if let since = agent.statusSince {
                    Text(DevportFormat.age(since: since))
                        .foregroundStyle(DevportTheme.textMuted)
                }
                if agent.pid != nil {
                    Text(DevportFormat.memory(agent.memoryBytes))
                        .foregroundStyle(isQuiet ? DevportTheme.textSecondary : DevportTheme.textPrimary)
                        .frame(width: 52, alignment: .trailing)
                }
            }
            .font(.system(size: 10.5, weight: .medium))
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
        }
    }

    private func actionIcon(_ symbol: String, _ tint: Color, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 22, height: 22)
                .background(DevportTheme.cardElevated, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}
