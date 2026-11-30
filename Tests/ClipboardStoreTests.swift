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
    static func main() throws {
        let tests = Self()
        try tests.testRetentionAndMultipleGroupsSurviveRestart()
        try tests.testRecopyRefreshesTimeAndKeepsMembership()
        try tests.testClipboardRestorePreservesFormatsAndItemsWithoutNewHistory()
        print("Passed 3 clipboard smoke tests")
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
        store.toggleMembership(clip: savedID, group: groupA.id, now: start)
        store.toggleMembership(clip: savedID, group: groupB.id, now: start)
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
        reloaded.toggleMembership(clip: savedID, group: groupB.id, now: expiry)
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
        store.toggleMembership(clip: original.id, group: group.id, now: start)
        let later = start.addingTimeInterval(100)
        store.record(text("同一条"), now: later)
        try equal(store.clips.count, 1)
        try equal(store.clips.first?.id, original.id)
        try equal(store.clips.first?.groups, [group.id])
        try equal(store.clips.first?.copiedAt, later)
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
