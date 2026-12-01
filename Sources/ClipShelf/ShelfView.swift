import AppKit
import SwiftUI

// MARK: - Palette
//
// A smoked-glass tray holding paper slips. Each kind of clip is printed on its own
// stock and cut to its own silhouette, so the shape tells you what it is before you read it.

private enum Palette {
    static let tray = Color(hex: 0x17181B)
    static let chrome = Color(hex: 0xECECEE)
    static let chromeMuted = Color(hex: 0x8E9097)
    static let hairline = Color.white.opacity(0.08)
    static let field = Color.white.opacity(0.07)

    static let paper = Color(hex: 0xF6F6F3)
    static let ticket = Color(hex: 0xDBE6ED)
    static let manila = Color(hex: 0xE5CF9D)
    static let manilaTab = Color(hex: 0xD6BC85)
    static let sheet = Color.white
    static let sheetFold = Color(hex: 0xDADAD6)
    static let sheetLine = Color(hex: 0xE8E8E5)
    static let photo = Color(hex: 0xFBFBFA)
    static let ink = Color(hex: 0x1F2023)

    static let marker = Color(hex: 0xF4D35E)
    static let nameInk = Color(hex: 0x604519)
    static let namePaper = Color(hex: 0xF5E4AB)
    static let seal = Color(hex: 0xB8322A)
    static let sealInk = Color(hex: 0xFBEEE8)
    static let key = Color(hex: 0xE9E9E6)
    static let ok = Color(hex: 0x7BC88F)
}

private extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

private let trayRadius: CGFloat = 18
private let trayCoordinates = "ClipShelfTray"

private enum ShelfRegion: Hashable {
    case groupBar, cardBar
    case group(UUID), card(UUID), menu(UUID), nameField(UUID)
}

private struct ShelfFrames: PreferenceKey {
    static let defaultValue: [ShelfRegion: CGRect] = [:]

    static func reduce(value: inout [ShelfRegion: CGRect], nextValue: () -> [ShelfRegion: CGRect]) {
        value.merge(nextValue()) { _, latest in latest }
    }
}

// MARK: - Shelf

struct ShelfView: View {
    @ObservedObject var state: ShelfState
    @ObservedObject var store: ClipboardStore
    @FocusState private var searchFocused: Bool
    @FocusState private var nameFocused: Bool
    @State private var confirmGroup: ClipGroup?
    @State private var frames: [ShelfRegion: CGRect] = [:]
    @State private var drag: (clip: Clip, location: CGPoint)?
    @Namespace private var marker

