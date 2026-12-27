import SwiftUI

struct DiskCleanupView: View {
    @Bindable var store: DevportStore
    @State private var isConfirmingClean = false

    var body: some View {
        VStack(spacing: 11) {
            summaryCard

            if store.isScanningDisk && store.diskItems.isEmpty {
                scanningPlaceholder
            } else if store.filteredDiskItems.isEmpty {
                emptyDiskState
            } else {
                let tints = DevportTheme.projectTints(store.diskItems.map(\.groupName))
                VStack(spacing: 8) {
                    ForEach(DiskGroup.grouped(store.filteredDiskItems)) { group in
                        groupCard(group, tint: tints[group.name] ?? DevportTheme.sky)
                    }
                }
            }
        }
        .onAppear {
            store.scanDiskIfNeeded()
        }
    }

    private func groupCard(_ group: DiskGroup, tint: Color) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: group.items.contains(where: \.isWorktree) ? "arrow.triangle.branch" : "folder.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 16)
                Text(group.name)
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(DevportTheme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 6)
                if group.items.count > 1 {
                    Text(DevportFormat.memory(group.reclaimableBytes))
                        .font(.system(size: 11.5, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(DevportTheme.textPrimary)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)

            ForEach(group.items) { item in
                DiskItemRow(
                    item: item,
                    isBusy: store.busyDiskIDs.contains(item.id),
                    onTrashAllCaches: { store.trashCaches(for: item) },
                    onTrashSingleCache: { cache in store.trashSingleCache(cache, in: item) },
                    onRemoveWorktree: { store.removeWorktree(item) },
                    onReveal: { store.revealInFinder(path: item.path) }
                )
            }
        }
        .padding(4)
        .glassCard(cornerRadius: 12)
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("RECLAIMABLE DISK")
                        .font(.system(size: 9.5, weight: .bold))
                        .tracking(0.9)
                        .foregroundStyle(DevportTheme.textMuted)

                    HStack(alignment: .center, spacing: 8) {
                        Text(DevportFormat.memory(store.totalReclaimableBytes))
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(DevportTheme.textPrimary)

                        if store.isScanningDisk {
                            ProgressView()
                                .controlSize(.mini)
                        }
                    }
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 5) {
                    Button {
                        if isConfirmingClean {
                            isConfirmingClean = false
                            store.trashAllInactiveCaches()
                        } else {
                            isConfirmingClean = true
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "trash")
                                .font(.system(size: 10, weight: .semibold))
                            Text(isConfirmingClean ? "Move \(DevportFormat.memory(store.inactiveReclaimableBytes)) to Trash?" : "Clean Inactive")
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        .foregroundStyle(store.inactiveReclaimableBytes > 0 ? DevportTheme.amber : DevportTheme.textMuted)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(store.inactiveReclaimableBytes > 0 ? DevportTheme.amber.opacity(0.16) : Color.white.opacity(0.05))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(store.inactiveReclaimableBytes > 0 ? DevportTheme.amber.opacity(0.42) : DevportTheme.border, lineWidth: 0.75)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(store.inactiveReclaimableBytes == 0 || store.isScanningDisk)
                    .task(id: isConfirmingClean) {
                        guard isConfirmingClean else { return }
                        try? await Task.sleep(for: .seconds(4))
                        if !Task.isCancelled { isConfirmingClean = false }
                    }
                    .help("Move build caches of inactive projects/worktrees to macOS Trash")

                    Text(isConfirmingClean ? "Click again to confirm" : "Moves safely to Trash")
                        .font(.system(size: 9.5))
                        .foregroundStyle(DevportTheme.textMuted)
                }
            }

            HStack(spacing: 12) {
                statChip(color: DevportTheme.violet, label: "\(String(store.linkedWorktreeCount)) worktrees")
                statChip(color: DevportTheme.amber, label: "\(String(store.staleWorktreeCount)) stale/merged")
                Spacer()
                Button {
                    Task { await store.scanDisk() }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text("Rescan")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(DevportTheme.sky)
                }
                .buttonStyle(.plain)
                .disabled(store.isScanningDisk)
            }
        }
        .padding(13)
        .glassCard(cornerRadius: 13)
    }

    private func statChip(color: Color, label: String) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(DevportTheme.textSecondary)
        }
    }

    private var scanningPlaceholder: some View {
        VStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text("Scanning git worktrees & build caches…")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(DevportTheme.textSecondary)
            Text("Checking node_modules, .next, .venv, target, .build, and DerivedData")
                .font(.system(size: 10.5))
                .foregroundStyle(DevportTheme.textMuted)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 34)
    }

    private var emptyDiskState: some View {
        VStack(spacing: 7) {
            Image(systemName: "sparkles")
                .font(.system(size: 22))
                .foregroundStyle(DevportTheme.emerald)
            Text("Disk looks clean!")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(DevportTheme.textPrimary)
            Text("No heavy build caches or stale git worktrees found in your dev folders.")
                .font(.system(size: 11))
                .foregroundStyle(DevportTheme.textMuted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 260)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
    }
}

