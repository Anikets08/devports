import Foundation
import Testing
@testable import Devports

@Suite("Devport Core Tests")
struct DevportTests {
    @Test("Parses Docker published ports and deduplicates IPv4/IPv6")
    func parsesDockerPorts() {
        let raw = "0.0.0.0:4510->4510/tcp, [::]:4510->4510/tcp, 4511-4559/tcp, 0.0.0.0:4566->4566/tcp, [::]:4566->4566/tcp, 5678/tcp"
        let bindings = DockerScanner.parsePublishedPorts(raw)
        #expect(bindings.map(\.port) == [4510, 4566])
    }

    @Test("Parses Docker memory strings accurately")
    func parsesByteStrings() {
        #expect(DockerScanner.parseByteString("304.3MiB") == UInt64(304.3 * 1024 * 1024))
        #expect(DockerScanner.parseByteString("1.5GiB") == UInt64(1.5 * 1024 * 1024 * 1024))
        #expect(DockerScanner.parseByteString("512KiB") == 512 * 1024)
        #expect(DockerScanner.parseByteString("0B") == 0)
    }

    @Test("Classifies frontend, backend, app, database, and system noise")
    func classifiesServices() {
        let fe = ServiceClassifier.classifyProcess(
            processName: "node",
            commandLine: "node node_modules/.bin/vite --port 5173",
            cwd: "/Users/dev/project/frontend",
            gitContext: nil,
            ports: [5173]
        )
        #expect(fe.role == .frontend)
        #expect(!fe.isBackgroundNoise)

        let be = ServiceClassifier.classifyProcess(
            processName: "node",
            commandLine: "node -r dotenv/config -r ./dist/instrumentation.js dist/main.js",
            cwd: "/Users/dev/project/backend",
            gitContext: nil,
            ports: [3000, 9229]
        )
        #expect(be.role == .backend)
        #expect(!be.isBackgroundNoise)

        let app = ServiceClassifier.classifyProcess(
            processName: "node",
            commandLine: "node node_modules/.bin/expo start",
            cwd: "/Users/dev/project/mobile",
            gitContext: nil,
            ports: [8081]
        )
        #expect(app.role == .app)
        #expect(!app.isBackgroundNoise)

        let sys = ServiceClassifier.classifyProcess(
            processName: "ControlCenter",
            commandLine: "/System/Library/CoreServices/ControlCenter.app",
            cwd: "/",
            gitContext: nil,
            ports: [5000, 7000]
        )
        #expect(sys.role == .system)
        #expect(sys.isBackgroundNoise)

        let pg = ServiceClassifier.classifyDocker(
            name: "postgres",
            image: "postgis/postgis:16-3.4",
            service: "postgres"
        )
        #expect(pg == .database)
    }

    @Test("Resolves multi-repo worktree layout under shared feature workspace")
    func resolvesMultiRepoWorktree() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("devport-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let mainGitWorktreeDir = tmp.appendingPathComponent("Main/frontend/.git/worktrees/frontend6")
        try FileManager.default.createDirectory(at: mainGitWorktreeDir, withIntermediateDirectories: true)
        try "ref: refs/heads/feat/live-ports\n".write(
            to: mainGitWorktreeDir.appendingPathComponent("HEAD"),
            atomically: true,
            encoding: .utf8
        )

        let webDir = tmp.appendingPathComponent("Worktree/orbit-checkout/frontend/apps/web")
        try FileManager.default.createDirectory(at: webDir, withIntermediateDirectories: true)

        let dotGitFile = tmp.appendingPathComponent("Worktree/orbit-checkout/frontend/.git")
        try "gitdir: \(mainGitWorktreeDir.path)\n".write(to: dotGitFile, atomically: true, encoding: .utf8)

        let pkgJSON = webDir.appendingPathComponent("package.json")
        try "{\"name\": \"@orbit/web\"}\n".write(to: pkgJSON, atomically: true, encoding: .utf8)

        let ctx = GitWorktreeResolver.resolve(cwd: webDir.path)
        #expect(ctx != nil)
        #expect(ctx?.projectGroup == "orbit-checkout")
        #expect(ctx?.repoName == "frontend")
        #expect(ctx?.branch == "feat/live-ports")
        #expect(ctx?.isWorktree == true)
        #expect(ctx?.packageName == "web")
        #expect(ctx?.subpath == "apps/web")
    }

