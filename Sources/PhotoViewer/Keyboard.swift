import AppKit
import SwiftUI

/// Installs a local key-down monitor for the lifetime of the hosting view.
/// Return `true` from the handler to consume the event.
struct KeyboardMonitor: NSViewRepresentable {
    var handler: (NSEvent) -> Bool

    func makeNSView(context: Context) -> MonitorView {
        let view = MonitorView()
        view.handler = handler
        return view
    }

    func updateNSView(_ nsView: MonitorView, context: Context) {
        nsView.handler = handler
    }

    final class MonitorView: NSView {
        var handler: ((NSEvent) -> Bool)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil {
                stopMonitoring()
            } else {
                startMonitoring()
            }
        }

        private func startMonitoring() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let handler = self.handler else { return event }
                return handler(event) ? nil : event
            }
        }

        private func stopMonitoring() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }
            monitor = nil
        }

        deinit {
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }
        }
    }
}

enum KeyEventFilter {
    /// True when the key event belongs to our main content window and the user is not typing.
    @MainActor
    static func shouldHandle(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if modifiers.contains(.command) || modifiers.contains(.option) || modifiers.contains(.control) {
            return false
        }

        guard let window = event.window else { return false }
        // Ignore panels (open/save panels, alerts) and sheets.
        if window is NSPanel { return false }
        if window.sheetParent != nil || window.attachedSheet != nil { return false }

        // Ignore while editing text (search field, path field, etc.).
        if let responder = window.firstResponder {
            if responder is NSTextView || responder is NSText { return false }
            if let field = responder as? NSTextField, field.isEditable { return false }
        }

        return true
    }
}
