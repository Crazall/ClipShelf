import AppKit
import Carbon.HIToolbox
import SwiftUI

private final class ShelfPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@main
@MainActor
final class ClipShelfApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
    static func main() {
        let app = NSApplication.shared
        let delegate = ClipShelfApp()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }

    private let pasteboard = NSPasteboard.general
    private var state: ShelfState!
    private var panel: ShelfPanel?
    private var statusItem: NSStatusItem?
    private var pollTimer: Timer?
    private var pruneTimer: Timer?
    private var localMonitor: Any?
    private var outsideMonitor: Any?
    private var hotKey: EventHotKeyRef?
    private var hotKeyHandler: EventHandlerRef?
    private var pasteGeneration = 0
    private var previousApp: NSRunningApplication?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let directory = URL.applicationSupportDirectory.appendingPathComponent("ClipShelf", isDirectory: true)
        state = ShelfState(store: ClipboardStore(directory: directory))
        state.close = { [weak self] in self?.hide() }
        state.use = { [weak self] id, paste in self?.restore(id, paste: paste) ?? .unavailable }
        state.requestPermission = { [weak self] in self?.enableAutoPaste() }
        state.store.expire()
        registerHotKey()
        addStatusMenu()
        startMonitoring()
        if CommandLine.arguments.contains("--show") { show() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return false
    }

    private func addStatusMenu() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "square.on.square", accessibilityDescription: "拾贴")
        item.button?.toolTip = "拾贴 · 剪贴板历史"
        let menu = NSMenu()
        let openItem = menu.addItem(withTitle: "打开剪贴栏", action: #selector(openShelf), keyEquivalent: "")
        openItem.target = self
        if state.shortcutAvailable {
            openItem.keyEquivalent = "V"
            openItem.keyEquivalentModifierMask = [.command, .shift]
        }
        let settingsItem = menu.addItem(withTitle: "设置…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出拾贴", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }

    @objc private func openShelf() { show() }
    @objc private func openSettings() { show(route: .settings) }

    private func startMonitoring() {
        state.store.startMonitoring(pasteboard)
        pollTimer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.captureClipboard()
            }
        }
        if let pollTimer {
            pollTimer.tolerance = 0.08
            RunLoop.main.add(pollTimer, forMode: .common)
        }
        pruneTimer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.state.store.expire() }
        }
        if let pruneTimer {
            pruneTimer.tolerance = 3
            RunLoop.main.add(pruneTimer, forMode: .common)
        }
    }

    private func captureClipboard() {
        if #available(macOS 15.4, *) {
            let blocked = pasteboard.accessBehavior == .alwaysDeny
            if state.captureBlocked != blocked { state.captureBlocked = blocked }
            if blocked { return }
        }
        state.store.captureChanges(from: pasteboard)
    }

    private func registerHotKey() {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        let result = InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
            guard let userData else { return OSStatus(eventNotHandledErr) }
            let delegate = Unmanaged<ClipShelfApp>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async { delegate.toggleShelf() }
            return noErr
        }, 1, &eventType, context, &hotKeyHandler)
        guard result == noErr else { state.shortcutAvailable = false; return }

        let id = EventHotKeyID(signature: 0x5348454C, id: 1)
        state.shortcutAvailable = RegisterEventHotKey(UInt32(kVK_ANSI_V), UInt32(cmdKey | shiftKey),
                                                       id, GetApplicationEventTarget(), 0, &hotKey) == noErr
    }

    private func toggleShelf() {
        if panel?.isVisible == true { hide() }
        else { show() }
    }

    private func makePanel() -> ShelfPanel {
        let window = ShelfPanel(contentRect: NSRect(x: 0, y: 0, width: 1120, height: 307),
                                styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
        window.title = "拾贴"
        window.identifier = NSUserInterfaceItemIdentifier("ClipShelfPanel")
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.delegate = self
        let hostingView = NSHostingView(rootView: ShelfView(state: state, store: state.store))
        // The panel frame is set from the screen. Switching routes must not resize it.
        hostingView.sizingOptions = []
        window.contentView = hostingView
        return window
    }

    private func show(route: ShelfState.Route = .history) {
        pasteGeneration += 1
        captureClipboard()
        state.store.expire()
        state.canAutoPaste = CGPreflightPostEventAccess()
        if route == .history {
            state.showHistory()
        } else {
            state.notice = nil
            state.route = route
        }
        let window = panel ?? makePanel()
        panel = window
        if !window.isVisible {
            previousApp = NSWorkspace.shared.frontmostApplication
            let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
            if let frame = screen?.visibleFrame {
                // Span the whole screen, leaving only a thin gap so the rounded corners stay visible.
                let margin: CGFloat = 6
                window.setFrame(NSRect(x: frame.minX + margin, y: frame.minY + margin,
                                       width: frame.width - margin * 2, height: 307),
                                display: true)
            }
        }
        window.makeKeyAndOrderFront(nil)
        if route == .history { window.makeFirstResponder(nil) }
        installInputMonitors()
    }

    private func hide() {
        state?.cancelPointerPaste()
        state?.cancelName()
        state?.previewID = nil
        panel?.orderOut(nil)
        if let localMonitor { NSEvent.removeMonitor(localMonitor); self.localMonitor = nil }
        if let outsideMonitor { NSEvent.removeMonitor(outsideMonitor); self.outsideMonitor = nil }
    }

    private func installInputMonitors() {
        if localMonitor == nil {
            localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, self.panel?.isKeyWindow == true else { return event }
                return self.handleKey(event) ? nil : event
            }
        }
        if outsideMonitor == nil {
            outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                guard let self, let panel = self.panel, panel.isVisible,
                      !panel.frame.contains(NSEvent.mouseLocation) else { return }
                self.hide()
            }
        }
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.shift, .command, .control, .option])
        let editor = panel?.firstResponder as? NSTextView
        if event.keyCode == kVK_ANSI_V && modifiers == [.command, .shift] {
            hide()
            return true
        }
        if event.keyCode == kVK_Escape, editor?.hasMarkedText() != true {
            if state.renameID == nil, state.route == .history, editor != nil, !state.query.isEmpty {
                panel?.makeFirstResponder(nil)
            } else {
                state.handleEscape()
            }
            return true
        }
        if state.renameID != nil {
            if editor?.hasMarkedText() != true, modifiers.isEmpty,
               event.keyCode == kVK_Return || event.keyCode == kVK_ANSI_KeypadEnter {
                state.saveName()
                return true
            }
            return false
        }
        guard state.route == .history else { return false }

        if modifiers == .command, let character = event.charactersIgnoringModifiers,
           let number = Int(character), (1...9).contains(number), state.visible.indices.contains(number - 1) {
            state.perform(state.visible[number - 1].id, paste: true)
            return true
        }
        // Let AppKit handle editing and IME composition before interpreting card shortcuts.
        guard editor == nil else { return false }

        switch (event.keyCode, modifiers) {
        case (UInt16(kVK_LeftArrow), []): state.moveSelection(-1)
        case (UInt16(kVK_RightArrow), []): state.moveSelection(1)
        case (UInt16(kVK_Return), []), (UInt16(kVK_ANSI_KeypadEnter), []): state.perform(paste: true)
        case (UInt16(kVK_Return), .shift), (UInt16(kVK_ANSI_KeypadEnter), .shift): state.perform(paste: false)
        default: return false
        }
        return true
    }

    func windowDidBecomeKey(_ notification: Notification) {
        state.canAutoPaste = CGPreflightPostEventAccess()
    }

    private func restore(_ id: UUID, paste: Bool) -> ShelfState.UseResult {
        captureClipboard()
        guard state.store.restore(id, to: pasteboard) else { return .unavailable }
        guard paste else { return .copied }
        state.canAutoPaste = CGPreflightPostEventAccess()
        guard state.canAutoPaste else { return .needsPermission }
        guard let target = previousApp, target.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              !target.isTerminated else {
            hide()
            return .copied
        }

        let count = pasteboard.changeCount
        pasteGeneration += 1
        let generation = pasteGeneration
        hide()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.13) { [weak self] in
            guard let self, self.pasteGeneration == generation, self.pasteboard.changeCount == count,
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == target.processIdentifier,
                  let source = CGEventSource(stateID: .hidSystemState),
                  let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
                  let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false)
            else { return }
            down.flags = .maskCommand
            up.flags = .maskCommand
            down.postToPid(target.processIdentifier)
            up.postToPid(target.processIdentifier)
        }
        return .pasted
    }

    private func enableAutoPaste() {
        state.canAutoPaste = CGRequestPostEventAccess()
        if !state.canAutoPaste,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
            hide()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        pollTimer?.invalidate()
        pruneTimer?.invalidate()
        hide()
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let hotKeyHandler { RemoveEventHandler(hotKeyHandler) }
    }
}