    var body: some View {
        VStack(spacing: 0) {
            header
            Group {
                switch state.route {
                case .history: history
                case .settings: settings
                case .group: groupEditor
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(Palette.chrome)
        .background {
            ShelfDragGesture(clipAt: clip(at:), insideNameField: isInsideNameField(_:),
                             pressed: state.pointerPressed(_:clickCount:),
                             clicked: { state.pointerClicked($0, click: $1) }, moved: { clip, point in
                state.previewID = nil
                drag = (clip, point)
            }, ended: finishDrag(_:at:), reset: { if drag != nil { drag = nil } })
            .accessibilityHidden(true)
        }
        .background {
            ZStack {
                VisualEffectBackground(cornerRadius: trayRadius)
                Palette.tray.opacity(0.80)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: trayRadius, style: .continuous))
        .coordinateSpace(name: trayCoordinates)
        .onPreferenceChange(ShelfFrames.self) { frames = $0 }
        .overlay {
            RoundedRectangle(cornerRadius: trayRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .topLeading) {
            if let drag {
                Label(drag.clip.name ?? drag.clip.preview, systemImage: drag.clip.kind.icon)
                    .lineLimit(1)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 10)
                    .frame(width: 146, height: 29, alignment: .leading)
                    .background(Palette.marker, in: RoundedRectangle(cornerRadius: 6))
                    .shadow(color: .black.opacity(0.4), radius: 5, y: 2)
                    .offset(x: max(8, drag.location.x - 73), y: drag.location.y + 10)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            }
        }
        .environment(\.colorScheme, .dark)
        .onChange(of: state.visible.map(\.id)) { ids in
            state.ensureSelection()
            if let previewID = state.previewID, !ids.contains(previewID) { state.previewID = nil }
            if let renameID = state.renameID, !ids.contains(renameID) { state.cancelName() }
        }
        .onChange(of: state.route) { route in
            state.previewID = nil
            state.cancelName()
            state.cancelPointerPaste()
            drag = nil
            searchFocused = false
            nameFocused = false
            if route == .group {
                // The field is inserted in this same update; focus it on the next pass.
                DispatchQueue.main.async { nameFocused = true }
            }
        }
        .confirmationDialog("删除分组「\(confirmGroup?.name ?? "")」？", isPresented: Binding(
            get: { confirmGroup != nil },
            set: { if !$0 { confirmGroup = nil } }
        ), titleVisibility: .visible, presenting: confirmGroup) { group in
            Button("删除分组", role: .destructive) {
                if store.deleteGroup(group.id) && state.groupID == group.id {
                    state.selectGroup(nil)
                }
            }
            Button("取消", role: .cancel) {}
        } message: { _ in
            Text("失去最后一个分组的记录会恢复历史过期规则。")
        }
    }

    // MARK: Header

    private var header: some View {
        let targetedGroup = drag.flatMap { dropGroup(at: $0.location)?.id }
        return HStack(spacing: 12) {
            Seal()

            if state.route == .history {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 2) {
                        GroupTab(name: "全部", icon: "clock", count: nil,
                                 active: state.groupID == nil, namespace: marker) { select(nil) }
                        ForEach(store.groups) { group in
                            GroupTab(name: group.name, icon: group.icon, count: memberCount(group.id),
                                     active: state.groupID == group.id, namespace: marker,
                                     dropTarget: targetedGroup == group.id) {
                                select(group.id)
                            }
                            .background {
                                GeometryReader { geometry in
                                    Color.clear.preference(key: ShelfFrames.self,
                                                           value: [.group(group.id): geometry.frame(in: .named(trayCoordinates))])
                                }
                            }
                                .contextMenu {
                                    Button("编辑分组…") { state.edit(group) }
                                    Button("删除分组…", role: .destructive) { confirmGroup = group }
                                }
                        }
                        AddGroupButton { state.edit() }
                            .padding(.leading, 6)
                    }
                    .padding(.vertical, 2)
                }
                .background {
                    GeometryReader { geometry in
                        Color.clear.preference(key: ShelfFrames.self, value: [.groupBar: geometry.frame(in: .named(trayCoordinates))])
                    }
                }

                searchField
                ChromeIconButton(systemName: "gearshape", label: "设置") {
                    state.notice = nil
                    state.route = .settings
                }
            } else {
                Text(routeTitle)
                    .font(.system(size: 15, weight: .semibold))
                Spacer(minLength: 12)
                Button { state.showHistory() } label: {
                    Label("返回剪贴栏", systemImage: "chevron.left")
                }
                .buttonStyle(GhostButtonStyle())
            }

            ChromeIconButton(systemName: "xmark", label: "关闭面板") { state.close() }
        }
        .padding(.leading, 18)
        .padding(.trailing, 14)
        .frame(height: 54)
    }

    private var routeTitle: String {
        switch state.route {
        case .settings: "设置"
        case .group: state.editingGroup ? "编辑分组" : "新建分组"
        case .history: ""
        }
    }

    private var searchField: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Palette.chromeMuted)
            TextField("搜索剪贴记录", text: $state.query)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .foregroundStyle(Palette.chrome)
                .focused($searchFocused)
                .accessibilityLabel("搜索剪贴记录")
                .onSubmit { searchFocused = false }
            if !state.query.isEmpty {
                Button { state.query = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.chromeMuted)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清空搜索")
            }
        }
        .padding(.horizontal, 10)
        .frame(width: 230, height: 30)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.field))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(searchFocused ? Palette.marker.opacity(0.7) : Color.white.opacity(0.06), lineWidth: 1)
        }
        .animation(.easeOut(duration: 0.15), value: searchFocused)
    }

    // MARK: History

    private var history: some View {
        let clips = state.visible
        return VStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                ShelfLedge()
                if clips.isEmpty {
                    emptyShelf
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.bottom, 14)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 14) {
                                ForEach(Array(clips.enumerated()), id: \.element.id) { offset, clip in
                                    SlipView(clip: clip,
                                             index: offset,
                                             selected: state.selectedID == clip.id,
                                             memberGroups: store.groups.filter { clip.groups.contains($0.id) },
                                             thumbnail: clip.kind == .image ? store.thumbnail(for: clip.id) : nil,
                                             store: store,
                                             previewID: $state.previewID,
                                             editingName: state.renameID == clip.id,
                                             renameDraft: $state.renameDraft,
                                             previewSuppressed: drag != nil || state.renameID != nil,
                                             saveName: state.saveName,
                                             paste: { if drag == nil { state.perform(clip.id, paste: true) } },
                                             actions: clipActions(clip))
                                        .id(clip.id)
                                }
                            }
                            .padding(.horizontal, 20)
                            .padding(.top, 22)
                            .padding(.bottom, 12)
                            .background { HorizontalWheelScroll { state.previewID = nil } }
                        }
                        .background {
                            GeometryReader { geometry in
                                Color.clear.preference(key: ShelfFrames.self, value: [.cardBar: geometry.frame(in: .named(trayCoordinates))])
                            }
                        }
                        .onChange(of: state.selectedID) { id in
                            // A card selected by the pointer is already in view. Keep it under
                            // the pointer while waiting to see whether a second click follows.
                            guard let id, id != state.lastClickedCard, state.renameID == nil else { return }
                            withAnimation(.easeOut(duration: 0.18)) { proxy.scrollTo(id) }
                        }
                        .onChange(of: state.renameID) { id in
                            guard let id else { return }
                            proxy.scrollTo(id)
                        }
                    }
                }
            }

            statusBar(count: clips.count)
        }
    }

    private func clip(at point: CGPoint) -> Clip? {
        guard state.route == .history, frames[.cardBar]?.contains(point) == true else { return nil }
        return state.visible.first {
            frames[.card($0.id)]?.contains(point) == true && frames[.menu($0.id)]?.contains(point) != true
        }
    }

    private func isInsideNameField(_ point: CGPoint) -> Bool {
        guard let id = state.renameID, frames[.cardBar]?.contains(point) == true else { return false }
        return frames[.nameField(id)]?.contains(point) == true
    }

    private func dropGroup(at point: CGPoint) -> ClipGroup? {
        guard frames[.groupBar]?.contains(point) == true else { return nil }
        return store.groups.first { frames[.group($0.id)]?.contains(point) == true }
    }

    private func finishDrag(_ clip: Clip, at point: CGPoint) {
        drag = nil
        if let group = dropGroup(at: point) { state.setMembership(clip.id, in: group, included: true) }
    }

    private var emptyShelf: some View {
        let searching = !state.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let title: String
        let message: String
        if searching {
            title = "没有找到「\(state.query)」"
            message = "换个关键词，或切换分组再找找。"
        } else if state.groupID != nil {
            title = "这个分组还是空的"
            message = "把任意便签拖到上方的分组标签即可归入。"
        } else if !store.clips.isEmpty {
            title = "记录都已归组"
            message = "切换到上方的分组查看。"
        } else {
            title = "还没有剪贴记录"
            message = "在任意应用里按 ⌘C，复制的内容会出现在这里。"
        }
        return HStack(spacing: 18) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                .foregroundStyle(Color.white.opacity(0.22))
                .frame(width: 58, height: 72)
                .overlay {
                    Image(systemName: searching ? "magnifyingglass" : "doc.on.clipboard")
                        .font(.system(size: 18, weight: .light))
                        .foregroundStyle(Palette.chromeMuted)
                }
                .rotationEffect(.degrees(-3))
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Text(message).font(.system(size: 12)).foregroundStyle(Palette.chromeMuted)
            }
        }
    }

    private func statusBar(count: Int) -> some View {
        HStack(spacing: 16) {
            if let notice = store.storageError ?? state.notice ?? (state.captureBlocked ? "系统阻止了拾贴读取剪贴板，请在系统设置中允许。" : nil) {
                Label(notice, systemImage: "info.circle")
                    .foregroundStyle(Palette.marker)
                    .lineLimit(1)
            } else if state.renameID == nil {
                Text("\(count) 条记录").foregroundStyle(Palette.chromeMuted)
            }
            Spacer(minLength: 0)
            if state.renameID != nil {
                KeyHint(keys: ["↵"], label: "保存名称")
                KeyHint(keys: ["esc"], label: "取消")
            } else {
                KeyHint(keys: ["←", "→"], label: "选择")
                KeyHint(keys: ["↵"], label: "粘贴")
                KeyHint(keys: ["⇧", "↵"], label: "仅复制")
                KeyHint(keys: ["esc"], label: "关闭")
            }
        }
        .font(.system(size: 11.5))
        .padding(.horizontal, 18)
        .frame(height: 34)
    }

    @ViewBuilder
    private func clipActions(_ clip: Clip) -> some View {
        Button("粘贴") { state.perform(clip.id, paste: true) }
        Button("仅复制到剪贴板") { state.perform(clip.id, paste: false) }
        Button(clip.name == nil ? "设置名称…" : "编辑名称…") { state.rename(clip) }
        if !store.groups.isEmpty {
            Menu("归入分组") {
                ForEach(store.groups) { group in
                    Button {
                        state.setMembership(clip.id, in: group, included: !clip.groups.contains(group.id))
                    } label: {
                        Label(group.name, systemImage: clip.groups.contains(group.id) ? "checkmark" : group.icon)
                    }
                }
            }
        }
        Divider()
        Button("删除记录", role: .destructive) { store.deleteClip(clip.id) }
    }

    private func select(_ id: UUID?) {
        withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) { state.selectGroup(id) }
    }

    private func memberCount(_ group: UUID) -> Int {
        store.clips.reduce(0) { $0 + ($1.groups.contains(group) ? 1 : 0) }
    }

    // MARK: Settings

    private var settings: some View {
        HStack(alignment: .top, spacing: 0) {
            SettingsColumn(title: "历史保留时间") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 4)], alignment: .leading, spacing: 4) {
                    ForEach(Retention.allCases) { item in
                        let active = store.retention == item
                        Button {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) { _ = store.setRetention(item) }
                        } label: {
                            Text(item.label)
                                .font(.system(size: 12, weight: active ? .semibold : .regular))
                                .foregroundStyle(active ? Palette.ink : Palette.chrome)
                                .frame(maxWidth: .infinity)
                                .frame(height: 28)
                                .background {
                                    if active {
                                        MarkerSwipe().matchedGeometryEffect(id: "retention", in: marker)
                                    } else {
                                        RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Palette.field)
                                    }
                                }
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(active ? .isSelected : [])
                    }
                }
                Text("按最近一次复制时间计算。缩短后会立即清理过期记录；放进分组的内容不会过期。")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.chromeMuted)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                Toggle("在「全部」显示已归组记录", isOn: Binding(
                    get: { store.showGroupedInHistory },
                    set: { store.setShowGroupedInHistory($0) }
                ))
                .font(.system(size: 12))
                Spacer(minLength: 0)
                if let error = store.storageError {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.marker)
                }
            }

            ColumnRule()

            SettingsColumn(title: "分组") {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(store.groups) { group in
                            GroupRow(group: group, count: memberCount(group.id),
                                     edit: { state.edit(group) },
                                     delete: { confirmGroup = group })
                        }
                    }
                }
                .padding(.horizontal, -8)
                Button { state.edit() } label: {
                    Label("新建分组", systemImage: "plus")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Palette.marker)
                }
                .buttonStyle(.plain)
            }

            ColumnRule()

            SettingsColumn(title: "快捷键与粘贴") {
                ShortcutRow(label: state.shortcutAvailable ? "打开剪贴栏" : "打开剪贴栏（快捷键被占用）",
                            keys: ["⌘", "⇧", "V"])
                ShortcutRow(label: "粘贴第 1–9 条", keys: ["⌘", "1–9"])
                ShortcutRow(label: "仅复制，不粘贴", keys: ["⇧", "↵"])
                Spacer(minLength: 0)
                if state.canAutoPaste {
                    HStack(spacing: 8) {
                        Circle().fill(Palette.ok).frame(width: 7, height: 7)
                            .background(Circle().fill(Palette.ok.opacity(0.2)).frame(width: 13, height: 13))
                        Text("自动粘贴已开启").font(.system(size: 12))
                    }
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Button(action: state.requestPermission) {
                            Label("开启自动粘贴", systemImage: "arrow.up.forward.app")
                        }
                        .buttonStyle(PaperButtonStyle())
                        Text("授予「辅助功能」权限后，选中记录会直接贴回原来的应用。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Palette.chromeMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(.top, 4)
        .padding(.bottom, 18)
    }

    // MARK: Group editor

    private var groupEditor: some View {
        HStack(alignment: .top, spacing: 0) {
            SettingsColumn(title: "分组名称") {
                TextField("例如：工作素材", text: $state.draft.name)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15, weight: .medium))
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.field))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(nameFocused ? Palette.marker.opacity(0.7) : Palette.hairline, lineWidth: 1)
                    }
                    .focused($nameFocused)
                    .onSubmit { state.saveDraft() }

                HStack(spacing: 10) {
                    Text("在剪贴栏中显示为")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.chromeMuted)
                    HStack(spacing: 5) {
                        Image(systemName: state.draft.icon).font(.system(size: 10.5, weight: .semibold))
                        Text(state.draft.name.trimmingCharacters(in: .whitespaces).isEmpty ? "分组名称" : state.draft.name)
                            .lineLimit(1)
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(MarkerSwipe())
                }

                Text(state.notice ?? "放进分组的记录不会过期，可以同时属于多个分组。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(state.notice == nil ? Palette.chromeMuted : Palette.marker)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 0)

                HStack(spacing: 8) {
                    Button("取消") { state.showHistory() }
                        .buttonStyle(GhostButtonStyle())
                    Button(state.editingGroup ? "保存修改" : "创建分组") { state.saveDraft() }
                        .buttonStyle(PaperButtonStyle())
                }
            }

            ColumnRule()

            SettingsColumn(title: "图标") {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(34), spacing: 6), count: 12),
                          alignment: .leading, spacing: 6) {
                    ForEach(ClipGroup.icons, id: \.self) { icon in
                        let active = state.draft.icon == icon
                        Button {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) { state.draft.icon = icon }
                        } label: {
                            Image(systemName: icon)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(active ? Palette.ink : Palette.chromeMuted)
                                .frame(width: 34, height: 30)
                                .background {
                                    if active {
                                        MarkerSwipe().matchedGeometryEffect(id: "icon", in: marker)
                                    } else {
                                        RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Palette.field)
                                    }
                                }
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(icon)
                        .accessibilityAddTraits(active ? .isSelected : [])
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: 520)
        }
        .padding(.top, 4)
        .padding(.bottom, 18)
    }
}

