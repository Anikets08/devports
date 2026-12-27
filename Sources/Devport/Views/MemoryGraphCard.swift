import Charts
import SwiftUI

struct MemoryGraphCard: View {
    let history: [MemorySample]
    let projectsMemoryBytes: UInt64
    let dockerMemoryBytes: UInt64
    let totalCPUPercent: Double
    let topConsumers: [DevService]
    @State private var showBreakdown = true

    private var totalBytes: UInt64 {
        projectsMemoryBytes + dockerMemoryBytes
    }

    private var maxChartMB: Double {
        let peak = history.map(\.totalMemoryMB).max() ?? 100
        return max(128, peak * 1.28)
    }

    private var maxConsumerBytes: UInt64 {
        max(1, topConsumers.first?.memoryBytes ?? 1)
    }

    private var cpuTint: Color {
        if totalCPUPercent >= 45 { return DevportTheme.rose }
        if totalCPUPercent >= 15 { return DevportTheme.amber }
        return DevportTheme.emerald
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            // Top numeric readout
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("LIVE MEMORY")
                        .font(.system(size: 9.5, weight: .bold))
                        .tracking(0.9)
                        .foregroundStyle(DevportTheme.textMuted)

                    HStack(alignment: .center, spacing: 8) {
                        Text(DevportFormat.memory(totalBytes))
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(DevportTheme.textPrimary)

                        HStack(spacing: 4) {
                            Image(systemName: "cpu")
                                .font(.system(size: 9.5, weight: .semibold))
                            Text(DevportFormat.cpu(totalCPUPercent))
                                .font(.system(size: 10.5, weight: .semibold))
                                .monospacedDigit()
                        }
                        .foregroundStyle(cpuTint)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(cpuTint.opacity(0.14), in: Capsule())
                        .overlay(
                            Capsule()
                                .strokeBorder(cpuTint.opacity(0.32), lineWidth: 0.75)
                        )
                    }
                }

                Spacer()

                // Category legend pills
                VStack(alignment: .trailing, spacing: 4) {
                    legendPill(
                        color: DevportTheme.emerald,
                        label: "Apps",
                        value: DevportFormat.memory(projectsMemoryBytes)
                    )
                    legendPill(
                        color: DevportTheme.cyan,
                        label: "Services",
                        value: DevportFormat.memory(dockerMemoryBytes)
                    )
                }
            }

            // Live Swift Chart sparkline inside recessed chart well
            VStack(spacing: 4) {
                HStack {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(DevportTheme.cyan)
                            .frame(width: 5, height: 5)
                            .shadow(color: DevportTheme.cyan.opacity(0.8), radius: 3)
                        Text("Total")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(DevportTheme.textMuted)
                    }
                    HStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 1)
                            .fill(DevportTheme.emerald.opacity(0.85))
                            .frame(width: 8, height: 1.5)
                        Text("Apps")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(DevportTheme.textMuted)
                    }
                    Spacer()
                    if history.count >= 2 {
                        Text("Peak \(DevportFormat.memoryMB(maxChartMB))")
                            .font(.system(size: 9.5, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(DevportTheme.textMuted)
                    }
                }

                if history.count >= 2 {
                    Chart {
                        RuleMark(y: .value("Mid", maxChartMB * 0.5))
                            .lineStyle(StrokeStyle(lineWidth: 0.6, dash: [3, 4]))
                            .foregroundStyle(Color.white.opacity(0.08))

                        ForEach(Array(history.enumerated()), id: \.element.id) { index, sample in
                            AreaMark(
                                x: .value("Tick", index),
                                y: .value("Total MB", sample.totalMemoryMB)
                            )
                            .interpolationMethod(.catmullRom)
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [
                                        DevportTheme.cyan.opacity(0.32),
                                        DevportTheme.emerald.opacity(0.10),
                                        DevportTheme.emerald.opacity(0.0)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )

                            LineMark(
                                x: .value("Tick", index),
                                y: .value("Total MB", sample.totalMemoryMB)
                            )
                            .interpolationMethod(.catmullRom)
                            .lineStyle(StrokeStyle(lineWidth: 2.0, lineCap: .round))
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [DevportTheme.emerald, DevportTheme.cyan, DevportTheme.sky],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )

                            LineMark(
                                x: .value("Tick", index),
                                y: .value("Apps MB", sample.projectsMemoryMB),
                                series: .value("Series", "Apps")
                            )
                            .interpolationMethod(.catmullRom)
                            .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [3, 3]))
                            .foregroundStyle(DevportTheme.emerald.opacity(0.85))
                        }

                        if let last = history.last {
                            PointMark(
                                x: .value("Tick", history.count - 1),
                                y: .value("Total MB", last.totalMemoryMB)
                            )
                            .symbolSize(26)
                            .foregroundStyle(DevportTheme.sky)
                        }
                    }
                    .chartXAxis(.hidden)
                    .chartYAxis(.hidden)
                    .chartYScale(domain: 0...maxChartMB)
                    .frame(height: 56)
                } else {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.mini)
                        Text("Sampling live memory…")
                            .font(.system(size: 11))
                            .foregroundStyle(DevportTheme.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(DevportTheme.controlWell)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.09), lineWidth: 0.75)
            )

            // Top consumers proportional bars
            if !topConsumers.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            showBreakdown.toggle()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text("TOP CONSUMERS")
                                .font(.system(size: 9.5, weight: .bold))
                                .tracking(0.8)
                                .foregroundStyle(DevportTheme.textMuted)
                            Spacer()
                            Image(systemName: showBreakdown ? "chevron.up" : "chevron.down")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(DevportTheme.textMuted)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if showBreakdown {
                        VStack(spacing: 6) {
                            ForEach(topConsumers) { service in
                                consumerRow(service)
                            }
                        }
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(13)
        .glassCard(cornerRadius: 13)
    }

    private func legendPill(color: Color, label: String, value: String) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 6.5, height: 6.5)
                .shadow(color: color.opacity(0.65), radius: 3)
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(DevportTheme.textSecondary)
            Text(value)
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(DevportTheme.textPrimary)
        }
    }

    private func consumerRow(_ service: DevService) -> some View {
        let ratio = min(1.0, max(0.06, Double(service.memoryBytes) / Double(maxConsumerBytes)))
        let share = totalBytes > 0 ? (Double(service.memoryBytes) / Double(totalBytes)) * 100 : 0

        return HStack(spacing: 8) {
            Circle()
                .fill(service.role.tint)
                .frame(width: 6.5, height: 6.5)
                .shadow(color: service.role.tint.opacity(0.5), radius: 2)

            Text(service.name)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(DevportTheme.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: 96, alignment: .leading)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.07))
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [service.role.tint.opacity(0.75), service.role.tint],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(6, geo.size.width * ratio))
                }
            }
            .frame(height: 5.5)

            Text(DevportFormat.memory(service.memoryBytes))
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(DevportTheme.textPrimary)
                .frame(width: 54, alignment: .trailing)

            Text(String(format: "%.0f%%", share))
                .font(.system(size: 10, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(DevportTheme.textMuted)
                .frame(width: 34, alignment: .trailing)
        }
    }
}
