import AppKit
import SwiftUI

@MainActor
final class ShelfState: ObservableObject {
    enum Route: Equatable { case history, settings, group, rename }
    enum UseResult {
        case pasted, copied, needsPermission, unavailable
    }

    let store: ClipboardStore
    @Published var route: Route = .history
    @Published var groupID: UUID?
    @Published var selectedID: UUID?
    @Published var previewID: UUID?
    @Published var query = ""
    @Published var notice: String?
    @Published var draft = ClipGroup(name: "", icon: "star.fill")
    @Published var editingGroup = false
    @Published var renameID: UUID?
    @Published var renameDraft = ""
    @Published var canAutoPaste = false
    @Published var captureBlocked = false
    @Published var shortcutAvailable = true

    var close: () -> Void = {}
    var use: (UUID, Bool) -> UseResult = { _, _ in .unavailable }
    var requestPermission: () -> Void = {}

    init(store: ClipboardStore) { self.store = store }

    var visible: [Clip] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return store.clips.filter { clip in
            (groupID.map { clip.groups.contains($0) } ?? (store.showGroupedInHistory || clip.groups.isEmpty)) &&
                (search.isEmpty || clip.preview.localizedStandardContains(search) ||
                 (clip.name?.localizedStandardContains(search) ?? false) ||
                 (clip.details?.localizedStandardContains(search) ?? false))
        }
    }

    func showHistory() {
        route = .history
        notice = nil
        ensureSelection()
    }

    func selectGroup(_ id: UUID?) {
        previewID = nil
        groupID = id
        selectedID = visible.first?.id
        notice = nil
    }

    func ensureSelection() {
        if !visible.contains(where: { $0.id == selectedID }) {
            selectedID = visible.first?.id
        }
    }

    func moveSelection(_ offset: Int) {
        let clips = visible
        guard !clips.isEmpty else { return }
        let current = clips.firstIndex { $0.id == selectedID } ?? 0
        selectedID = clips[min(max(current + offset, 0), clips.count - 1)].id
    }

    func perform(_ id: UUID? = nil, paste: Bool) {
        guard let id = id ?? selectedID else { return }
        previewID = nil
        selectedID = id
        switch use(id, paste) {
        case .pasted: break
        case .copied: notice = "已放回剪贴板"
        case .needsPermission: notice = "已复制。按 Esc 返回原应用，再按 ⌘V。"
        case .unavailable: notice = "无法恢复这条剪贴记录。"
        }
    }

    func setMembership(_ id: UUID, in group: ClipGroup, included: Bool) {
        previewID = nil
        guard store.setMembership(clip: id, group: group.id, included: included) else { return }
        ensureSelection()
        notice = included ? "已归入「\(group.name)」" : "已移出「\(group.name)」"
    }

    func rename(_ clip: Clip) {
        previewID = nil
        renameID = clip.id
        renameDraft = clip.name ?? ""
        notice = nil
        route = .rename
    }

    func saveName() {
        guard let id = renameID, store.renameClip(id, name: renameDraft) else {
            notice = store.storageError ?? "名称最多 80 个字符。"
            return
        }
        showHistory()
    }

    func edit(_ group: ClipGroup? = nil) {
        draft = group ?? ClipGroup(name: "", icon: "star.fill")
        editingGroup = group != nil
        notice = nil
        route = .group
    }

    func saveDraft() {
        guard store.saveGroup(draft) else {
            notice = store.storageError ?? "请使用 1–24 个字符，并避免使用已有的分组名称。"
            return
        }
        selectGroup(draft.id)
        showHistory()
    }

    func handleEscape() {
        if previewID != nil { previewID = nil }
        else if route != .history { showHistory() }
        else { close() }
    }
}