// MARK: - Slip

private struct SlipView<Actions: View>: View {
    let clip: Clip
    let index: Int
    let selected: Bool
    let memberGroups: [ClipGroup]
    let thumbnail: NSImage?
    let store: ClipboardStore
    @Binding var previewID: UUID?
    let editingName: Bool
    @Binding var renameDraft: String
    let previewSuppressed: Bool
    let saveName: () -> Void
    let paste: () -> Void
    let actions: Actions

    @State private var hovering = false
    @State private var hoverTask: Task<Void, Never>?
    @FocusState private var nameFocused: Bool

    static var width: CGFloat { 192 }
    static var ticketNotch: CGFloat { 62 }
    static var folderTab: CGFloat { 14 }

    private var showMenu: Bool { hovering || selected }
    private var isCode: Bool { clip.kind == .text && looksLikeCode(clip.preview) }

    var body: some View {
        Button(action: paste) {
            ZStack(alignment: .topLeading) {
                paper
                content
            }
            .foregroundStyle(Palette.ink)
            .frame(width: Self.width)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(SlipButtonStyle())
        .accessibilityLabel("\(clip.kind.title)：\(clip.name ?? clip.preview)")
        .accessibilityHint("单击粘贴，双击编辑便签名称")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .background(alignment: .topLeading) {
            // A sticky flag tucked behind the slip marks the one you have picked up.
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(Palette.marker)
                .frame(width: 26, height: 18)
                .offset(x: 16, y: selected ? -9 : 2)
                .opacity(selected ? 1 : 0)
        }
        .overlay(alignment: .bottomTrailing) {
            Menu { actions } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Palette.ink.opacity(0.55))
                    .frame(width: 26, height: 18)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .environment(\.colorScheme, .light)
            .fixedSize()
            .help("记录操作")
            .accessibilityLabel("记录操作")
            .padding(.trailing, 8)
            .padding(.bottom, 8)
            .opacity(showMenu ? 1 : 0)
            .allowsHitTesting(showMenu)
            .background {
                if showMenu {
                    GeometryReader { geometry in
                        Color.clear.preference(key: ShelfFrames.self,
                                               value: [.menu(clip.id): geometry.frame(in: .named(trayCoordinates))])
                    }
                }
            }
        }
        .contextMenu { actions }
        .overlay(alignment: .topLeading) {
            if editingName {
                nameField
                    .background {
                        GeometryReader { geometry in
                            Color.clear.preference(key: ShelfFrames.self,
                                                   value: [.nameField(clip.id): geometry.frame(in: .named(trayCoordinates))])
                        }
                    }
                    .padding(nameInsets)
            }
        }
        .rotationEffect(.degrees(selected && !editingName ? -0.6 : 0), anchor: .bottom)
        .offset(y: selected ? -10 : (hovering ? -3 : 0))
        .animation(.easeOut(duration: 0.14), value: selected)
        .animation(.easeOut(duration: 0.14), value: hovering)
        .background {
            GeometryReader { geometry in
                Color.clear.preference(key: ShelfFrames.self,
                                       value: [.card(clip.id): geometry.frame(in: .named(trayCoordinates))])
            }
        }
        .onChange(of: previewSuppressed) { if $0 { hoverTask?.cancel() } }
        .onHover { inside in
            hovering = inside
            if inside { schedulePreview(show: true) }
            else if previewID == clip.id { schedulePreview(show: false) }
            else { hoverTask?.cancel() }
        }
        .background {
            ClipPreviewAnchor(clip: clip, store: store, isPresented: previewID == clip.id) { inside in
                if inside { hoverTask?.cancel() }
                else if !hovering { schedulePreview(show: false) }
            }
        }
        .onDisappear { hoverTask?.cancel() }
    }

