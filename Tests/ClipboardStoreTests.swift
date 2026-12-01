import AppKit

private struct Failure: Error, CustomStringConvertible {
    var description: String
}

private func expect(_ condition: @autoclosure () -> Bool, line: Int = #line) throws {
    guard condition() else { throw Failure(description: "Check failed at line \(line)") }
}

private func equal<T: Equatable>(_ actual: T, _ expected: T, line: Int = #line) throws {
    try expect(actual == expected, line: line)
}

private func unwrap<T>(_ value: T?, line: Int = #line) throws -> T {
    guard let value else { throw Failure(description: "Missing value at line \(line)") }
    return value
}

@main
@MainActor
struct ClipboardStoreTests {
    static func main() async throws {
        let tests = Self()
        try tests.testRetentionAndMultipleGroupsSurviveRestart()
        try tests.testRecopyRefreshesTimeAndKeepsMembership()
        try tests.testClipboardRestorePreservesFormatsAndItemsWithoutNewHistory()
        try tests.testNamedClipsAndHistoryVisibility()
        try tests.testPreviewUsesCompletePayload()
        try await tests.testPointerDoubleClickEditsWithoutPasting()
        try await tests.testPointerDismissesAndSwitchesNameEditing()
        try await tests.testPointerSelectionUpdatesBeforePaste()
        print("Passed 8 clipboard smoke tests")
    }

    private func text(_ value: String) -> ClipboardPayload {
        ClipboardPayload(items: [[.init(type: NSPasteboard.PasteboardType.string.rawValue, data: Data(value.utf8))]])
    }

    func testRetentionAndMultipleGroupsSurviveRestart() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ClipboardStore(directory: directory)
        let start = Date(timeIntervalSince1970: 1_000)
        try expect(store.record(text("保留"), now: start))
        let savedID = try unwrap(store.clips.first?.id)
        let groupA = try unwrap(store.groups.first)
        let untouched = try unwrap(store.groups.last)
        let groupB = ClipGroup(name: "工作", icon: "briefcase.fill")
        try expect(store.saveGroup(groupB))
        try expect(store.setMembership(clip: savedID, group: groupA.id, included: true, now: start))
        try expect(store.setMembership(clip: savedID, group: groupB.id, included: true, now: start))
        try expect(store.record(text("临时"), now: start))
        let transientID = try unwrap(store.clips.first?.id)
        let expiry = start.addingTimeInterval(3600)
        try expect(store.setRetention(.hour, now: expiry))
        try expect(store.payload(for: transientID) == nil)

        let reloaded = ClipboardStore(directory: directory)
        try equal(reloaded.retention, .hour)
        try equal(reloaded.clips.map(\.id), [savedID])
        try equal(reloaded.clips.first?.groups, [groupA.id, groupB.id])
        try equal(reloaded.payload(for: savedID), text("保留"))