    @Test("Live host and docker scanners execute cleanly")
    func liveScanSmokeTest() async {
        let dockerScanner = DockerScanner()
        let portScanner = PortScanner()
        let dockerResult = await dockerScanner.scan()
        let hostServices = await portScanner.scan(dockerPublishedPorts: dockerResult.publishedPorts)

        #expect(hostServices.allSatisfy { !$0.ports.isEmpty })
    }

    @Test("Finds a listening socket in this process and ignores non-listening ones")
    func findsListeningSocket() throws {
        func boundSocket(listening: Bool) throws -> (fd: Int32, port: Int) {
            let fd = socket(AF_INET, SOCK_STREAM, 0)
            var addr = sockaddr_in()
            addr.sin_family = sa_family_t(AF_INET)
            addr.sin_addr.s_addr = inet_addr("127.0.0.1")
            var len = socklen_t(MemoryLayout<sockaddr_in>.size)
            let ok = withUnsafeMutablePointer(to: &addr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    bind(fd, $0, len) == 0 && getsockname(fd, $0, &len) == 0
                }
            }
            try #require(ok)
            if listening { try #require(listen(fd, 1) == 0) }
            return (fd, Int(UInt16(bigEndian: addr.sin_port)))
        }
        let open = try boundSocket(listening: true)
        let idle = try boundSocket(listening: false)
        defer { close(open.fd); close(idle.fd) }

        let ports = ListeningSockets.scan().first { $0.pid == getpid() }?.ports ?? []
        #expect(ports.first { $0.port == open.port }?.host == "127.0.0.1")
        #expect(!ports.contains { $0.port == idle.port })
    }

    @Test("Parses Claude Code session states and drops finished ones")
    func parsesClaudeSessions() throws {
        let json = """
        [{"sessionId":"a","name":"Fix login","cwd":"/tmp/x","pid":42,"kind":"interactive","status":"waiting","waitingFor":"permission prompt"},
         {"sessionId":"b","pid":43,"status":"busy","state":"working"},
         {"sessionId":"c","pid":44,"status":"idle"},
         {"sessionId":"d","kind":"background","state":"blocked"},
         {"sessionId":"e","kind":"background","state":"done"},
         {"sessionId":"f","pid":45,"status":"something-new"}]
        """
        let sessions = try #require(AgentScanner.parseClaudeSessions(Data(json.utf8)))
        #expect(sessions.map(\.sessionID) == ["a", "b", "c", "d", "f"])
        #expect(sessions.map(\.status) == [.waiting(reason: "permission prompt"), .busy, .idle, .waiting(reason: nil), .running])
        #expect(sessions.first?.pid == 42)
        #expect(AgentScanner.parseClaudeSessions(Data("not json".utf8)) == nil)
    }

    @Test("Agent changes ignore first sightings and repeated states")
    func detectsAgentChanges() {
        func agent(_ id: String, _ status: AgentStatus) -> AgentSession {
            AgentSession(id: id, kind: .claude, name: id, status: status, pid: 1, workingDirectory: nil,
                         gitContext: nil, statusSince: nil, memoryBytes: 0, cpuPercent: 0)
        }
        let old = [agent("asks", .busy), agent("ends", .busy), agent("stillAsking", .waiting(reason: "a")), agent("quiet", .idle)]
        let new = [agent("asks", .waiting(reason: nil)), agent("ends", .idle), agent("stillAsking", .waiting(reason: "b")),
                   agent("quiet", .idle), agent("firstSeen", .waiting(reason: nil))]
        let changes = AgentChanges(from: old, to: new)
        #expect(changes.startedWaiting.map(\.id) == ["asks"])
        #expect(changes.finishedIDs == ["ends"])
    }

