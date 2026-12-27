import Foundation

actor PortScanner {
    private struct CPUSample {
        let cpuNanoseconds: UInt64
        let timestamp: Date
    }

    private var previousCPU: [Int32: CPUSample] = [:]

    func scan(dockerPublishedPorts: Set<Int>) -> [DevService] {
        let now = Date()
        var nextCPU: [Int32: CPUSample] = [:]
        var services: [DevService] = []

        for entry in ListeningSockets.scan() {
            let pid = entry.pid
            // Skip our own app if it ever opens a port
            if pid == ProcessInfo.processInfo.processIdentifier { continue }

            // Deduplicate OrbStack / Docker proxy host ports when Docker container info already covers them
            let lowerProc = entry.name.lowercased()
            let isContainerRuntimeProxy = lowerProc.hasPrefix("orbstack")
                || lowerProc.contains("docker")
                || lowerProc.contains("vpnkit")

            var filteredPorts = entry.ports
            if isContainerRuntimeProxy && !dockerPublishedPorts.isEmpty {
                filteredPorts = filteredPorts.filter { !dockerPublishedPorts.contains($0.port) }
                if filteredPorts.isEmpty {
                    continue
                }
            }

            let snapshot = ProcessInspector.inspect(pid: pid)
            var effectiveCwd = snapshot.cwd
            if effectiveCwd == nil || effectiveCwd == "/" {
                if snapshot.parentPID > 1 {
                    effectiveCwd = ProcessInspector.workingDirectory(for: snapshot.parentPID)
                }
            }

            // Compute live CPU % from delta
            var cpuPercent: Double = 0
            if let prev = previousCPU[pid] {
                let wallSec = now.timeIntervalSince(prev.timestamp)
                if wallSec > 0.1 && snapshot.totalCPUNanoseconds >= prev.cpuNanoseconds {
                    let deltaCPU = Double(snapshot.totalCPUNanoseconds - prev.cpuNanoseconds) / 1_000_000_000.0
                    cpuPercent = min(100.0 * Double(ProcessInfo.processInfo.activeProcessorCount), (deltaCPU / wallSec) * 100.0)
                }
            }
            nextCPU[pid] = CPUSample(cpuNanoseconds: snapshot.totalCPUNanoseconds, timestamp: now)

            let gitContext = GitWorktreeResolver.resolve(cwd: effectiveCwd)
            let portNumbers = filteredPorts.map(\.port)
            let classification = ServiceClassifier.classifyProcess(
                processName: entry.name,
                commandLine: snapshot.commandLine,
                cwd: effectiveCwd,
                gitContext: gitContext,
                ports: portNumbers
            )

            let sortedPorts = filteredPorts.sorted { lhs, rhs in
                if lhs.isDebugPort != rhs.isDebugPort {
                    return !lhs.isDebugPort
                }
                return lhs.port < rhs.port
            }

            services.append(
                DevService(
                    id: "pid-\(pid)",
                    name: classification.displayName,
                    subtitle: classification.subtitle,
                    processName: entry.name,
                    command: snapshot.commandLine.isEmpty ? entry.name : snapshot.commandLine,
                    role: classification.role,
                    ports: sortedPorts,
                    pid: pid,
                    containerID: nil,
                    workingDirectory: effectiveCwd,
                    gitContext: gitContext,
                    composeProject: nil,
                    memoryBytes: snapshot.memoryBytes,
                    cpuPercent: cpuPercent,
                    isDocker: false,
                    isBackgroundNoise: classification.isBackgroundNoise
                )
            )
        }

        previousCPU = nextCPU
        return services
    }
}