    private func schedulePreview(show: Bool) {
        hoverTask?.cancel()
        hoverTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(show ? 550 : 380))
            guard !Task.isCancelled else { return }
            if show && hovering && !previewSuppressed { previewID = clip.id }
            if !show && previewID == clip.id { previewID = nil }
        }
    }

    // MARK: Paper stock & silhouette

    @ViewBuilder
    private var paper: some View {
        switch clip.kind {
        case .text:
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Palette.paper)
                .modifier(PaperShadow(lifted: selected))
        case .link:
            TicketShape(notchY: Self.ticketNotch)
                .fill(Palette.ticket)
                .overlay {
                    Perforation(y: Self.ticketNotch, inset: 13)
                        .stroke(Palette.ink.opacity(0.22), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                }
                .modifier(PaperShadow(lifted: selected))
        case .image:
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(Palette.photo)
                .modifier(PaperShadow(lifted: selected))
        case .files:
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Palette.manilaTab)
                    .frame(width: 88, height: Self.folderTab + 8)
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Palette.manila)
                    .padding(.top, Self.folderTab)
            }
            .compositingGroup()
            .modifier(PaperShadow(lifted: selected))
        case .document:
            DogEarShape(fold: 20)
                .fill(Palette.sheet)
                .overlay { FoldShape(fold: 20).fill(Palette.sheetFold) }
                .modifier(PaperShadow(lifted: selected))
        }
    }

    // MARK: Printed content

    @ViewBuilder
    private var content: some View {
        switch clip.kind {
        case .text:
            VStack(alignment: .leading, spacing: 0) {
                printedName
                Text(clip.preview)
                    .font(isCode ? .system(size: 11.5, weight: .medium, design: .monospaced)
                                 : .system(size: 13.5, weight: .medium))
                    .lineSpacing(isCode ? 3 : 4.5)
                    .lineLimit(isCode ? 8 : 5)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                footer()
            }
            .padding(EdgeInsets(top: 14, leading: 14, bottom: 10, trailing: 14))

        case .link:
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    printedName
                    Text(displayHost)
                        .font(.system(size: hasNameSlot ? 11 : 16, weight: .semibold))
                        .foregroundStyle(Palette.ink.opacity(hasNameSlot ? 0.72 : 1))
                        .lineLimit(hasNameSlot ? 1 : 2)
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .frame(height: 40, alignment: .topLeading)
                Spacer().frame(height: Self.ticketNotch - 14 - 40 + 10)
                Text(clip.preview)
                    .font(.system(size: 11.5))
                    .lineSpacing(2)
                    .foregroundStyle(Palette.ink.opacity(0.7))
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                footer()
            }
            .padding(EdgeInsets(top: 14, leading: 14, bottom: 10, trailing: 14))

        case .image:
            VStack(alignment: .leading, spacing: 0) {
                printedName.padding(.horizontal, 4)
                Color(hex: 0xE4E4E0)
                    .overlay {
                        if let thumbnail {
                            Image(nsImage: thumbnail)
                                .resizable()
                                .scaledToFill()
                        } else {
                            Image(systemName: "photo")
                                .font(.system(size: 22, weight: .light))
                                .foregroundStyle(Palette.ink.opacity(0.35))
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 1.5, style: .continuous))
                footer(extra: clip.details)
                    .padding(.horizontal, 4)
                    .padding(.top, 7)
            }
            .padding(EdgeInsets(top: 7, leading: 7, bottom: 10, trailing: 7))

        case .files:
            ZStack(alignment: .topLeading) {
                if let folder = clip.details {
                    Text(folder)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Palette.ink.opacity(0.62))
                        .lineLimit(1)
                        .frame(maxWidth: 70, alignment: .leading)
                        .padding(.leading, 10)
                        .padding(.top, 2)
                }
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 0) {
                        printedName
                        Text(clip.preview)
                            .font(.system(size: 14, weight: .semibold))
                            .lineSpacing(2)
                            .lineLimit(3)
                    }
                    if let ext = fileExtension {
                        Text(ext)
                            .font(.system(size: 9.5, weight: .bold))
                            .tracking(0.5)
                            .foregroundStyle(Palette.ink.opacity(0.65))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .overlay {
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .strokeBorder(Palette.ink.opacity(0.45), lineWidth: 1.2)
                            }
                    }
                    Spacer(minLength: 0)
                    footer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(EdgeInsets(top: Self.folderTab + 12, leading: 14, bottom: 10, trailing: 14))
            }

        case .document:
            VStack(alignment: .leading, spacing: 0) {
                printedName.padding(.trailing, 12)
                Text(clip.preview)
                    .font(.system(size: 13.5, weight: .semibold))
                    .lineLimit(2)
                    .padding(.trailing, 20)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach([0.92, 0.78, 0.88, 0.46], id: \.self) { fraction in
                        Capsule().fill(Palette.sheetLine)
                            .frame(width: (Self.width - 28) * fraction, height: 4)
                    }
                }
                .padding(.top, 12)
                Spacer(minLength: 0)
                footer()
            }
            .padding(EdgeInsets(top: 14, leading: 14, bottom: 10, trailing: 14))
            .overlay(alignment: .bottomTrailing) {
                Text("PDF")
                    .font(.system(size: 10.5, weight: .heavy))
                    .tracking(0.8)
                    .foregroundStyle(Palette.seal)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .overlay {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .strokeBorder(Palette.seal, lineWidth: 1.5)
                    }
                    .rotationEffect(.degrees(-9))
                    .opacity(0.85)
                    .padding(.trailing, 16)
                    .padding(.bottom, 40)
            }
        }
    }

    private var hasNameSlot: Bool { clip.name != nil || editingName }

    private var nameInsets: EdgeInsets {
        switch clip.kind {
        case .image: EdgeInsets(top: 7, leading: 11, bottom: 0, trailing: 11)
        case .files: EdgeInsets(top: Self.folderTab + 12, leading: 14, bottom: 0, trailing: 14)
        case .document: EdgeInsets(top: 14, leading: 14, bottom: 0, trailing: 26)
        case .text, .link: EdgeInsets(top: 14, leading: 14, bottom: 0, trailing: 14)
        }
    }

    @ViewBuilder
    private var printedName: some View {
        if editingName {
            Color.clear.frame(height: 23).padding(.bottom, 5)
        } else if let name = clip.name {
            nameStrip {
                Text(name).lineLimit(1)
            }
            .padding(.bottom, 5)
        }
    }

    private var nameField: some View {
        nameStrip {
            TextField("便签名称", text: $renameDraft)
                .textFieldStyle(.plain)
                .focused($nameFocused)
                .tint(Palette.nameInk)
                .environment(\.colorScheme, .light)
                .accessibilityLabel("便签名称")
                .onSubmit(saveName)
                .onAppear { DispatchQueue.main.async { nameFocused = true } }
        }
    }

    private func nameStrip<Label: View>(@ViewBuilder label: () -> Label) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "tag").font(.system(size: 9.5, weight: .semibold))
                .accessibilityHidden(true)
            label()
        }
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(Palette.nameInk)
        .padding(.horizontal, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 23)
        .background(Palette.namePaper, in: RoundedRectangle(cornerRadius: 4))
        .overlay {
            if editingName {
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(Palette.nameInk.opacity(0.47))
                    .allowsHitTesting(false)
            }
        }
    }

    private func footer(extra: String? = nil) -> some View {
        HStack(spacing: 6) {
            Text(relativeDate(clip.copiedAt)).lineLimit(1)
            if let extra {
                Text(extra).lineLimit(1)
            }
            if !memberGroups.isEmpty {
                HStack(spacing: 3) {
                    ForEach(memberGroups) { group in
                        Image(systemName: group.icon).font(.system(size: 8.5, weight: .semibold))
                    }
                }
                .accessibilityLabel("已归入 \(memberGroups.map(\.name).joined(separator: "、"))")
            }
            Spacer(minLength: 0)
            if index < 9 {
                Text("⌘\(index + 1)")
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .opacity(showMenu ? 0 : 1)
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(Palette.ink.opacity(0.52))
        .frame(height: 16)
    }

    private var displayHost: String {
        let host = clip.details ?? clip.preview
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    private var fileExtension: String? {
        let ext = (clip.preview as NSString).pathExtension
        return ext.isEmpty || ext.count > 6 ? nil : ext.uppercased()
    }
}

private func looksLikeCode(_ text: String) -> Bool {
    guard text.contains("\n") else { return false }
    let markers = ["{", "}", ";", "=>", "->", "func ", "def ", "import ", "const ", "let ", "</", "#include", "return "]
    return markers.reduce(0) { $0 + (text.contains($1) ? 1 : 0) } >= 2
}

private func relativeDate(_ date: Date) -> String {
    let minutes = max(0, Int(Date().timeIntervalSince(date) / 60))
    if minutes == 0 { return "刚刚" }
    if minutes < 60 { return "\(minutes) 分钟前" }
    if minutes < 1440 { return "\(minutes / 60) 小时前" }
    if minutes < 10080 { return "\(minutes / 1440) 天前" }
    return date.formatted(.dateTime.month(.defaultDigits).day().locale(Locale(identifier: "zh_CN")))
}

private struct PaperShadow: ViewModifier {
    var lifted: Bool

    func body(content: Content) -> some View {
        content
            .shadow(color: .black.opacity(0.32), radius: 0.5, x: 0, y: 1)
            .shadow(color: .black.opacity(lifted ? 0.42 : 0.26), radius: lifted ? 14 : 4, x: 0, y: lifted ? 12 : 3)
    }
}

private struct SlipButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - Silhouettes

/// A ticket stub: two semicircular notches mark the tear line between host and full URL.
private struct TicketShape: Shape {
    var notchY: CGFloat
    var notch: CGFloat = 7
    var corner: CGFloat = 6

    func path(in rect: CGRect) -> Path {
        let r = corner
        let y = rect.minY + notchY
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + r, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
        p.addArc(center: CGPoint(x: rect.maxX - r, y: rect.minY + r), radius: r,
                 startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        p.addLine(to: CGPoint(x: rect.maxX, y: y - notch))
        p.addArc(center: CGPoint(x: rect.maxX, y: y), radius: notch,
                 startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: true)
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        p.addArc(center: CGPoint(x: rect.maxX - r, y: rect.maxY - r), radius: r,
                 startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        p.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        p.addArc(center: CGPoint(x: rect.minX + r, y: rect.maxY - r), radius: r,
                 startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        p.addLine(to: CGPoint(x: rect.minX, y: y + notch))
        p.addArc(center: CGPoint(x: rect.minX, y: y), radius: notch,
                 startAngle: .degrees(90), endAngle: .degrees(-90), clockwise: true)
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        p.addArc(center: CGPoint(x: rect.minX + r, y: rect.minY + r), radius: r,
                 startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        p.closeSubpath()
        return p
    }
}

private struct Perforation: Shape {
    var y: CGFloat
    var inset: CGFloat

    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + inset, y: rect.minY + y))
        p.addLine(to: CGPoint(x: rect.maxX - inset, y: rect.minY + y))
        return p
    }
}

/// A sheet of paper with its top-right corner folded over.
private struct DogEarShape: Shape {
    var fold: CGFloat

    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - fold, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + fold))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

private struct FoldShape: Shape {
    var fold: CGFloat

    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.maxX - fold, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - fold, y: rect.minY + fold - 2))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - fold + 2, y: rect.minY + fold),
                       control: CGPoint(x: rect.maxX - fold, y: rect.minY + fold))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + fold))
        p.closeSubpath()
        return p
    }
}

