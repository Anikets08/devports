import Foundation

struct ShellOutput: Sendable {
    let exitCode: Int32
    let stdout: String
}

enum ShellRunner {
    static func run(
        executable: String,
        arguments: [String],
        timeout: TimeInterval = 5.0
    ) async -> ShellOutput? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = arguments

                // Ensure standard paths are available when launched as a bundled .app
                var env = ProcessInfo.processInfo.environment
                let extraPaths = [
                    "/opt/homebrew/bin",
                    "/usr/local/bin",
                    "/usr/bin",
                    "/bin",
                    "/usr/sbin",
                    "/sbin",
                    NSHomeDirectory() + "/.orbstack/bin"
                ]
                let currentPath = env["PATH"] ?? ""
                let combined = (extraPaths + [currentPath]).filter { !$0.isEmpty }.joined(separator: ":")
                env["PATH"] = combined
                process.environment = env

                let stdoutPipe = Pipe()
                process.standardOutput = stdoutPipe
                process.standardError = FileHandle.nullDevice
                process.standardInput = FileHandle.nullDevice

                do {
                    try process.run()
                } catch {
                    continuation.resume(returning: nil)
                    return
                }

                let deadline = DispatchWorkItem {
                    if process.isRunning {
                        process.terminate()
                    }
                }
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: deadline)

                let stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                deadline.cancel()

                let out = String(data: stdoutData, encoding: .utf8) ?? ""
                continuation.resume(returning: ShellOutput(exitCode: process.terminationStatus, stdout: out))
            }
        }
    }

    static func resolveExecutable(_ name: String) -> String? {
        let candidates = [
            "/usr/local/bin/\(name)",
            "/opt/homebrew/bin/\(name)",
            NSHomeDirectory() + "/.orbstack/bin/\(name)",
            NSHomeDirectory() + "/.local/bin/\(name)",
            "/usr/bin/\(name)",
            "/usr/sbin/\(name)",
            "/bin/\(name)"
        ]
        for path in candidates {
            if FileManager.default.isExecutableFile(atPath: path) {
                return path
            }
        }
        return nil
    }
}
