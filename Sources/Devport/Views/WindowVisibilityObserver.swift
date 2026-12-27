import AppKit
import SwiftUI

/// Reports whether the hosting window is actually on screen. The store freezes the popover's data
/// while hidden, so this follows the window itself rather than relying on onAppear/onDisappear.
struct WindowVisibilityObserver: NSViewRepresentable {
    let onChange: @MainActor (Bool) -> Void

    func makeNSView(context: Context) -> ObserverView { ObserverView(onChange: onChange) }
    func updateNSView(_ nsView: ObserverView, context: Context) {}

    final class ObserverView: NSView {
        private let onChange: @MainActor (Bool) -> Void
        private var visibility: NSKeyValueObservation?

        init(onChange: @escaping @MainActor (Bool) -> Void) {
            self.onChange = onChange
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let center = NotificationCenter.default
            center.removeObserver(self)
            visibility = nil
            if let window {
                // KVO catches every open and close; the occlusion notification is a backstop, as it
                // isn't posted when a fully covered window closes
                visibility = window.observe(\.isVisible) { [weak self] _, _ in
                    MainActor.assumeIsolated { self?.report() }
                }
                center.addObserver(
                    self,
                    selector: #selector(report),
                    name: NSWindow.didChangeOcclusionStateNotification,
                    object: window
                )
            }
            report()
        }

        @objc private func report() {
            // Deferred: this can fire in the middle of a SwiftUI update
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.onChange(self.window?.isVisible ?? false)
            }
        }
    }
}
