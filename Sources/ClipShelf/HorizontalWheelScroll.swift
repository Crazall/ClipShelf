import AppKit
import SwiftUI

/// Relays vertical wheel events over the card list to its horizontal AppKit scroll view.
struct HorizontalWheelScroll: NSViewRepresentable {
    let onScroll: () -> Void

    func makeNSView(context: Context) -> WheelView { WheelView() }

    func updateNSView(_ view: WheelView, context: Context) {
        view.onScroll = onScroll
    }

    final class WheelView: NSView {
        var onScroll: () -> Void = {}
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            if window != nil {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                    guard let self else { return event }
                    return self.route(event)
                }
            }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        private func route(_ event: NSEvent) -> NSEvent? {
            guard event.window === window, let scrollView = enclosingScrollView else { return event }
            let clipView = scrollView.contentView
            guard clipView.bounds.contains(clipView.convert(event.locationInWindow, from: nil)) else { return event }

            onScroll()
            let vertical = event.scrollingDeltaY
            guard abs(vertical) > abs(event.scrollingDeltaX) else { return event }
            let step = event.hasPreciseScrollingDeltas ? 1 : max(scrollView.horizontalLineScroll, 16)
            var bounds = clipView.bounds
            bounds.origin.x -= vertical * step
            clipView.scroll(to: clipView.constrainBoundsRect(bounds).origin)
            scrollView.reflectScrolledClipView(clipView)
            return nil
        }

        deinit {
            if let monitor { NSEvent.removeMonitor(monitor) }
        }
    }
}