// MARK: - Chrome pieces

/// 「拾贴」 as a small cinnabar seal.
private struct Seal: View {
    var body: some View {
        VStack(spacing: -1) {
            Text("拾")
            Text("贴")
        }
        .font(.custom("Songti SC", size: 12.5).weight(.bold))
        .foregroundStyle(Palette.sealInk)
        .frame(width: 20, height: 34)
        .background(RoundedRectangle(cornerRadius: 3, style: .continuous).fill(Palette.seal))
        .overlay {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .strokeBorder(Palette.sealInk.opacity(0.2), lineWidth: 1)
                .padding(1.5)
        }
        .rotationEffect(.degrees(-2))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("拾贴")
    }
}

/// A highlighter stroke — slightly askew, the way a real one lands on paper.
private struct MarkerSwipe: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(Palette.marker)
            .padding(.vertical, 2)
            .padding(.horizontal, 1)
            .rotationEffect(.degrees(-1.2))
    }
}

private struct ShelfLedge: View {
    var body: some View {
        LinearGradient(colors: [Color.white.opacity(0.07), Color.white.opacity(0.015)],
                       startPoint: .top, endPoint: .bottom)
            .overlay(alignment: .top) {
                Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1)
            }
            .frame(height: 22)
            .allowsHitTesting(false)
    }
}