    @Test("Groups agents by project, most urgent first, naming the branch only when shared")
    func groupsAgents() {
        func agent(_ id: String, _ root: String, _ branch: String) -> AgentSession {
            let git = GitContext(projectGroup: root, repoName: root, branch: branch, isWorktree: false, repoRoot: "/\(root)",
                                 workspaceRoot: "/\(root)", subpath: nil, packageName: nil)
            return AgentSession(id: id, kind: .claude, name: id, status: .idle, pid: 1, workingDirectory: "/\(root)",
                                gitContext: git, statusSince: nil, memoryBytes: 0, cpuPercent: 0)
        }
        let groups = AgentGroup.grouped([agent("1", "web", "a"), agent("2", "api", "main"), agent("3", "web", "b"), agent("4", "api", "main")])
        #expect(groups.map(\.name) == ["web", "api"])
        #expect(groups.map { $0.agents.map(\.id) } == [["1", "3"], ["2", "4"]])
        #expect(groups.map(\.branch) == [nil, "main"])
    }

    @Test("Agent helper servers are not treated as sessions")
    func ignoresAgentHelpers() {
        #expect(AgentScanner.isHelper(commandLine: "/opt/homebrew/bin/opencode serve --service"))
        #expect(AgentScanner.isHelper(commandLine: "codex app-server"))
        #expect(!AgentScanner.isHelper(commandLine: "codex --model gpt"))
    }

    @Test("Store holds background scans until the popover opens")
    @MainActor
    func publishesOnlyWhenPopoverVisible() async throws {
        let store = DevportStore()
        // Let the scan started by init finish, then run one of our own
        try await Task.sleep(for: .seconds(1))
        await store.refreshNow()
        #expect(store.memoryHistory.isEmpty)
        #expect(!store.isRefreshing)

        store.isPopoverVisible = true
        #expect(store.memoryHistory.count >= 1)
        store.isPopoverVisible = false
    }

    @Test("WorktreeDiskScanner identifies linked worktree and reclaimable cache")
    func scansWorktreeDiskCaches() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("devport-disk-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let mainGit = tmp.appendingPathComponent("main-repo/.git/worktrees/feat-a")
        try FileManager.default.createDirectory(at: mainGit, withIntermediateDirectories: true)
        try "ref: refs/heads/feat/disk-test\n".write(
            to: mainGit.appendingPathComponent("HEAD"),
            atomically: true,
            encoding: .utf8
        )

        let wtDir = tmp.appendingPathComponent("wt-feat-a")
        let nodeModules = wtDir.appendingPathComponent("node_modules")
        try FileManager.default.createDirectory(at: nodeModules, withIntermediateDirectories: true)
        try "gitdir: \(mainGit.path)\n".write(
            to: wtDir.appendingPathComponent(".git"),
            atomically: true,
            encoding: .utf8
        )

        // Write a 2 MB dummy cache file so it exceeds the 1 MB filter threshold
        let dummy = Data(repeating: 0xAB, count: 2 * 1024 * 1024)
        try dummy.write(to: nodeModules.appendingPathComponent("bundle.bin"))

        let scanner = WorktreeDiskScanner()
        let items = await scanner.scan(activePaths: [tmp.path], includeDefaultRoots: false)
        let matched = items.first(where: { $0.path == wtDir.standardizedFileURL.path })

        #expect(matched != nil)
        #expect(matched?.isWorktree == true)
        #expect(matched?.branch == "feat/disk-test")
        #expect(matched?.reclaimableBytes ?? 0 >= 1_048_576)
        #expect(matched?.caches.contains(where: { $0.name == "node_modules" }) == true)
    }

    @Test("A checkout counts as in use when something runs inside or above it")
    func diskItemInUse() {
        let item = WorktreeDiskItem(
            id: "/dev/app/frontend", name: "frontend", path: "/dev/app/frontend", mainRepoPath: nil, branch: nil,
            isWorktree: false, isDirty: false, isMerged: false, isActiveServer: false, lastModified: Date(),
            caches: [], groupName: "app", groupPath: "/dev/app"
        )
        #expect(item.isInUse(by: ["/dev/app/frontend"]))
        #expect(item.isInUse(by: ["/dev/app/frontend/packages/web"]))
        #expect(item.isInUse(by: ["/dev/app"]))
        #expect(!item.isInUse(by: ["/dev/app/frontend-v2", "/dev/other"]))
        #expect(!item.isInUse(by: []))
    }
}
