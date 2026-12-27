import Foundation

struct DockerScanResult: Sendable {
    let services: [DevService]
    let publishedPorts: Set<Int>
    let isDockerAvailable: Bool
}

actor DockerScanner {
    private struct ContainerStat: Sendable {
        let cpuPercent: Double
        let memoryBytes: UInt64
    }

    private var cachedStats: [String: ContainerStat] = [:]
    private var lastStatsFetch: Date = .distantPast
    private var statsTask: Task<Void, Never>?
    private var retryUnavailableAfter: Date = .distantPast

    func scan(includeStats: Bool = true) async -> DockerScanResult {
        // While the daemon is down, only re-probe once a minute in the background
        if !includeStats && Date() < retryUnavailableAfter {
            return DockerScanResult(services: [], publishedPorts: [], isDockerAvailable: false)
        }
        guard let dockerPath = ShellRunner.resolveExecutable("docker") else {
            retryUnavailableAfter = Date().addingTimeInterval(60)
            return DockerScanResult(services: [], publishedPorts: [], isDockerAvailable: false)
        }

        let psFormat = "{{.ID}}\t{{.Names}}\t{{.Image}}\t{{.Ports}}\t{{.Label \"com.docker.compose.project\"}}\t{{.Label \"com.docker.compose.project.working_dir\"}}\t{{.Label \"com.docker.compose.service\"}}"

        guard let psOutput = await ShellRunner.run(
            executable: dockerPath,
            arguments: ["ps", "--format", psFormat],
            timeout: 3.0
        ), psOutput.exitCode == 0 else {
            retryUnavailableAfter = Date().addingTimeInterval(60)
            return DockerScanResult(services: [], publishedPorts: [], isDockerAvailable: false)
        }

        retryUnavailableAfter = .distantPast

        let lines = psOutput.stdout
            .split(whereSeparator: \.isNewline)
            .map(String.init)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }

        if lines.isEmpty {
            cachedStats = [:]
            return DockerScanResult(services: [], publishedPorts: [], isDockerAvailable: true)
        }

        // Only run `docker stats --no-stream` when explicitly requested (e.g. popover open)
        // or when cache is cold/older than 30s — it is the heaviest call for battery!
        let now = Date()
        let statsTTL: TimeInterval = includeStats ? 4.0 : 45.0
        if statsTask == nil && now.timeIntervalSince(lastStatsFetch) >= statsTTL {
            statsTask = Task { await self.refreshStats(dockerPath: dockerPath) }
        }
        // `docker stats` takes ~2s, so only the first fetch blocks; later scans use the last known values
        if cachedStats.isEmpty {
            await statsTask?.value
        }

        var services: [DevService] = []
        var publishedPorts: Set<Int> = []

        for line in lines {
            let cols = line.components(separatedBy: "\t")
            guard cols.count >= 4 else { continue }

            let containerID = cols[0].trimmingCharacters(in: .whitespaces)
            let name = cols[1].trimmingCharacters(in: .whitespaces)
            let image = cols[2].trimmingCharacters(in: .whitespaces)
            let portsRaw = cols[3].trimmingCharacters(in: .whitespaces)
            let composeProject = cols.count > 4 ? nonEmpty(cols[4]) : nil
            let composeWorkdir = cols.count > 5 ? nonEmpty(cols[5]) : nil
            let composeService = cols.count > 6 ? nonEmpty(cols[6]) : nil

            let ports = Self.parsePublishedPorts(portsRaw)
            for p in ports {
                publishedPorts.insert(p.port)
            }

            let stat = cachedStats[containerID]
            let role = ServiceClassifier.classifyDocker(name: name, image: image, service: composeService)
            let displayName = composeService ?? name
            let cleanImage = shortImageName(image)
            let subtitle: String
            if let composeProject {
                subtitle = "\(composeProject) · \(cleanImage)"
            } else {
                subtitle = cleanImage
            }

            services.append(
                DevService(
                    id: "docker-\(containerID)",
                    name: displayName,
                    subtitle: subtitle,
                    processName: cleanImage,
                    command: image,
                    role: role,
                    ports: ports,
                    pid: nil,
                    containerID: containerID,
                    workingDirectory: composeWorkdir,
                    gitContext: nil,
                    composeProject: composeProject,
                    memoryBytes: stat?.memoryBytes ?? 0,
                    cpuPercent: stat?.cpuPercent ?? 0,
                    isDocker: true,
                    isBackgroundNoise: false
                )
            )
        }

        services.sort { lhs, rhs in
            if lhs.memoryBytes != rhs.memoryBytes {
                return lhs.memoryBytes > rhs.memoryBytes
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }

        return DockerScanResult(services: services, publishedPorts: publishedPorts, isDockerAvailable: true)
    }

    private func refreshStats(dockerPath: String) async {
        let output = await ShellRunner.run(
            executable: dockerPath,
            arguments: ["stats", "--no-stream", "--format", "{{.ID}}\t{{.CPUPerc}}\t{{.MemUsage}}"],
            timeout: 4.0
        )
        if let output, output.exitCode == 0 {
            cachedStats = parseStats(output.stdout)
        }
        lastStatsFetch = Date()
        statsTask = nil
    }

    func stopContainer(id: String) async -> Bool {
        guard let dockerPath = ShellRunner.resolveExecutable("docker") else { return false }
        let out = await ShellRunner.run(executable: dockerPath, arguments: ["stop", id], timeout: 10.0)
        return out?.exitCode == 0
    }

    func restartContainer(id: String) async -> Bool {
        guard let dockerPath = ShellRunner.resolveExecutable("docker") else { return false }
        let out = await ShellRunner.run(executable: dockerPath, arguments: ["restart", id], timeout: 15.0)
        return out?.exitCode == 0
    }

    // MARK: - Parsing helpers

    static func parsePublishedPorts(_ raw: String) -> [PortBinding] {
        guard !raw.isEmpty else { return [] }
        var seen: Set<Int> = []
        var bindings: [PortBinding] = []

        for segment in raw.split(separator: ",") {
            let trimmed = segment.trimmingCharacters(in: .whitespaces)
            guard let arrowRange = trimmed.range(of: "->") else { continue }
            let hostSide = String(trimmed[..<arrowRange.lowerBound])
            guard let colonIndex = hostSide.lastIndex(of: ":") else { continue }
            let portText = String(hostSide[hostSide.index(after: colonIndex)...])
            let hostText = String(hostSide[..<colonIndex])

            // Handle port ranges like 8000-8002
            if let dash = portText.firstIndex(of: "-") {
                if let start = Int(portText[..<dash]), !seen.contains(start) {
                    seen.insert(start)
                    bindings.append(PortBinding(port: start, host: hostText, isDebugPort: false))
                }
            } else if let port = Int(portText), port > 0, !seen.contains(port) {
                seen.insert(port)
                bindings.append(PortBinding(port: port, host: hostText, isDebugPort: false))
            }
        }

        return bindings.sorted { $0.port < $1.port }
    }

    private func parseStats(_ stdout: String) -> [String: ContainerStat] {
        var map: [String: ContainerStat] = [:]
        for line in stdout.split(whereSeparator: \.isNewline) {
            let cols = String(line).components(separatedBy: "\t")
            guard cols.count >= 3 else { continue }
            let id = cols[0].trimmingCharacters(in: .whitespaces)
            let cpuStr = cols[1].trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "%", with: "")
            let cpu = Double(cpuStr) ?? 0

            let memParts = cols[2].components(separatedBy: "/")
            let usedStr = memParts.first?.trimmingCharacters(in: .whitespaces) ?? ""
            let bytes = Self.parseByteString(usedStr)

            map[id] = ContainerStat(cpuPercent: cpu, memoryBytes: bytes)
        }
        return map
    }

    static func parseByteString(_ input: String) -> UInt64 {
        let trimmed = input.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return 0 }

        var numberPart = ""
        var unitPart = ""
        for ch in trimmed {
            if ch.isNumber || ch == "." {
                numberPart.append(ch)
            } else if !ch.isWhitespace {
                unitPart.append(ch)
            }
        }

        guard let value = Double(numberPart) else { return 0 }
        let unit = unitPart.lowercased()

        let multiplier: Double
        switch unit {
        case "b": multiplier = 1
        case "kb", "k": multiplier = 1_000
        case "kib": multiplier = 1_024
        case "mb", "m": multiplier = 1_000_000
        case "mib": multiplier = 1_024 * 1_024
        case "gb", "g": multiplier = 1_000_000_000
        case "gib": multiplier = 1_024 * 1_024 * 1_024
        case "tb", "t": multiplier = 1_000_000_000_000
        case "tib": multiplier = 1_024 * 1_024 * 1_024 * 1_024
        default: multiplier = 1
        }

        return UInt64(max(0, value * multiplier))
    }

    private func shortImageName(_ image: String) -> String {
        let withoutDigest = image.split(separator: "@").first.map(String.init) ?? image
        let components = withoutDigest.split(separator: "/")
        return components.last.map(String.init) ?? withoutDigest
    }

    private func nonEmpty(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