private struct GroupTab: View {
    let name: String
    let icon: String
    let count: Int?
    let active: Bool
    let namespace: Namespace.ID
    var dropTarget = false
    let action: () -> Void

    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 10.5, weight: .semibold))
                Text(name).lineLimit(1)
                if let count, count > 0 {
                    Text("\(count)")
                        .font(.system(size: 10.5, weight: .medium))
                        .monospacedDigit()
                        .opacity(0.55)
                }
            }
            .font(.system(size: 13, weight: active ? .semibold : .regular))
            .foregroundStyle(active ? Palette.ink : (hovering ? Palette.chrome : Palette.chromeMuted))
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background {
                if active {
                    MarkerSwipe().matchedGeometryEffect(id: "groupMarker", in: namespace)
                } else if dropTarget {
                    RoundedRectangle(cornerRadius: 5).fill(Palette.marker.opacity(0.2))
                }
            }
            .overlay {
                if dropTarget {
                    RoundedRectangle(cornerRadius: 5).strokeBorder(Palette.marker, lineWidth: 1.5)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

private struct AddGroupButton: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(hovering ? Palette.chrome : Palette.chromeMuted)
                .frame(width: 26, height: 26)
                .overlay {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [3, 2.5]))
                        .foregroundStyle(Color.white.opacity(hovering ? 0.35 : 0.18))
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("新建分组")
        .accessibilityLabel("新建分组")
    }
}

