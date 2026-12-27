import SwiftUI

struct ProjectGroupCard: View {
    let group: ProjectGroup
    let isCollapsed: Bool
    let busyServiceIDs: Set<String>
    let onToggleCollapse: () -> Void
    let onRevealProject: () -> Void
    let onOpenPort: (PortBinding) -> Void
    let onCopyPort: (PortBinding) -> Void
    let onRevealServiceFolder: (DevService) -> Void
    let onStopService: (DevService, Bool) -> Void

    @State private var isHeaderHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            // Project / Worktree header
            HStack(alignment: .top, spacing: 7) {
                Button(action: onToggleCollapse) {
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(DevportTheme.textMuted)
                            .frame(width: 10, height: 16)

                        Image(systemName: group.isWorktree ? "arrow.triangle.branch" : "folder.fill")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(group.isWorktree ? DevportTheme.violet : DevportTheme.sky)
                            .frame(height: 16)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(group.name)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(DevportTheme.textPrimary)
                                .lineLimit(1)
                                .truncationMode(.middle)

                            if let branch = group.branch, !branch.isEmpty, branch != group.name {
                                HStack(spacing: 4) {
                                    Circle()
                                        .fill(DevportTheme.violet.opacity(0.85))
                                        .frame(width: 4.5, height: 4.5)
                                    Text(branch)
                                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                                        .foregroundStyle(DevportTheme.violet.opacity(0.95))
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                .padding(.horizontal, 6.5)
                                .padding(.vertical, 2)
                                .background(DevportTheme.violet.opacity(0.16), in: Capsule())
                                .overlay(
                                    Capsule()
                                        .strokeBorder(DevportTheme.violet.opacity(0.36), lineWidth: 0.7)
                                )
                            }
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer(minLength: 6)

                HStack(spacing: 6) {
                    if isHeaderHovered, group.rootPath != nil {
                        Button(action: onRevealProject) {
                            Image(systemName: "arrow.up.forward.square")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(DevportTheme.sky)
                        }
                        .buttonStyle(.plain)
                        .help("Reveal project in Finder")
                    }

                    Text(DevportFormat.memory(group.totalMemoryBytes))
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(DevportTheme.textSecondary)
                }
                .padding(.top, 1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .onHover { hovering in
                isHeaderHovered = hovering
            }

            if !isCollapsed {
                Rectangle()
                    .fill(Color.white.opacity(0.06))
                    .frame(height: 0.75)
                    .padding(.horizontal, 10)

                VStack(spacing: 2) {
                    ForEach(group.services) { service in
                        ServiceRowView(
                            service: service,
                            isBusy: busyServiceIDs.contains(service.id),
                            onOpenPort: onOpenPort,
                            onCopyPort: onCopyPort,
                            onRevealFolder: { onRevealServiceFolder(service) },
                            onStop: { force in onStopService(service, force) },
                            onRestartDocker: nil
                        )
                    }
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 4)
            }
        }
        .glassCard(cornerRadius: 12)
    }
}
