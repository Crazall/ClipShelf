import AppKit
import SwiftUI

/// Routes card presses within the nonactivating panel, including double-clicks and drags.
struct ShelfDragGesture: NSViewRepresentable {
    let clipAt: (CGPoint) -> Clip?
    let insideNameField: (CGPoint) -> Bool
    let pressed: (Clip?, Int) -> ShelfState.CardClick
    let clicked: (Clip, ShelfState.CardClick) -> Void
    let moved: (Clip, CGPoint) -> Void
    let ended: (Clip, CGPoint) -> Void
    let reset: () -> Void

    func makeNSView(context: Context) -> DragView { DragView() }

    func updateNSView(_ view: DragView, context: Context) {
        view.clipAt = clipAt
        view.insideNameField = insideNameField
        view.pressed = pressed
        view.clicked = clicked
        view.moved = moved
        view.ended = ended
        view.reset = reset
    }

    final class DragView: NSView {
        var clipAt: (CGPoint) -> Clip? = { _ in nil }
        var insideNameField: (CGPoint) -> Bool = { _ in false }
        var pressed: (Clip?, Int) -> ShelfState.CardClick = { _, _ in .single }
        var clicked: (Clip, ShelfState.CardClick) -> Void = { _, _ in }
        var moved: (Clip, CGPoint) -> Void = { _, _ in }
        var ended: (Clip, CGPoint) -> Void = { _, _ in }
        var reset: () -> Void = {}
        private var monitor: Any?
        private var press: (clip: Clip, point: CGPoint, click: ShelfState.CardClick)?
        private var dragging = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            if window != nil {
                monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown]) {
                    [weak self] event in
                    guard let self else { return event }
                    return self.observe(event) ? nil : event
                }
            }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        private func observe(_ event: NSEvent) -> Bool {
            guard event.window === window else { return false }
            let location = convert(event.locationInWindow, from: nil)
            let point = CGPoint(x: location.x, y: isFlipped ? location.y : bounds.maxY - location.y)

            switch event.type {
            case .rightMouseDown:
                if !insideNameField(point) { _ = pressed(nil, event.clickCount) }
                return false
            case .leftMouseDown:
                reset()
                press = nil
                dragging = false
                guard !insideNameField(point) else { return false }
                let clip = event.modifierFlags.contains(.control) ? nil : clipAt(point)
                let click = pressed(clip, event.clickCount)
                press = clip.map { ($0, point, click) }
                return press != nil
            case .leftMouseDragged:
                guard let press else { return false }
                if dragging || hypot(point.x - press.point.x, point.y - press.point.y) >= 6 {
                    dragging = true
                    moved(press.clip, point)
                }
                return true
            case .leftMouseUp:
                guard let press else { return false }
                defer {
                    self.press = nil
                    dragging = false
                }
                if dragging {
                    ended(press.clip, point)
                } else if clipAt(point)?.id == press.clip.id {
                    clicked(press.clip, press.click)
                }
                return true
            default:
                return false
            }
        }

        deinit {
            if let monitor { NSEvent.removeMonitor(monitor) }
        }
    }
}