private struct ChromeIconButton: View {
    let systemName: String
    let label: String
    var size: CGFloat = 30
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size < 28 ? 10.5 : 13, weight: .medium))
                .foregroundStyle(hovering ? Palette.chrome : Palette.chromeMuted)
                .frame(width: size, height: size)
                .background {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(hovering ? Palette.field : Color.clear)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

private struct Keycap: View {
    let label: String

    var body: some View {
        Text(label)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 5)
            .frame(minWidth: 18, minHeight: 17)
            .background {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Palette.key)
                    .shadow(color: .black.opacity(0.5), radius: 0, x: 0, y: 1)
            }
    }
}

private struct KeyHint: View {
    let keys: [String]
    let label: String

    var body: some View {
        HStack(spacing: 3) {
            ForEach(keys, id: \.self) { Keycap(label: $0) }
            Text(label)
                .foregroundStyle(Palette.chromeMuted)
                .padding(.leading, 3)
        }
    }
}

private struct ShortcutRow: View {
    let label: String
    let keys: [String]

    var body: some View {
        HStack {
            Text(label).font(.system(size: 12)).foregroundStyle(Palette.chromeMuted)
            Spacer(minLength: 8)
            HStack(spacing: 3) {
                ForEach(keys, id: \.self) { Keycap(label: $0) }
            }
        }
    }
}

