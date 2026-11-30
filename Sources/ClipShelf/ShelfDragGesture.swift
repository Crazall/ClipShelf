import AppKit
import SwiftUI

/// Tracks mouse drags within the nonactivating panel while leaving normal clicks to the buttons.
struct ShelfDragGesture: NSViewRepresentable {
    let clipAt: (CGPoint) -> Clip?
    let moved: (Clip, CGPoint) -> Void
    let ended: (Clip, CGPoint) -> Void
    let reset: () -> Void

    func makeNSView(context: Context) -> DragView { DragView() }

    func updateNSView(_ view: DragView, context: Context) {
        view.clipAt = clipAt
        view.moved = moved
        view.ended = ended
        view.reset = reset
    }

    final class DragView: NSView {
        var clipAt: (CGPoint) -> Clip? = { _ in nil }
        var moved: (Clip, CGPoint) -> Void = { _, _ in }
        var ended: (Clip, CGPoint) -> Void = { _, _ in }
        var reset: () -> Void = {}
        private var monitor: Any?
        private var press: (clip: Clip, point: CGPoint)?
        private var dragging = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            if window != nil {
                monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) {
                    [weak self] event in
                    self?.observe(event)
                    return event
                }
            }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        private func observe(_ event: NSEvent) {
            guard event.window === window else { return }
            let location = convert(event.locationInWindow, from: nil)
            let point = CGPoint(x: location.x, y: isFlipped ? location.y : bounds.maxY - location.y)

            switch event.type {
            case .leftMouseDown:
                reset()
                press = clipAt(point).map { ($0, point) }
                dragging = false
            case .leftMouseDragged:
                guard let press, dragging || hypot(point.x - press.point.x, point.y - press.point.y) >= 6 else { return }
                dragging = true
                moved(press.clip, point)
            case .leftMouseUp:
                if let press, dragging {
                    DispatchQueue.main.async { [weak self] in self?.ended(press.clip, point) }
                }
                press = nil
                dragging = false
            default:
                break
            }
        }

        deinit {
            if let monitor { NSEvent.removeMonitor(monitor) }
        }
    }
}
