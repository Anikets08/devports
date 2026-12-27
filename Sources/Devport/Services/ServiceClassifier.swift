import Foundation

enum ServiceClassifier {
    private static let systemProcesses: Set<String> = [
        "rapportd", "controlcenter", "airplayxpchelper", "airplay receiver", "mdnsresponder",
        "sharingd", "identityservicesd", "apsd", "remoted", "windowserver",
        "logioptionsplus_agent", "logimgrdaemon", "bluetoothd", "kernel_task",
        "launchd", "trustd", "nsurlsessiond", "cloudd", "bird", "fileproviderd",
        "syncdefaultsd", "spotify", "discord", "slack", "raycast", "dropbox",
        "onedrive", "figma_agent", "adobe", "creative cloud"
    ]

    private static let editorAndToolProcesses: Set<String> = [
        "claude", "agy", "t3 code", "t3", "code helper", "cursor", "windsurf",
        "zed", "adb", "orbstack", "docker", "com.docker.backend", "vpnkit",
        "limactl", "colima", "ssh", "sshd"
    ]

    private static let databaseKeywords: [String] = [
        "postgres", "postgis", "mysql", "mariadb", "redis", "valkey",
        "mongo", "mongodb", "clickhouse", "elasticsearch", "opensearch",
        "cockroach", "cassandra", "memcached", "qdrant", "meilisearch",
        "typesense", "neo4j", "surreal", "duckdb"
    ]

    private static let infraKeywords: [String] = [
        "localstack", "mailpit", "mailhog", "inngest", "rabbitmq", "kafka",
        "nats", "temporal", "minio", "traefik", "nginx", "caddy", "envoy",
        "prometheus", "grafana", "jaeger", "otel", "zipkin", "wiremock",
        "hasura", "kong", "keycloak", "vault"
    ]

    private static let appKeywords: [String] = [
        "metro", "react-native", "expo", "flutter", "electron", "tauri",
        "capacitor", "ionic", "/mobile", "/ios", "/android", "storybook"
    ]

    private static let frontendKeywords: [String] = [
        "vite", "next", "nuxt", "remix", "astro", "webpack", "parcel",
        "turbopack", "react-scripts", "svelte", "angular", "docusaurus",
        "gatsby", "rspack", "esbuild", "/frontend", "/web", "/admin",
        "/dashboard", "/portal", "/client", "/ui", "front-end"
    ]

    private static let backendKeywords: [String] = [
        "nest", "express", "fastify", "hono", "koa", "uvicorn", "gunicorn",
        "fastapi", "flask", "django", "manage.py", "rails", "puma", "spring",
        "go run", "cargo", "actix", "axum", "trpc", "graphql", "apollo",
        "instrumentation", "prisma", "/backend", "/api", "/server", "/worker",
        "back-end", "graphql"
    ]

    static let debugPorts: Set<Int> = [9229, 9222, 9230, 5858, 5005]

    static func classifyProcess(
        processName: String,
        commandLine: String,
        cwd: String?,
        gitContext: GitContext?,
        ports: [Int]
    ) -> (role: ServiceRole, isBackgroundNoise: Bool, displayName: String, subtitle: String?) {
        let lowerProc = processName.lowercased()
        let lowerCmd = commandLine.lowercased()
        let lowerCwd = (cwd ?? "").lowercased()
        let combined = "\(lowerProc) \(lowerCmd) \(lowerCwd) \(gitContext?.packageName?.lowercased() ?? "") \(gitContext?.repoName.lowercased() ?? "")"

        // 1. Check macOS / desktop system background processes
        if systemProcesses.contains(where: { lowerProc.hasPrefix($0) || lowerProc == $0 }) {
            return (.system, true, processName, nil)
        }

        // 2. Check editor / AI / container runtime internal processes
        if editorAndToolProcesses.contains(where: { lowerProc.hasPrefix($0) || lowerProc == $0 }) {
            return (.tool, true, processName, nil)
        }

        // 3. Check hidden dot-directory local helpers (e.g. ~/.local/share/...)
        let isHiddenTool = cwd.map { GitWorktreeResolver.isHiddenOrSystemPath($0) } ?? false
        if isHiddenTool {
            let folder = cwd.map { URL(fileURLWithPath: $0).lastPathComponent } ?? processName
            return (.tool, true, folder, processName)
        }

        // 4. Classify real dev services
        let role: ServiceRole
        if databaseKeywords.contains(where: { combined.contains($0) }) {
            role = .database
        } else if infraKeywords.contains(where: { combined.contains($0) }) {
            role = .docker
        } else if appKeywords.contains(where: { combined.contains($0) }) {
            role = .app
        } else if frontendKeywords.contains(where: { combined.contains($0) }) {
            role = .frontend
        } else if backendKeywords.contains(where: { combined.contains($0) }) {
            role = .backend
        } else if ports.contains(8081) && lowerProc.contains("node") {
            role = .app
        } else if ports.contains(where: { [3000, 3001, 4173, 5173, 5174, 4200, 8080].contains($0) }) && lowerProc.contains("node") {
            role = .frontend
        } else if gitContext != nil {
            role = .backend
        } else {
            // Unknown non-project process with high ephemeral port
            let onlyEphemeral = !ports.isEmpty && ports.allSatisfy { $0 >= 49152 }
            return (.tool, onlyEphemeral, processName, nil)
        }

        let (displayName, subtitle) = deriveDisplayName(
            processName: processName,
            commandLine: commandLine,
            cwd: cwd,
            gitContext: gitContext,
            role: role
        )
        return (role, false, displayName, subtitle)
    }

