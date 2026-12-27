import Foundation

actor WorktreeDiskScanner {
    static let cacheDirectoryNames: Set<String> = [
        "node_modules",
        ".next",
        ".nuxt",
        ".turbo",
        ".vite",
        ".parcel-cache",
        ".svelte-kit",
        ".venv",
        "venv",
        "target",
        ".build",
        "Pods"
    ]

    private static let skipDescentNames: Set<String> = cacheDirectoryNames.union([
        ".git", "dist", "build", "out", "coverage", "__pycache__", ".cache", "Library", ".Trash"
    ])

    func scan(activePaths: Set<String>, includeDefaultRoots: Bool = true) async -> [WorktreeDiskItem] {
        let roots = discoverSearchRoots(extraPaths: activePaths, includeDefaults: includeDefaultRoots)
        let repoPaths = discoverGitRepositories(in: roots)

        // Find all reclaimable cache dirs inside each repo (up to depth 3 inside monorepos)
        var cachesByRepo: [String: [String]] = [:]
        var allCachePaths: [String] = []

        for repo in repoPaths {
            let found = findCacheDirectories(in: repo, maxDepth: 3)
            cachesByRepo[repo] = found
            allCachePaths.append(contentsOf: found)
        }

        let derivedDataPath = NSHomeDirectory() + "/Library/Developer/Xcode/DerivedData"
        let includeDerivedData = includeDefaultRoots && FileManager.default.fileExists(atPath: derivedDataPath)
        if includeDerivedData { allCachePaths.append(derivedDataPath) }

        // Measure sizes with parallel `du -sk` calls (APFS-accurate allocated blocks)
        let sizesByPath = await measureDirectorySizes(paths: allCachePaths)

        let normalizedActive = Set(activePaths.map { URL(fileURLWithPath: $0).standardizedFileURL.path.lowercased() })
        let metaByRepo = await Self.concurrentMap(repoPaths) { await Self.inspectGitMetadata(repoPath: $0) }
        var items: [WorktreeDiskItem] = []

        for (repoPath, meta) in zip(repoPaths, metaByRepo) {
            let cachePaths = cachesByRepo[repoPath] ?? []
            let caches: [ReclaimableCache] = cachePaths.compactMap { path in
                guard let bytes = sizesByPath[path] else { return nil }
                // Skip tiny < 1 MB caches so the list stays focused on real disk hogs
                guard bytes >= 1_048_576 else { return nil }
                let rel = relativeDisplayName(from: repoPath, to: path)
                return ReclaimableCache(id: path, name: rel, path: path, sizeBytes: bytes)
            }
            .sorted { $0.sizeBytes > $1.sizeBytes }

            let lowerRepo = repoPath.lowercased()
            let isActive = normalizedActive.contains { active in
                active == lowerRepo || active.hasPrefix(lowerRepo + "/") || lowerRepo.hasPrefix(active + "/")
            }

            // Include every linked worktree (even if caches were already cleaned) OR any main repo with >= 25 MB reclaimable
            let totalReclaimable = caches.reduce(0) { $0 + $1.sizeBytes }
            let hasUnmeasured = cachePaths.contains { sizesByPath[$0] == nil }
            if !meta.isWorktree && !hasUnmeasured && totalReclaimable < WorktreeDiskItem.minimumMainRepoBytes {
                continue
            }

            // Same grouping as the Projects and Agents tabs
            let context = GitWorktreeResolver.resolve(cwd: repoPath)
            let repoName = URL(fileURLWithPath: repoPath).lastPathComponent

            items.append(
                WorktreeDiskItem(
                    id: repoPath,
                    name: repoName,
                    path: repoPath,
                    mainRepoPath: meta.mainRepoPath,
                    branch: meta.branch,
                    isWorktree: meta.isWorktree,
                    isDirty: meta.isDirty,
                    isMerged: meta.isMerged,
                    isActiveServer: isActive,
                    lastModified: meta.lastModified,
                    caches: caches,
                    groupName: context?.projectGroup ?? repoName,
                    groupPath: context?.workspaceRoot ?? repoPath,
                    hasUnmeasuredCaches: hasUnmeasured
                )
            )
        }

        // Also check Xcode DerivedData if it exists and is >= 100 MB
        if includeDerivedData {
            if let ddBytes = sizesByPath[derivedDataPath], ddBytes >= 100 * 1_048_576 {
                let cache = ReclaimableCache(
                    id: derivedDataPath,
                    name: "DerivedData",
                    path: derivedDataPath,
                    sizeBytes: ddBytes
                )
                items.append(
                    WorktreeDiskItem(
                        id: derivedDataPath,
                        name: "Xcode DerivedData",
                        path: derivedDataPath,
                        mainRepoPath: nil,
                        branch: nil,
                        isWorktree: false,
                        isDirty: false,
                        isMerged: false,
                        isActiveServer: false,
                        lastModified: Self.folderModificationDate(derivedDataPath),
                        caches: [cache],
                        groupName: "Xcode DerivedData",
                        groupPath: derivedDataPath
                    )
                )
            }
        }

        return items.sorted { lhs, rhs in
            if lhs.reclaimableBytes != rhs.reclaimableBytes {
                return lhs.reclaimableBytes > rhs.reclaimableBytes
            }
            if lhs.isWorktree != rhs.isWorktree {
                return lhs.isWorktree
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    func trashCaches(_ caches: [ReclaimableCache]) -> (freedBytes: UInt64, trashedIDs: Set<String>) {
        let fm = FileManager.default
        var freed: UInt64 = 0
        var trashed: Set<String> = []

        for cache in caches {
            let url = URL(fileURLWithPath: cache.path)
            guard fm.fileExists(atPath: cache.path) else { continue }
            do {
                try fm.trashItem(at: url, resultingItemURL: nil)
                freed += cache.sizeBytes
                trashed.insert(cache.id)
            } catch {
                continue
            }
        }

        return (freed, trashed)
    }

    func removeWorktree(_ item: WorktreeDiskItem) async -> Bool {
        guard item.canSafelyRemoveWorktree,
              let mainRepo = item.mainRepoPath,
              let gitPath = ShellRunner.resolveExecutable("git") else {
            return false
        }

        let removeOut = await ShellRunner.run(
            executable: gitPath,
            arguments: ["-C", mainRepo, "worktree", "remove", item.path],
            timeout: 15.0
        )

        if removeOut?.exitCode == 0 {
            _ = await ShellRunner.run(
                executable: gitPath,
                arguments: ["-C", mainRepo, "worktree", "prune"],
                timeout: 5.0
            )
            return true
        }
        return false
    }

    // MARK: - Discovery

    private func discoverSearchRoots(extraPaths: Set<String>, includeDefaults: Bool) -> [String] {
        let home = NSHomeDirectory()
        let defaults = includeDefaults ? [
            "\(home)/Dev",
            "\(home)/Developer",
            "\(home)/Projects",
            "\(home)/Code",
            "\(home)/Work",
            "\(home)/workspace",
            "\(home)/repos"
        ] : []

        let fm = FileManager.default
        var seen: Set<String> = []
        var result: [String] = []

        for candidate in defaults + Array(extraPaths) {
            let std = URL(fileURLWithPath: candidate).standardizedFileURL.path
            let key = std.lowercased()
            var isDir: ObjCBool = false
            if !seen.contains(key), fm.fileExists(atPath: std, isDirectory: &isDir), isDir.boolValue {
                seen.insert(key)
                result.append(std)
            }
        }
        return result
    }

    private func discoverGitRepositories(in roots: [String]) -> [String] {
        let fm = FileManager.default
        var found: [String] = []
        var seen: Set<String> = []

        func walk(_ dirPath: String, depth: Int) {
            if depth > 4 { return }
            let std = URL(fileURLWithPath: dirPath).standardizedFileURL.path
            let key = std.lowercased()
            if seen.contains(key) { return }

            let dotGit = (std as NSString).appendingPathComponent(".git")
            if fm.fileExists(atPath: dotGit) {
                seen.insert(key)
                found.append(std)
                return
            }

            guard let entries = try? fm.contentsOfDirectory(atPath: std) else { return }
            for entry in entries {
                if entry.hasPrefix(".") || Self.skipDescentNames.contains(entry) { continue }
                let child = (std as NSString).appendingPathComponent(entry)
                var isDir: ObjCBool = false
                if fm.fileExists(atPath: child, isDirectory: &isDir), isDir.boolValue {
                    walk(child, depth: depth + 1)
                }
            }
        }

        for root in roots {
            walk(root, depth: 0)
        }
        return found
    }

    private func findCacheDirectories(in repoPath: String, maxDepth: Int) -> [String] {
        let fm = FileManager.default
        var results: [String] = []

        func walk(_ dir: String, depth: Int) {
            if depth > maxDepth { return }
            guard let entries = try? fm.contentsOfDirectory(atPath: dir) else { return }

            for entry in entries {
                if entry == ".git" { continue }
                let child = (dir as NSString).appendingPathComponent(entry)
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: child, isDirectory: &isDir), isDir.boolValue else { continue }

                if Self.cacheDirectoryNames.contains(entry) {
                    results.append(child)
                    // Never descend inside a matched cache dir (e.g. nested node_modules)
                    continue
                }

                if entry.hasPrefix(".") { continue }
                walk(child, depth: depth + 1)
            }
        }

        walk(repoPath, depth: 0)
        return results
    }

    private func measureDirectorySizes(paths: [String]) async -> [String: UInt64] {
        guard !paths.isEmpty else { return [:] }
        // One `du` per directory: a slow one can't time out and discard the sizes of its neighbours
        let sizes = await Self.concurrentMap(paths) { path -> UInt64? in
            let output = await ShellRunner.run(executable: "/usr/bin/du", arguments: ["-sk", path], timeout: 120.0)
            guard let kb = output?.stdout.split(separator: "\t").first else { return nil }
            return UInt64(kb.trimmingCharacters(in: .whitespaces)).map { $0 * 1024 }
        }
        return Dictionary(zip(paths, sizes).compactMap { path, size in size.map { (path, $0) } }) { first, _ in first }
    }

    /// Order-preserving map running at most `limit` operations at once
    private static func concurrentMap<Input: Sendable, Output: Sendable>(
        _ inputs: [Input],
        limit: Int = 6,
        _ transform: @escaping @Sendable (Input) async -> Output
    ) async -> [Output] {
        await withTaskGroup(of: (Int, Output).self) { group in
            var results = [Output?](repeating: nil, count: inputs.count)
            var next = 0
            func enqueue() {
                guard next < inputs.count else { return }
                let index = next
                let input = inputs[index]
                next += 1
                group.addTask { (index, await transform(input)) }
            }
            for _ in 0..<limit { enqueue() }
            while let (index, output) = await group.next() {
                results[index] = output
                enqueue()
            }
            return results.compactMap { $0 }
        }
    }

    private struct GitRepoMeta {
        let isWorktree: Bool
        let mainRepoPath: String?
        let branch: String?
        let isDirty: Bool
        let isMerged: Bool
        let lastModified: Date
    }

    private static func inspectGitMetadata(repoPath: String) async -> GitRepoMeta {
        let fm = FileManager.default
        let dotGitPath = (repoPath as NSString).appendingPathComponent(".git")
        var isDir: ObjCBool = false
        fm.fileExists(atPath: dotGitPath, isDirectory: &isDir)

        let isWorktree = !isDir.boolValue
        var mainRepoPath: String?
        var gitDirURL = URL(fileURLWithPath: dotGitPath)

        if isWorktree, let content = try? String(contentsOfFile: dotGitPath, encoding: .utf8) {
            for line in content.split(whereSeparator: \.isNewline) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.lowercased().hasPrefix("gitdir:") {
                    let raw = trimmed.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespaces)
                    gitDirURL = raw.hasPrefix("/")
                        ? URL(fileURLWithPath: raw).standardizedFileURL
                        : URL(fileURLWithPath: repoPath).appendingPathComponent(raw).standardizedFileURL
                    // .../<mainRepo>/.git/worktrees/<name> -> <mainRepo>
                    if let range = gitDirURL.path.range(of: "/.git/worktrees/") {
                        mainRepoPath = String(gitDirURL.path[..<range.lowerBound])
                    }
                    break
                }
            }
        }

        let branch = readHeadBranch(gitDir: gitDirURL)
        let lastMod = folderModificationDate(repoPath)

        var isDirty = false
        var isMerged = false

        if isWorktree, let gitPath = ShellRunner.resolveExecutable("git") {
            if let statusOut = await ShellRunner.run(
                executable: gitPath,
                arguments: ["-C", repoPath, "status", "--porcelain"],
                timeout: 10.0
            ), statusOut.exitCode == 0 {
                isDirty = !statusOut.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }

            if let branch, branch != "main", branch != "master",
               let mergeTarget = mainRepoPath {
                if let mergedOut = await ShellRunner.run(
                    executable: gitPath,
                    arguments: ["-C", mergeTarget, "branch", "--merged", "HEAD", "--format=%(refname:short)"],
                    timeout: 10.0
                ), mergedOut.exitCode == 0 {
                    let mergedBranches = Set(
                        mergedOut.stdout
                            .split(whereSeparator: \.isNewline)
                            .map { $0.trimmingCharacters(in: .whitespaces) }
                    )
                    isMerged = mergedBranches.contains(branch)
                }
            }
        }

        return GitRepoMeta(
            isWorktree: isWorktree,
            mainRepoPath: mainRepoPath,
            branch: branch,
            isDirty: isDirty,
            isMerged: isMerged,
            lastModified: lastMod
        )
    }

    private static func readHeadBranch(gitDir: URL) -> String? {
        let headFile = gitDir.appendingPathComponent("HEAD")
        guard let raw = try? String(contentsOf: headFile, encoding: .utf8) else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("ref: refs/heads/") {
            return String(trimmed.dropFirst("ref: refs/heads/".count))
        } else if trimmed.count >= 7 {
            return String(trimmed.prefix(7))
        }
        return nil
    }

    private static func folderModificationDate(_ path: String) -> Date {
        let attrs = try? FileManager.default.attributesOfItem(atPath: path)
        return (attrs?[.modificationDate] as? Date) ?? Date()
    }

    private func relativeDisplayName(from root: String, to cachePath: String) -> String {
        guard cachePath.hasPrefix(root) else {
            return URL(fileURLWithPath: cachePath).lastPathComponent
        }
        let rel = cachePath.dropFirst(root.count).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return rel.isEmpty ? URL(fileURLWithPath: cachePath).lastPathComponent : rel
    }
}
