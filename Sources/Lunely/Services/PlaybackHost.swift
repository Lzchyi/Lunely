import WebKit

// A detached WKWebView can stall when the next track loads. This host is
// never presented and outlives the SwiftUI window, including during ⌘W.
@MainActor
final class PlaybackHost {
    private let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 640),
                                  styleMask: .borderless, backing: .buffered, defer: false)

    func mount(_ player: WKWebView) {
        window.isExcludedFromWindowsMenu = true
        window.isRestorable = false
        window.ignoresMouseEvents = true
        window.contentView = player
    }
}