private struct GroupRow: View {
    let group: ClipGroup
    let count: Int
    let edit: () -> Void
    let delete: () -> Void

    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: group.icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Palette.chromeMuted)
                .frame(width: 16)
            Text(group.name).font(.system(size: 12.5)).lineLimit(1)
            Spacer(minLength: 6)
            if hovering {
                ChromeIconButton(systemName: "pencil", label: "编辑\(group.name)", size: 22, action: edit)
                ChromeIconButton(systemName: "trash", label: "删除\(group.name)", size: 22, action: delete)
            } else {
                Text("\(count) 条")
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundStyle(Palette.chromeMuted)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 30)
        .background {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(hovering ? Color.white.opacity(0.05) : Color.clear)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .contextMenu {
            Button("编辑分组…", action: edit)
            Button("删除分组…", role: .destructive, action: delete)
        }
    }
}

private struct SettingsColumn<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.system(size: 13, weight: .semibold))
            content
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct ColumnRule: View {
    var body: some View {
        Rectangle()
            .fill(Palette.hairline)
            .frame(width: 1)
            .padding(.vertical, 8)
    }
}

private struct PaperButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 14)
            .frame(height: 30)
            .background {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Palette.paper)
                    .shadow(color: .black.opacity(0.35), radius: 0, x: 0, y: 1)
            }
            .opacity(configuration.isPressed ? 0.82 : 1)
            .contentShape(Rectangle())
    }
}

private struct GhostButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(Palette.chrome)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.white.opacity(configuration.isPressed ? 0.12 : 0.07))
            }
            .contentShape(Rectangle())
    }
}

// MARK: - Window material

/// Real behind-window blur, so the tray picks up the colour of whatever is under it.
private struct VisualEffectBackground: NSViewRepresentable {
    var cornerRadius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.maskImage = Self.mask(radius: cornerRadius)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}

    private static func mask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}