private struct DiskItemRow: View {
    let item: WorktreeDiskItem
    let isBusy: Bool
    let onTrashAllCaches: () -> Void
    let onTrashSingleCache: (ReclaimableCache) -> Void
    let onRemoveWorktree: () -> Void
    let onReveal: () -> Void

    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .top, spacing: 8) {
                HStack(spacing: 6) {
                    if item.name != item.groupName {
                        Text(item.name)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(DevportTheme.textPrimary)
                            .fixedSize()
                    }
                    if let branch = item.branch, !branch.isEmpty {
                        Text(branch)
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(DevportTheme.textMuted)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    statusBadge.fixedSize()
                }
                .frame(minHeight: 22)

                Spacer(minLength: 4)

                if isBusy {
                    ProgressView()
                        .controlSize(.mini)
                } else if isHovered {
                    HStack(spacing: 4) {
                        actionButton("folder", tint: DevportTheme.sky, help: "Reveal in Finder", action: onReveal)

                        if !item.caches.isEmpty {
                            actionButton("trash", tint: DevportTheme.amber, help: "Move caches to Trash", action: onTrashAllCaches)
                        }

                        if item.canSafelyRemoveWorktree {
                            actionButton("xmark.bin.fill", tint: DevportTheme.rose, help: "Remove clean git worktree", action: onRemoveWorktree)
                        }
                    }
                } else {
                    sizeLabel.frame(minHeight: 22)
                }
            }

            if !item.caches.isEmpty {
                // Clickable cache chips (click any chip to move that specific cache to Trash)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(item.caches.prefix(5)) { cache in
                            Button {
                                onTrashSingleCache(cache)
                            } label: {
                                HStack(spacing: 4) {
                                    Text(cache.name)
                                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                        .foregroundStyle(DevportTheme.textSecondary)
                                    Text(DevportFormat.memory(cache.sizeBytes))
                                        .font(.system(size: 9.5, weight: .semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(DevportTheme.textPrimary)
                                }
                                .padding(.horizontal, 6.5)
                                .padding(.vertical, 3)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(Color.white.opacity(0.07))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .strokeBorder(DevportTheme.border, lineWidth: 0.65)
                                )
                            }
                            .buttonStyle(.plain)
                            .help("Click to move \(cache.name) to Trash")
                        }
                    }
                }
            }
        }
        .padding(.leading, 32)
        .padding(.trailing, 9)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isHovered ? DevportTheme.cardHover : Color.clear)
        )
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
        .help(item.path)
    }

    @ViewBuilder
    private var sizeLabel: some View {
        if item.hasUnmeasuredCaches && item.caches.isEmpty {
            Text("Couldn't measure")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(DevportTheme.rose)
                .help("Rescan to try again")
        } else if item.caches.isEmpty {
            Text("No caches")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(DevportTheme.textMuted)
        } else {
            Text((item.hasUnmeasuredCaches ? "≥ " : "") + DevportFormat.memory(item.reclaimableBytes))
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(item.reclaimableBytes >= 500 * 1_048_576 ? DevportTheme.amber : DevportTheme.textPrimary)
        }
    }

    @ViewBuilder
    private var statusBadge: some View {
        if item.isActiveServer {
            pill("Active", color: DevportTheme.emerald)
        } else if item.isDirty {
            pill("Uncommitted", color: DevportTheme.rose)
        } else if item.isMerged {
            pill("Merged", color: DevportTheme.cyan)
        } else if item.isStale {
            pill("\(String(item.staleDays))d old", color: DevportTheme.amber)
        }
    }

    private func pill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 8.5, weight: .bold))
            .foregroundStyle(color)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(color.opacity(0.16), in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(color.opacity(0.38), lineWidth: 0.65)
            )
    }

    private func actionButton(_ icon: String, tint: Color, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 22, height: 22)
                .background(DevportTheme.cardElevated, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(DevportTheme.border, lineWidth: 0.7)
                )
        }
        .buttonStyle(.plain)
        .help(help)
    }
}
