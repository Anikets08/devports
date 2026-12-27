import CoreServices
import Foundation

/// Fires when Claude Code updates its session files. Used only as a hint to re-read state through
/// the CLI, which costs nothing while agents are quiet.
@MainActor
final class AgentSessionWatcher {
    nonisolated static let sessionsDirectory = NSHomeDirectory() + "/.claude/sessions"

    private let onChange: @MainActor () -> Void
    private var stream: FSEventStreamRef?

    init(onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
    }

    func start() {
        guard stream == nil else { return }
        var context = FSEventStreamContext()
        // Never released: the stream runs until the app quits, and an event can arrive at any time
        context.info = Unmanaged.passRetained(self).toOpaque()
        let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
            guard let info else { return }
            let watcher = Unmanaged<AgentSessionWatcher>.fromOpaque(info).takeUnretainedValue()
            MainActor.assumeIsolated { watcher.onChange() }
        }
        stream = FSEventStreamCreate(
            nil, callback, &context,
            [Self.sessionsDirectory] as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            1.0,
            UInt32(kFSEventStreamCreateFlagFileEvents)
        )
        guard let stream else { return }
        FSEventStreamSetDispatchQueue(stream, .main)
        FSEventStreamStart(stream)
    }
}