    static func classifyDocker(
        name: String,
        image: String,
        service: String?
    ) -> ServiceRole {
        let combined = "\(name) \(image) \(service ?? "")".lowercased()
        if databaseKeywords.contains(where: { combined.contains($0) }) {
            return .database
        }
        return .docker
    }

    private static func deriveDisplayName(
        processName: String,
        commandLine: String,
        cwd: String?,
        gitContext: GitContext?,
        role: ServiceRole
    ) -> (name: String, subtitle: String?) {
        let runtimeHint = detectRuntimeHint(processName: processName, commandLine: commandLine)

        if let git = gitContext {
            // Prefer package.json name or subpath leaf (e.g., "admin" for apps/admin)
            if let pkg = git.packageName, !pkg.isEmpty {
                let sub = buildSubtitle(runtime: runtimeHint, repo: git.repoName, subpath: git.subpath, chosenName: pkg)
                return (pkg, sub)
            }
            if let subpath = git.subpath, !subpath.isEmpty {
                let leaf = subpath.split(separator: "/").last.map(String.init) ?? subpath
                let sub = buildSubtitle(runtime: runtimeHint, repo: git.repoName, subpath: subpath, chosenName: leaf)
                return (leaf, sub)
            }
            let sub = buildSubtitle(runtime: runtimeHint, repo: nil, subpath: nil, chosenName: git.repoName)
            return (git.repoName, sub)
        }

        if let cwd {
            let folder = URL(fileURLWithPath: cwd).lastPathComponent
            if !folder.isEmpty && folder != "/" {
                return (folder, runtimeHint ?? processName)
            }
        }

        return (processName, runtimeHint)
    }

    private static func buildSubtitle(runtime: String?, repo: String?, subpath: String?, chosenName: String) -> String? {
        var parts: [String] = []
        if let runtime { parts.append(runtime) }
        if let subpath, !subpath.isEmpty, subpath != chosenName {
            parts.append(subpath)
        } else if let repo, repo.lowercased() != chosenName.lowercased() {
            parts.append(repo)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private static func detectRuntimeHint(processName: String, commandLine: String) -> String? {
        let lower = commandLine.lowercased()
        if lower.contains("next") { return "Next.js" }
        if lower.contains("vite") { return "Vite" }
        if lower.contains("astro") { return "Astro" }
        if lower.contains("remix") { return "Remix" }
        if lower.contains("nuxt") { return "Nuxt" }
        if lower.contains("expo") { return "Expo" }
        if lower.contains("metro") || lower.contains("react-native") { return "Metro" }
        if lower.contains("nest") { return "NestJS" }
        if lower.contains("uvicorn") { return "Uvicorn" }
        if lower.contains("fastapi") { return "FastAPI" }
        if lower.contains("django") || lower.contains("manage.py") { return "Django" }
        if lower.contains("rails") || lower.contains("puma") { return "Rails" }
        if lower.contains("storybook") { return "Storybook" }
        if lower.contains("bun") { return "Bun" }
        if lower.contains("deno") { return "Deno" }
        if processName.lowercased().hasPrefix("python") { return "Python" }
        if processName.lowercased() == "node" { return "Node" }
        if processName.lowercased() == "ruby" { return "Ruby" }
        return nil
    }
}
