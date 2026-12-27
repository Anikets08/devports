import SwiftUI

struct ServiceRowView: View {
    let service: DevService
    let isBusy: Bool
    let onOpenPort: (PortBinding) -> Void
    let onCopyPort: (PortBinding) -> Void
    let onRevealFolder: () -> Void
    let onStop: (Bool) -> Void
    let onRestartDocker: (() -> Void)?

    @State private var isHovered = false
    @State private var hoveredPortID: String?

    private var visiblePorts: [PortBinding] {
        Array(service.ports.prefix(3))
    }

    var body: some View {
        HStack(spacing: 9) {
            // Crisp luminous glass role pill
            Text(service.role.shortBadge)
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .tracking(0.3)
                .foregroundStyle(service.role.tint)
                .frame(width: 31, height: 20)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(service.role.tint.opacity(0.20))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(service.role.tint.opacity(0.46), lineWidth: 0.8)
                )

            // Service name & runtime/subtitle
            VStack(alignment: .leading, spacing: 1.5) {
                Text(service.name)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(DevportTheme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                if let subtitle = service.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(DevportTheme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }

            Spacer(minLength: 4)

            // Port chips (no commas!)
            HStack(spacing: 4) {
                ForEach(visiblePorts) { binding in
                    portChip(binding)
                }
                if service.ports.count > visiblePorts.count {
                    Text("+\(service.ports.count - visiblePorts.count)")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(DevportTheme.textSecondary)
                }
            }

            // Trailing: live stats OR hover actions
            if isBusy {
                ProgressView()
                    .controlSize(.mini)
                    .frame(width: 64, alignment: .trailing)
            } else if isHovered {
                hoverActions
                    .frame(minWidth: 64, alignment: .trailing)
            } else {
                statsReadout
                    .frame(minWidth: 64, alignment: .trailing)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(isHovered ? DevportTheme.cardHover : Color.clear)
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
        .help(tooltipText)
    }

    private func portChip(_ binding: PortBinding) -> some View {
        let isChipHovered = hoveredPortID == binding.id
        let portLabel = ":\(String(binding.port))"

        return Button {
            if binding.isLikelyHTTP {
                onOpenPort(binding)
            } else {
                onCopyPort(binding)
            }
        } label: {
            Text(portLabel)
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(
                    binding.isDebugPort
                        ? DevportTheme.textMuted
                        : (isChipHovered ? service.role.tint : DevportTheme.textPrimary)
                )
                .padding(.horizontal, 6.5)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(
                            binding.isDebugPort
                                ? Color.white.opacity(0.05)
                                : (isChipHovered ? service.role.tint.opacity(0.22) : Color.white.opacity(0.09))
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(
                            binding.isDebugPort
                                ? Color.white.opacity(0.08)
                                : (isChipHovered ? service.role.tint.opacity(0.55) : DevportTheme.border),
                            lineWidth: 0.75
                        )
                )
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hoveredPortID = hovering ? binding.id : nil
        }
        .help(binding.isLikelyHTTP ? "Open http://localhost:\(String(binding.port))" : "Copy localhost:\(String(binding.port))")
    }

    private var statsReadout: some View {
        VStack(alignment: .trailing, spacing: 1.5) {
            Text(DevportFormat.memory(service.memoryBytes))
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(DevportTheme.textPrimary)

            if service.cpuPercent >= 0.5 {
                Text(DevportFormat.cpu(service.cpuPercent))
                    .font(.system(size: 9.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(service.cpuPercent >= 15 ? DevportTheme.amber : DevportTheme.textMuted)
            }
        }
    }

    private var hoverActions: some View {
        HStack(spacing: 4) {
            if let primary = service.primaryPort {
                actionIcon("doc.on.doc", tint: DevportTheme.textSecondary, help: "Copy URL") {
                    onCopyPort(primary)
                }
            }

            if let restart = onRestartDocker {
                actionIcon("arrow.clockwise", tint: DevportTheme.cyan, help: "Restart container") {
                    restart()
                }
            } else if service.workingDirectory != nil {
                actionIcon("folder", tint: DevportTheme.sky, help: "Reveal in Finder") {
                    onRevealFolder()
                }
            }

            actionIcon("xmark.circle.fill", tint: DevportTheme.rose, help: service.isDocker ? "Stop container" : "Stop process (⌥-click force kill)") {
                let force = NSEvent.modifierFlags.contains(.option)
                onStop(force)
            }
        }
    }

    private func actionIcon(
        _ systemName: String,
        tint: Color,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 21, height: 21)
                .background(DevportTheme.cardElevated, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(DevportTheme.border, lineWidth: 0.75)
                )
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private var tooltipText: String {
        var lines: [String] = []
        if let pid = service.pid {
            lines.append("PID \(String(pid)) · \(service.processName)")
        } else if let cid = service.containerID {
            lines.append("Container \(cid.prefix(12)) · \(service.processName)")
        }
        if let cwd = service.workingDirectory {
            lines.append(cwd)
        }
        if !service.command.isEmpty {
            lines.append(String(service.command.prefix(140)))
        }
        return lines.joined(separator: "\n")
    }
}
