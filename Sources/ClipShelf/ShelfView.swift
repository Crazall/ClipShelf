import SwiftUI

private extension Color {
    static let shell = Color(red: 0.081, green: 0.081, blue: 0.112)
    static let surface = Color(red: 0.125, green: 0.124, blue: 0.161)
    static let elevated = Color(red: 0.160, green: 0.155, blue: 0.195)
    static let ink = Color(red: 0.977, green: 0.957, blue: 0.949)
    static let muted = Color(red: 0.698, green: 0.672, blue: 0.735)
    static let peach = Color(red: 1, green: 0.705, blue: 0.581)
    static let line = Color.white.opacity(0.105)
}

struct ShelfView: View {
    @ObservedObject var state: ShelfState
    @ObservedObject var store: ClipboardStore
    @FocusState private var searchFocused: Bool
    @FocusState private var nameFocused: Bool
    @State private var confirmGroup: ClipGroup?

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Color.line).frame(height: 1)
            switch state.route {
            case .history: history
            case .settings: settings
            case .group: groupEditor
            }
        }
        .foregroundStyle(Color.ink)
        .background {
            RoundedRectangle(cornerRadius: 24)
                .fill(Color.shell.gradient)
                .overlay(alignment: .topLeading) {
                    RadialGradient(colors: [Color.peach.opacity(0.095), .clear], center: .topLeading,
                                   startRadius: 12, endRadius: 410)
                    .clipShape(RoundedRectangle(cornerRadius: 24))
                }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(Color.white.opacity(0.17), lineWidth: 1).allowsHitTesting(false) }
        .environment(\.colorScheme, .dark)
        .onChange(of: state.query) { _ in state.ensureSelection() }
        .onChange(of: store.clips.map(\.id)) { _ in state.ensureSelection() }
        .onChange(of: state.route) { route in
            searchFocused = false
            nameFocused = route == .group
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
            Text("失去最后一个分组的记录将重新按历史保留时间计算。")
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 11).fill(Color.peach)
                Image(systemName: "square.on.square")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color.shell)
            }
            .frame(width: 35, height: 35)
            .accessibilityHidden(true)

            Text("拾贴").font(.system(size: 21, weight: .semibold))
            if state.route != .history {
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(Color.muted)
                Text(state.route == .settings ? "设置" : (state.editingGroup ? "编辑分组" : "新建分组"))
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(Color.muted)
            }

            Spacer(minLength: 10)

            if state.route == .history {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium))
                    TextField("搜索剪贴记录", text: $state.query)
                        .textFieldStyle(.plain)
                        .foregroundStyle(Color.ink)
                        .focused($searchFocused)
                        .accessibilityLabel("搜索剪贴记录")
                        .onSubmit { searchFocused = false }
                    if !state.query.isEmpty {
                        Button { state.query = "" } label: {
                            Image(systemName: "xmark.circle.fill").font(.system(size: 12))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("清空搜索")
                    }
                }
                .font(.system(size: 12))
                .foregroundStyle(Color.muted)
                .padding(.horizontal, 11)
                .frame(width: 205, height: 32)
                .background(Color.surface, in: RoundedRectangle(cornerRadius: 9))
                .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(searchFocused ? Color.peach.opacity(0.75) : Color.line) }
                iconButton("gearshape", label: "设置") {
                    state.notice = nil
                    state.route = .settings
                }
            } else {
                Button { state.showHistory() } label: {
                    Label("返回历史", systemImage: "chevron.left")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 12).frame(height: 32)
                        .background(Color.surface, in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
            }
            iconButton("xmark", label: "关闭面板") { state.close() }
        }
        .padding(.horizontal, 21)
        .frame(height: 61)
    }

    private var history: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        tab("全部历史", icon: "clock", id: nil)
                        ForEach(store.groups) { group in
                            tab(group.name, icon: group.icon, id: group.id)
                                .contextMenu {
                                    Button("编辑分组…") { state.edit(group) }
                                    Button("删除分组…", role: .destructive) { confirmGroup = group }
                                }
                        }
                    }
                }
                iconButton("plus", label: "新建分组", size: 28) { state.edit() }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)

            if state.visible.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: state.query.isEmpty ? "tray" : "magnifyingglass")
                        .font(.system(size: 24, weight: .light)).foregroundStyle(Color.peach)
                    Text(state.query.isEmpty ? "这里还没有剪贴记录" : "没有匹配的记录")
                        .font(.system(size: 15, weight: .semibold))
                    Text(state.query.isEmpty
                         ? (state.groupID == nil ? "在任意应用按 ⌘C，复制的内容会出现在这里。" : "通过记录右上角的菜单，将内容加入这个分组。")
                         : "换一个关键词试试。")
                        .font(.system(size: 12)).foregroundStyle(Color.muted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 10) {
                            ForEach(Array(state.visible.enumerated()), id: \.element.id) { offset, clip in
                                card(clip, index: offset).id(clip.id)
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 2)
                    }
                    .onChange(of: state.selectedID) { id in
                        guard let id else { return }
                        withAnimation(.easeOut(duration: 0.16)) { proxy.scrollTo(id) }
                    }
                }
            }

            HStack(spacing: 12) {
                if let notice = store.storageError ?? state.notice ?? (state.captureBlocked ? "系统已阻止拾贴读取剪贴板。" : nil) {
                    Label(notice, systemImage: "info.circle")
                        .foregroundStyle(Color.peach).lineLimit(1)
                } else {
                    Text("\(state.visible.count) 条记录").foregroundStyle(Color.muted)
                }
                Spacer(minLength: 0)
                shortcut("← →", "选择")
                shortcut("↵", "粘贴")
                shortcut("⇧ ↵", "复制")
                shortcut("esc", "关闭")
            }
            .font(.system(size: 11, weight: .medium))
            .padding(.horizontal, 21)
            .frame(height: 33)
        }
    }

    private func tab(_ name: String, icon: String, id: UUID?) -> some View {
        let active = state.groupID == id
        return Button { state.selectGroup(id) } label: {
            Label(name, systemImage: icon)
                .font(.system(size: 12, weight: active ? .semibold : .medium))
                .lineLimit(1)
                .foregroundStyle(active ? Color.peach : Color.muted)
                .padding(.horizontal, 11)
                .frame(height: 28)
                .background(active ? Color.peach.opacity(0.125) : Color.surface, in: Capsule())
                .overlay { Capsule().strokeBorder(active ? Color.peach.opacity(0.24) : Color.line) }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func card(_ clip: Clip, index: Int) -> some View {
        let active = state.selectedID == clip.id
        let color = accent(for: clip.kind)
        let count = clip.groups.count
        return ZStack(alignment: .topTrailing) {
            Button { state.perform(clip.id, paste: true) } label: {
                VStack(alignment: .leading, spacing: 7) {
                    Label(clip.kind.title, systemImage: clip.kind.icon)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(color)
                        .padding(.horizontal, 7).frame(height: 22)
                        .background(color.opacity(0.105), in: RoundedRectangle(cornerRadius: 6))
                    preview(clip)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    HStack(spacing: 6) {
                        Text(relativeDate(clip.copiedAt)).lineLimit(1)
                        if count > 0 {
                            Image(systemName: "bookmark.fill").font(.system(size: 8)).foregroundStyle(Color.peach)
                        }
                        Spacer(minLength: 0)
                        if index < 9 {
                            Text("⌘\(index + 1)").font(.system(size: 10, weight: .medium, design: .monospaced))
                        }
                    }
                    .font(.system(size: 10, weight: .medium)).foregroundStyle(Color.muted)
                }
                .padding(11)
                .frame(width: 184)
                .frame(maxHeight: .infinity)
                .contentShape(RoundedRectangle(cornerRadius: 13))
                .background(active ? Color.elevated : Color.surface, in: RoundedRectangle(cornerRadius: 13))
                .overlay {
                    RoundedRectangle(cornerRadius: 13)
                        .strokeBorder(active ? Color.peach.opacity(0.82) : Color.line, lineWidth: active ? 1.4 : 1)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(clip.kind.title) \(clip.preview)")
            .accessibilityHint("粘贴这条记录")
            .contextMenu { clipActions(clip) }

            Menu { clipActions(clip) } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.muted)
                    .frame(width: 29, height: 23)
                    .contentShape(Rectangle())
            }
            .frame(width: 29, height: 23)
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .help("记录操作")
            .accessibilityLabel("记录操作")
            .padding(9)
        }
        .frame(width: 184)
    }

    @ViewBuilder
    private func preview(_ clip: Clip) -> some View {
        switch clip.kind {
        case .image:
            if let image = store.thumbnail(for: clip.id) {
                GeometryReader { geometry in
                    Image(nsImage: image).resizable().scaledToFit()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .background(Color.black.opacity(0.22))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
            } else {
                Text(clip.preview).font(.system(size: 14, weight: .medium))
            }
        case .link, .files, .document:
            VStack(alignment: .leading, spacing: 4) {
                if let details = clip.details {
                    Text(details).font(.system(size: 10, weight: .medium))
                        .foregroundStyle(accent(for: clip.kind)).lineLimit(1)
                }
                Text(clip.preview).font(.system(size: 13, weight: .medium)).lineLimit(3)
            }
        case .text:
            Text(clip.preview).font(.system(size: 14, weight: .medium)).lineSpacing(3).lineLimit(4)
        }
    }

    @ViewBuilder
    private func clipActions(_ clip: Clip) -> some View {
        Button("粘贴") { state.perform(clip.id, paste: true) }
        Button("复制回剪贴板") { state.perform(clip.id, paste: false) }
        if !store.groups.isEmpty {
            Menu("归入分组") {
                ForEach(store.groups) { group in
                    Button {
                        store.toggleMembership(clip: clip.id, group: group.id)
                        state.ensureSelection()
                    } label: {
                        Label(group.name, systemImage: clip.groups.contains(group.id) ? "checkmark" : group.icon)
                    }
                }
            }
        }
        Divider()
        Button("删除记录", role: .destructive) { store.deleteClip(clip.id) }
    }

    private var settings: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 13) {
                Label("历史保留时间", systemImage: "timer")
                    .font(.system(size: 15, weight: .semibold))
                Picker("历史保留时间", selection: Binding(get: { store.retention }, set: { _ = store.setRetention($0) })) {
                    ForEach(Retention.allCases) { item in Text(item.label).tag(item) }
                }
                .labelsHidden().frame(width: 165)
                Text("按复制时间计算。缩短保留时间会立即清理已过期的记录，分组内的内容永久保留。")
                    .font(.system(size: 12)).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if let error = store.storageError {
                    Text(error).font(.system(size: 11)).foregroundStyle(Color.peach)
                }
            }
            .modifier(SettingsCard())

            VStack(alignment: .leading, spacing: 10) {
                Label("分组", systemImage: "bookmark")
                    .font(.system(size: 15, weight: .semibold))
                ScrollView {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(store.groups) { group in
                            HStack(spacing: 7) {
                                Label(group.name, systemImage: group.icon).lineLimit(1)
                                Spacer(minLength: 3)
                                iconButton("pencil", label: "编辑\(group.name)", size: 24) { state.edit(group) }
                                iconButton("trash", label: "删除\(group.name)", size: 24) { confirmGroup = group }
                            }
                            .font(.system(size: 12))
                        }
                    }
                }
                Button { state.edit() } label: {
                    Label("新建分组", systemImage: "plus").font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.plain).foregroundStyle(Color.peach)
            }
            .modifier(SettingsCard())

            VStack(alignment: .leading, spacing: 10) {
                Label("快捷操作", systemImage: "keyboard")
                    .font(.system(size: 15, weight: .semibold))
                shortcut("⌘ ⇧ V", state.shortcutAvailable ? "打开剪贴栏" : "快捷键不可用")
                shortcut("⌘ 1–9", "粘贴对应记录")
                Spacer(minLength: 0)
                if state.canAutoPaste {
                    Label("自动粘贴已开启", systemImage: "checkmark.circle")
                        .font(.system(size: 12)).foregroundStyle(Color.muted)
                } else {
                    Button(action: state.requestPermission) {
                        Label("开启自动粘贴", systemImage: "arrow.up.right")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(.plain).foregroundStyle(Color.peach)
                    Text("启用「辅助功能」权限后，可直接贴回原应用。")
                        .font(.system(size: 11)).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
                }
            }
            .modifier(SettingsCard())
        }
        .font(.system(size: 12))
        .padding(16)
    }

    private var groupEditor: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 10) {
                Text("分组名称").font(.system(size: 13, weight: .semibold))
                TextField("例如：工作素材", text: $state.draft.name)
                    .textFieldStyle(.plain)
                    .padding(9)
                    .background(Color.shell, in: RoundedRectangle(cornerRadius: 7))
                    .focused($nameFocused)
                    .onSubmit { state.saveDraft() }
                Text(state.notice ?? "加入分组的记录会持续保留。")
                    .font(.system(size: 11)).foregroundStyle(state.notice == nil ? Color.muted : Color.peach)
                Spacer()
                HStack {
                    Button("取消") { state.showHistory() }
                    Button {
                        state.saveDraft()
                    } label: {
                        Text("保存分组").font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 11).padding(.vertical, 6)
                            .foregroundStyle(Color.shell)
                            .background(Color.peach, in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                }
            }
            .modifier(SettingsCard())

            VStack(alignment: .leading, spacing: 10) {
                Text("分组图标").font(.system(size: 13, weight: .semibold))
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(34), spacing: 7), count: 8),
                          alignment: .leading, spacing: 6) {
                    ForEach(ClipGroup.icons, id: \.self) { icon in
                        Button {
                            state.draft.icon = icon
                        } label: {
                            Image(systemName: icon)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(state.draft.icon == icon ? Color.peach : Color.muted)
                                .frame(width: 34, height: 28)
                                .background(state.draft.icon == icon ? Color.peach.opacity(0.15) : Color.shell,
                                            in: RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(state.draft.icon == icon ? .isSelected : [])
                    }
                }
                Spacer(minLength: 0)
            }
            .modifier(SettingsCard())
        }
        .padding(16)
    }

    private func iconButton(_ icon: String, label: String, size: CGFloat = 32, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: size < 28 ? 10 : 12, weight: .medium))
                .foregroundStyle(Color.muted)
                .frame(width: size, height: size)
                .background(Color.surface, in: RoundedRectangle(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.line) }
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }

    private func shortcut(_ key: String, _ label: String) -> some View {
        HStack(spacing: 4) {
            Text(key).font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(Color.ink)
                .padding(.horizontal, 5).padding(.vertical, 2)
                .background(Color.elevated, in: RoundedRectangle(cornerRadius: 4))
            Text(label).foregroundStyle(Color.muted)
        }
        .font(.system(size: 11))
    }

    private func relativeDate(_ date: Date) -> String {
        let minutes = max(0, Int(Date().timeIntervalSince(date) / 60))
        if minutes == 0 { return "刚刚" }
        if minutes < 60 { return "\(minutes) 分钟前" }
        if minutes < 1440 { return "\(minutes / 60) 小时前" }
        if minutes < 10080 { return "\(minutes / 1440) 天前" }
        return date.formatted(.dateTime.month(.twoDigits).day(.twoDigits).locale(Locale(identifier: "zh_CN")))
    }

    private func accent(for kind: ClipKind) -> Color {
        switch kind {
        case .text: Color(red: 0.80, green: 0.74, blue: 0.99)
        case .link: Color(red: 0.59, green: 0.86, blue: 0.96)
        case .image: Color(red: 0.61, green: 0.87, blue: 0.76)
        case .files, .document: Color(red: 0.99, green: 0.80, blue: 0.57)
        }
    }
}

private struct SettingsCard: ViewModifier {
    func body(content: Content) -> some View {
        content.padding(13)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.line).allowsHitTesting(false) }
    }
}
