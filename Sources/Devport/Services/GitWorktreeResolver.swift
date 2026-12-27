import Foundation

enum GitWorktreeResolver {
    private static let genericContainerDirs: Set<String> = [
        "dev", "development", "work", "personal", "projects", "project",
        "repos", "repositories", "repo", "code", "src", "source",
        "worktree", "worktrees", "main", "master", "workspace", "workspaces",
        "github", "gitlab", "bitbucket", "users", "home", "desktop", "documents",
        "downloads", "tmp", "var", "opt", "local", "share"
    ]

    private static let componentRepoNames: Set<String> = [
        "frontend", "backend", "web", "api", "mobile", "app", "apps",
        "server", "client", "worker", "workers", "admin", "dashboard",
        "portal", "docs", "infra", "services", "service", "packages", "core", "ui"
    ]

    static func resolve(cwd: String?) -> GitContext? {
        guard let cwd, !cwd.isEmpty else { return nil }
        let standardized = URL(fileURLWithPath: cwd).standardizedFileURL.path
        let home = NSHomeDirectory()
        if standardized == "/" || standardized == home {
            return nil
        }

        let fm = FileManager.default
        var current = URL(fileURLWithPath: standardized)
        var foundPackageName: String?
        var foundPackageDir: String?
        var gitRepoRoot: URL?
        var gitDotPath: URL?

        // Walk upward up to 12 levels
        for _ in 0..<12 {
            let path = current.path
            if path == "/" || path == home {
                break
            }

            if foundPackageName == nil {
                if let pkgName = readPackageName(in: current) {
                    foundPackageName = pkgName
                    foundPackageDir = path
                }
            }

            let dotGit = current.appendingPathComponent(".git")
            if fm.fileExists(atPath: dotGit.path) {
                gitRepoRoot = current
                gitDotPath = dotGit
                break
            }

            let parent = current.deletingLastPathComponent()
            if parent.path == current.path { break }
            current = parent
        }

        guard let repoRoot = gitRepoRoot, let dotGit = gitDotPath else {
            // Fallback for non-git project with package.json or similar inside user workspace
            if let pkgDir = foundPackageDir, !isHiddenOrSystemPath(pkgDir) {
                let url = URL(fileURLWithPath: pkgDir)
                let folderName = url.lastPathComponent
                return GitContext(
                    projectGroup: folderName,
                    repoName: folderName,
                    branch: nil,
                    isWorktree: false,
                    repoRoot: pkgDir,
                    workspaceRoot: pkgDir,
                    subpath: relativeSubpath(from: pkgDir, to: standardized),
                    packageName: foundPackageName
                )
            }
            return nil
        }

        var isDir: ObjCBool = false
        fm.fileExists(atPath: dotGit.path, isDirectory: &isDir)

        let isWorktree: Bool
        let gitDirURL: URL

        if isDir.boolValue {
            isWorktree = false
            gitDirURL = dotGit
        } else {
            isWorktree = true
            gitDirURL = resolveGitDirPointer(dotGitFile: dotGit, repoRoot: repoRoot) ?? dotGit
        }

        let branch = readHeadBranch(gitDir: gitDirURL)
        let repoName = repoRoot.lastPathComponent

        // Determine the best Project Group name:
        // If this repo is a component repo (e.g., "frontend", "backend") inside a feature/workspace
        // folder (e.g., ".../Worktree/orbit-checkout/frontend"), group by that parent folder!
        let parentURL = repoRoot.deletingLastPathComponent()
        let parentName = parentURL.lastPathComponent
        let parentIsGeneric = genericContainerDirs.contains(parentName.lowercased())
            || parentURL.path == home
            || parentURL.path == "/"

        let projectGroup: String
        let workspaceRoot: String
        if componentRepoNames.contains(repoName.lowercased()) && !parentIsGeneric {
            projectGroup = parentName
            workspaceRoot = parentURL.path
        } else {
            projectGroup = repoName
            workspaceRoot = repoRoot.path
        }

        let subpath = relativeSubpath(from: repoRoot.path, to: standardized)

        return GitContext(
            projectGroup: projectGroup,
            repoName: repoName,
            branch: branch,
            isWorktree: isWorktree,
            repoRoot: repoRoot.path,
            workspaceRoot: workspaceRoot,
            subpath: subpath,
            packageName: foundPackageName
        )
    }

    private static func resolveGitDirPointer(dotGitFile: URL, repoRoot: URL) -> URL? {
        guard let content = try? String(contentsOf: dotGitFile, encoding: .utf8) else { return nil }
        for line in content.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.lowercased().hasPrefix("gitdir:") {
                let rawPath = trimmed.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespaces)
                if rawPath.hasPrefix("/") {
                    return URL(fileURLWithPath: rawPath).standardizedFileURL
                } else {
                    return repoRoot.appendingPathComponent(rawPath).standardizedFileURL
                }
            }
        }
        return nil
    }

    private static func readHeadBranch(gitDir: URL) -> String? {
        let headFile = gitDir.appendingPathComponent("HEAD")
        guard let raw = try? String(contentsOf: headFile, encoding: .utf8) else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("ref: refs/heads/") {
            return String(trimmed.dropFirst("ref: refs/heads/".count))
        } else if trimmed.hasPrefix("ref: ") {
            return String(trimmed.dropFirst("ref: ".count))
        } else if trimmed.count >= 7 {
            return String(trimmed.prefix(7))
        }
        return nil
    }

    private static func readPackageName(in directory: URL) -> String? {
        let packageJSON = directory.appendingPathComponent("package.json")
        if let data = try? Data(contentsOf: packageJSON),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let name = json["name"] as? String,
           !name.isEmpty {
            return cleanPackageName(name)
        }
        return nil
    }

    private static func cleanPackageName(_ raw: String) -> String {
        if raw.hasPrefix("@"), let slash = raw.firstIndex(of: "/") {
            let stripped = String(raw[raw.index(after: slash)...])
            return stripped.isEmpty ? raw : stripped
        }
        return raw
    }

    private static func relativeSubpath(from root: String, to target: String) -> String? {
        guard target.count > root.count, target.hasPrefix(root) else { return nil }
        let suffix = target.dropFirst(root.count).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return suffix.isEmpty ? nil : suffix
    }

    static func isHiddenOrSystemPath(_ path: String) -> Bool {
        let lower = path.lowercased()
        if lower.hasPrefix("/system") || lower.hasPrefix("/library") || lower.hasPrefix("/applications") || lower.hasPrefix("/usr") {
            return true
        }
        let components = path.split(separator: "/")
        return components.contains(where: { $0.hasPrefix(".") })
    }
}