        var renamed = groupB
        renamed.name = "工作资料"
        renamed.icon = "book.fill"
        try expect(reloaded.saveGroup(renamed))
        try expect(reloaded.deleteGroup(groupA.id, now: expiry))
        try equal(reloaded.clips.first?.groups, [groupB.id])
        try expect(reloaded.setMembership(clip: savedID, group: groupB.id, included: false, now: expiry))
        try expect(reloaded.clips.isEmpty)
        try expect(reloaded.payload(for: savedID) == nil)
        try equal(ClipboardStore(directory: directory).groups, [untouched, renamed])
    }

    func testRecopyRefreshesTimeAndKeepsMembership() throws {
        let store = ClipboardStore(directory: nil)
        let start = Date(timeIntervalSince1970: 1_000)
        store.record(text("同一条"), now: start)
        let original = try unwrap(store.clips.first)
        let group = try unwrap(store.groups.first)
        try expect(store.setMembership(clip: original.id, group: group.id, included: true, now: start))
        let later = start.addingTimeInterval(100)
        store.record(text("同一条"), now: later)
        try equal(store.clips.count, 1)
        try equal(store.clips.first?.id, original.id)
        try equal(store.clips.first?.groups, [group.id])
        try equal(store.clips.first?.copiedAt, later)
    }

    func testNamedClipsAndHistoryVisibility() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ClipboardStore(directory: directory)
        let index = directory.appendingPathComponent("index.json")
        let original = text("原始内容")
        try expect(store.record(original))
        let id = try unwrap(store.clips.first?.id)
        let group = try unwrap(store.groups.first)
        let initial = try unwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: index)) as? [String: Any])
        try expect(initial["showGroupedInHistory"] == nil)
        let legacy = ClipboardStore(directory: directory)
        try equal(legacy.clips.first?.id, id)
        try expect(!legacy.showGroupedInHistory)
        try expect(legacy.clips.first?.name == nil)
        let state = ShelfState(store: legacy)

        try expect(legacy.renameClip(id, name: "  项目标题  "))
        try expect(!legacy.renameClip(id, name: String(repeating: "长", count: 81)))
        state.query = "标题"
        state.ensureSelection()
        try equal(state.visible.map(\.id), [id])
        state.setMembership(id, in: group, included: true)
        state.setMembership(id, in: group, included: true)
        try expect(state.visible.isEmpty)
        try expect(state.selectedID == nil)
        state.selectGroup(group.id)
        try equal(state.visible.map(\.id), [id])
        legacy.setShowGroupedInHistory(true)
        state.selectGroup(nil)
        try equal(state.visible.map(\.id), [id])

        let reopened = ClipboardStore(directory: directory)
        try expect(reopened.showGroupedInHistory)
        try expect(reopened.record(original))
        try equal(reopened.clips.first?.name, "项目标题")
        try equal(reopened.payload(for: id), original)
        try expect(reopened.renameClip(id, name: " "))
        try expect(reopened.clips.first?.name == nil)
        reopened.setShowGroupedInHistory(false)
        let reopenedState = ShelfState(store: reopened)
        try expect(reopenedState.visible.isEmpty)
        reopenedState.setMembership(id, in: group, included: false)
        try equal(reopenedState.visible.map(\.id), [id])
    }

    func testPreviewUsesCompletePayload() throws {
        let body = String(repeating: "长", count: 3200) + "\n最后一行"
        let payload = text(body)
        try equal(payload.makeClip(now: .now).preview.count, 3000)
        guard case .text(let preview) = payload.previewParts.first else {
            throw Failure(description: "Missing full text preview")
        }
        try equal(preview, body)

        let files = ClipboardPayload(items: [
            [.init(type: "public.file-url", data: Data("file:///tmp/one%20two.txt".utf8))],
            [.init(type: "public.file-url", data: Data("file:///tmp/three.txt".utf8))]
        ])
        let paths = files.previewParts.compactMap { part -> String? in
            guard case .text(let path) = part else { return nil }
            return path
        }
        try equal(paths, ["/tmp/one two.txt", "/tmp/three.txt"])
    }

    func testPointerDoubleClickEditsWithoutPasting() async throws {
        let store = ClipboardStore(directory: nil)
        try expect(store.record(text("原始便签正文")))
        let clip = try unwrap(store.clips.first)
        let state = ShelfState(store: store)
        var pasted: [UUID] = []
        state.use = { id, paste in
            if paste { pasted.append(id) }
            return .pasted
        }

        let firstClick = state.pointerPressed(clip, clickCount: 1)
        try equal(firstClick, .single)
        state.pointerClicked(clip, click: firstClick, interval: 0.015)
        try expect(pasted.isEmpty)
        try await Task.sleep(for: .milliseconds(100))
        try equal(pasted, [clip.id])

        state.pointerClicked(clip, click: state.pointerPressed(clip, clickCount: 1), interval: 0.015)
        let doubleClick = state.pointerPressed(clip, clickCount: 2)
        try equal(doubleClick, .double)
        state.pointerClicked(clip, click: doubleClick)
        try equal(state.route, .history)
        try equal(state.renameID, clip.id)
        try await Task.sleep(for: .milliseconds(100))
        try equal(pasted, [clip.id])
        state.renameDraft = "已命名"
        state.saveName()
        try equal(store.clips.first?.name, "已命名")
        try equal(store.payload(for: clip.id), text("原始便签正文"))
        try expect(state.renameID == nil)

        state.rename(try unwrap(store.clips.first))
        state.renameDraft = "未保存"
        state.handleEscape()
        try expect(state.renameID == nil)
        try equal(store.clips.first?.name, "已命名")

        state.pointerClicked(clip, click: .single, interval: 0.015)
        _ = state.pointerPressed(clip, clickCount: 2)
        try await Task.sleep(for: .milliseconds(100))
        try equal(pasted, [clip.id])
    }

    func testPointerDismissesAndSwitchesNameEditing() async throws {
        let store = ClipboardStore(directory: nil)
        try expect(store.record(text("第一张")))
        let first = try unwrap(store.clips.first)
        try expect(store.record(text("第二张")))
        let second = try unwrap(store.clips.first)
        try expect(store.renameClip(first.id, name: "已保存的名称"))
        try expect(store.renameClip(second.id, name: "第二个名称"))
        let state = ShelfState(store: store)
        var pasted = false
        state.use = { _, paste in
            pasted = paste
            return .pasted
        }

        state.rename(first)
        state.renameDraft = "未保存"
        try equal(state.pointerPressed(nil, clickCount: 1), .dismissName)
        try expect(state.renameID == nil)

        state.rename(first)
        state.renameDraft = "仍未保存"
        let dismissOnCard = state.pointerPressed(second, clickCount: 1)
        try equal(dismissOnCard, .dismissName)
        state.pointerClicked(second, click: dismissOnCard, interval: 0.015)
        try expect(state.renameID == nil)
        try await Task.sleep(for: .milliseconds(100))
        try expect(!pasted)

        state.rename(first)
        state.renameDraft = "第三次未保存"
        state.pointerClicked(second, click: state.pointerPressed(second, clickCount: 1), interval: 0.015)
        let switchCard = state.pointerPressed(second, clickCount: 2)
        try equal(switchCard, .double)
        state.pointerClicked(try unwrap(store.clips.first), click: switchCard)
        try equal(state.renameID, second.id)
        try equal(state.renameDraft, "第二个名称")
        try equal(store.clips.first(where: { $0.id == first.id })?.name, "已保存的名称")
        try await Task.sleep(for: .milliseconds(100))
        try expect(!pasted)
    }

    func testPointerSelectionUpdatesBeforePaste() async throws {
        let store = ClipboardStore(directory: nil)
        try expect(store.record(text("第一张")))
        let first = try unwrap(store.clips.first)
        try expect(store.record(text("第二张")))
        let second = try unwrap(store.clips.first)
        let state = ShelfState(store: store)
        var pasted: [UUID] = []
        state.use = { id, paste in
            if paste { pasted.append(id) }
            return .pasted
        }

        state.pointerClicked(first, click: state.pointerPressed(first, clickCount: 1), interval: 0.015)
        try equal(state.selectedID, first.id)
        state.pointerClicked(second, click: state.pointerPressed(second, clickCount: 1), interval: 0.015)
        try equal(state.selectedID, second.id)
        try expect(pasted.isEmpty)
        try await Task.sleep(for: .milliseconds(100))
        try equal(pasted, [second.id])

        state.pointerClicked(second, click: state.pointerPressed(second, clickCount: 1), interval: 0.015)
        state.moveSelection(1)
        try equal(state.selectedID, first.id)
        try await Task.sleep(for: .milliseconds(100))
        try equal(pasted, [second.id])
    }

    func testClipboardRestorePreservesFormatsAndItemsWithoutNewHistory() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let store = ClipboardStore(directory: nil)

        try expect(text("启动前的内容").write(to: board))
        store.startMonitoring(board)
        store.captureChanges(from: board)
        try expect(store.clips.isEmpty)

        let string = NSPasteboard.PasteboardType.string.rawValue
        let html = NSPasteboard.PasteboardType.html.rawValue
        let payload = ClipboardPayload(items: [
            [.init(type: string, data: Data("你好".utf8)),
             .init(type: html, data: Data("<b>你好</b>".utf8))],
            [.init(type: string, data: Data("世界".utf8))]
        ])
        try expect(payload.write(to: board))
        store.captureChanges(from: board)
        let first = try unwrap(store.clips.first)
        try equal(first.preview, "你好\n世界")

        try expect(text("新内容").write(to: board))
        store.captureChanges(from: board)
        let order = store.clips.map(\.id)
        try expect(store.restore(first.id, to: board))
        try equal(board.pasteboardItems?.count, 2)
        try equal(board.pasteboardItems?.first?.string(forType: .html), "<b>你好</b>")
        try equal(board.pasteboardItems?.last?.string(forType: .string), "世界")
        store.captureChanges(from: board)
        try equal(store.clips.map(\.id), order)

        let secret = NSPasteboardItem()
        secret.setString("hidden", forType: .string)
        secret.setData(Data(), forType: .init("org.nspasteboard.ConcealedType"))
        board.clearContents()
        try expect(board.writeObjects([secret]))
        store.captureChanges(from: board)
        try equal(store.clips.map(\.id), order)
    }
}
