import SwiftUI

enum TodoPalette {
    private static func adaptive(_ light: Int, _ dark: Int) -> Color {
        Color(UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }

    static let paper = adaptive(0xFFFDF8, 0x1E1D1A)
    static let surface = adaptive(0xFFFEFA, 0x2C2923)
    static let subtle = adaptive(0xF6F2E9, 0x282621)
    static let line = adaptive(0xE9E3D7, 0x454037)
    static let ink = adaptive(0x26231D, 0xF7F2E7)
    static let muted = adaptive(0x6E685C, 0xBDB6A7)
    static let accent = adaptive(0x765014, 0xF5CC77)
    static let collaboration = adaptive(0xF6EAD0, 0x3D311D)
    static let action = adaptive(0xEED397, 0xEFD397)
    static let actionText = adaptive(0x33240A, 0x33240A)
    static let done = adaptive(0x40604B, 0xACCFB5)
}

private let ochre = TodoPalette.accent
private let paper = TodoPalette.paper
private let surface = TodoPalette.surface

struct TodoListScreen: View {
    @Bindable var model: TodoListModel
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var confirmingLogout = false
    @State private var hiddenInvite: String?
    @State private var boardActions: BoardActionRequest?
    @AppStorage("todo.board.cards") private var cards = true

    var body: some View {
        Group {
            if model.account != nil {
                NavigationStack(path: $model.path) {
                    List {
                        VStack(alignment: .leading, spacing: 16) {
                            if let first = model.incomingInvitations.first, first.id != hiddenInvite {
                                let count = model.incomingInvitations.count
                                HStack {
                                    Button {
                                        model.error = nil
                                        model.sheet = .inbox
                                    } label: {
                                        HStack {
                                            MemberAvatar(model: model, member: first.inviter, size: 24)
                                            Text("\(first.inviter.readableName)邀请你协作「\(first.todo.title)」" +
                                                 (count > 1 ? "等 \(count) 个邀请" : ""))
                                        }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                    }
                                    Button { hiddenInvite = first.id } label: {
                                        Image(systemName: "xmark").frame(width: 44, height: 44)
                                    }.accessibilityLabel("收起邀请提示")
                                }.buttonStyle(.plain).padding(.leading, 12)
                                    .background(TodoPalette.collaboration, in: RoundedRectangle(cornerRadius: 14))
                            }
                            if let notice = model.notice {
                                Text(notice).font(.caption).foregroundStyle(.secondary)
                                    .task(id: notice) {
                                        do { try await Task.sleep(for: .seconds(3)) } catch { return }
                                        model.dismissNotice(notice)
                                    }
                            }
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 0) {
                                    filterPicker.fixedSize(horizontal: true, vertical: false)
                                    Spacer(minLength: 8)
                                    layoutPicker.fixedSize(horizontal: true, vertical: false)
                                }
                                VStack(alignment: .leading, spacing: 8) {
                                    filterPicker
                                    layoutPicker.frame(maxWidth: .infinity, alignment: .trailing)
                                }
                            }
                            if let sync = model.syncMessage {
                                Label(sync, systemImage: "arrow.triangle.2.circlepath").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 16, trailing: 16))
                        .listRowSeparator(.hidden).listRowBackground(paper)
                        if model.visibleTodos.isEmpty {
                            ContentUnavailableView {
                                Label(model.filter == .archived ? "暂无归档的 Todo" : "暂无 Todo", systemImage: "checklist")
                            } actions: {
                                if model.filter != .archived { Button("新建 Todo") { model.sheet = .create } }
                            }.padding(.top, 40).listRowSeparator(.hidden).listRowBackground(paper)
                        } else if cards {
                            TodoWaterfall {
                                ForEach(model.visibleTodos) { BoardCard(model: model, todo: $0, request: $boardActions) }
                            }
                            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 16, trailing: 16))
                            .listRowSeparator(.hidden).listRowBackground(paper)
                        } else {
                            ForEach(model.visibleTodos) { todo in
                                BoardRow(model: model, todo: todo, request: $boardActions)
                            }
                        }
                    }
                    .listStyle(.plain).scrollContentBackground(.hidden)
                    .modifier(BoardActionsDialog(model: model, request: $boardActions))
                    .alert("删除此 Todo？", isPresented: Binding(
                        get: { model.deletingTodo != nil }, set: { if !$0 { model.deletingTodo = nil } }
                    )) {
                        Button("删除", role: .destructive) {
                            if let todo = model.deletingTodo { Task { await model.delete(todo, item: nil) } }
                        }
                        Button("取消", role: .cancel) {}
                    } message: {
                        Text("删除后协作成员会同时失去这张 Todo，不可恢复")
                    }
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: model.visibleTodos.map(\.id))
                    .refreshable { await model.refresh() }
                    .background(paper)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Menu {
                                Button("个人资料", systemImage: "person.crop.circle") { Task { await model.openProfile() } }
                                Button("用邀请码加入", systemImage: "person.badge.plus") { model.error = nil; model.sheet = .join }
                                Text("服务地址：\(model.endpoint)")
                                Button("退出登录", role: .destructive) { confirmingLogout = true }
                            } label: {
                                Label("账户与加入协作", systemImage: "person.crop.circle")
                                    .labelStyle(.iconOnly)
                            }
                            .disabled(model.busy)
                            .accessibilityLabel("账户与加入协作")
                            .accessibilityIdentifier("board.account")
                        }
                        ToolbarItem(placement: .topBarTrailing) {
                            Button { model.error = nil; model.sheet = .create } label: {
                                Label("新建 Todo", systemImage: "plus").labelStyle(.titleAndIcon)
                            }
                        }
                        ToolbarItem(placement: .topBarTrailing) {
                            Menu {
                                Button(model.incomingInvitations.isEmpty ? "协作邀请" : "协作邀请（\(model.incomingInvitations.count)）",
                                       systemImage: "envelope") { model.error = nil; model.sheet = .inbox }
                            } label: {
                                Image(systemName: "ellipsis.circle").overlay(alignment: .topTrailing) {
                                    if !model.incomingInvitations.isEmpty {
                                        Text("\(model.incomingInvitations.count)").font(.caption2.bold())
                                            .padding(3).background(ochre, in: Capsule()).foregroundStyle(paper)
                                            .offset(x: 8, y: -8)
                                    }
                                }
                            }
                            .accessibilityLabel("更多")
                        }
                    }
                    .navigationDestination(for: String.self) { id in
                        DetailScreen(model: model, id: id)
                    }
                }
                .safeAreaInset(edge: .bottom) { if model.sheet == nil { ErrorStrip(model: model) } }
                .alert("退出登录？", isPresented: $confirmingLogout) {
                    Button("取消", role: .cancel) {}
                    Button("退出登录", role: .destructive) { model.signOut() }
                }
                .fullScreenCover(item: $model.sheet) { sheet in
                    NavigationStack {
                        switch sheet {
                        case .create: TodoInput(model: model, joining: false)
                        case .join: TodoInput(model: model, joining: true)
                        case .profile:
                            if let profile = model.account { ProfileScreen(model: model, profile: profile) }
                        case .members(let id): MembersScreen(model: model, id: id)
                        case .inbox: InvitationInbox(model: model)
                        case .editor: EditorScreen(model: model).interactiveDismissDisabled()
                        case .read(let id, let itemId): ReadScreen(model: model, id: id, itemId: itemId)
                        }
                    }
                    .safeAreaInset(edge: .bottom) { ErrorStrip(model: model) }
                    .interactiveDismissDisabled(model.busy || model.draft != nil)
                }
            } else {
                LoginScreen(model: model)
            }
        }
        .tint(ochre)
        .task(id: phase == .active ? model.account?.id : nil) {
            guard phase == .active, model.account != nil else { return }
            await model.observe()
        }
    }

    private var filterPicker: some View {
        HStack(spacing: 0) {
            ForEach(BoardFilter.allCases, id: \.self) { filter in
                boardSegment(selected: model.filter == filter, action: { model.filter = filter },
                             identifier: "board.filter." + filter.rawValue, spoken: "筛选 " + filter.rawValue) {
                    Text(filter.rawValue)
                }
            }
        }.background(TodoPalette.subtle, in: RoundedRectangle(cornerRadius: 10))
            .accessibilityElement(children: .contain).accessibilityLabel("筛选")
    }

    private var layoutPicker: some View {
        HStack(spacing: 0) {
            boardSegment(selected: cards, action: { cards = true },
                         identifier: "board.layout.cards", spoken: "卡片") {
                Label("卡片", systemImage: "square.grid.2x2")
            }
            boardSegment(selected: !cards, action: { cards = false },
                         identifier: "board.layout.list", spoken: "列表") {
                Label("列表", systemImage: "list.bullet")
            }
        }.background(TodoPalette.subtle, in: RoundedRectangle(cornerRadius: 10))
            .accessibilityElement(children: .contain).accessibilityLabel("展示方式")
    }

    private func boardSegment<Label: View>(
        selected: Bool, action: @escaping () -> Void, identifier: String, spoken: String,
        @ViewBuilder label: () -> Label
    ) -> some View {
        Button(action: action) {
            label()
                .font(.footnote.weight(.semibold))
                .foregroundStyle(selected ? TodoPalette.ink : TodoPalette.muted)
                .padding(.horizontal, 6)
                .frame(minWidth: 44, minHeight: 44)
                .background(selected ? surface : .clear, in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            // The 「归档」 filter and the 「归档」 panel action must not share a label.
            .accessibilityIdentifier(identifier).accessibilityLabel(spoken)
    }
}

private struct TodoWaterfall: Layout {
    private let spacing: CGFloat = 8

    private func arrange(width: CGFloat, subviews: Subviews) -> (height: CGFloat, positions: [CGPoint], columnWidth: CGFloat) {
        let columns = width >= 600 ? 3 : 2
        let columnWidth = max(0, (width - CGFloat(columns - 1) * spacing) / CGFloat(columns))
        let proposal = ProposedViewSize(width: columnWidth, height: nil)
        var heights = Array(repeating: CGFloat.zero, count: columns)
        let positions = subviews.map { card in
            let column = heights.indices.min { heights[$0] < heights[$1] } ?? 0
            let origin = CGPoint(x: CGFloat(column) * (columnWidth + spacing), y: heights[column])
            heights[column] += card.sizeThatFits(proposal).height + spacing
            return origin
        }
        return (max(0, (heights.max() ?? 0) - spacing), positions, columnWidth)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 320
        return CGSize(width: width, height: arrange(width: width, subviews: subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let layout = arrange(width: bounds.width, subviews: subviews)
        for (card, origin) in zip(subviews, layout.positions) {
            card.place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y),
                       anchor: .topLeading, proposal: ProposedViewSize(width: layout.columnWidth, height: nil))
        }
    }
}

/// 详情页的创建时间：到分钟；缺失时显示「创建时间未知」。
/// 卡片与列表改用创建者行，不再单独显示日期。
private struct CreationTime: View {
    let createdAt: Int64?
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone

    var body: some View {
        Group {
            if let createdAt {
                let date = Date(timeIntervalSince1970: Double(createdAt) / 1_000)
                let format = Date.FormatStyle(date: .numeric, time: .shortened, locale: locale, timeZone: timeZone)
                Text("创建于 \(date, format: format)")
            } else {
                Text("创建时间未知")
            }
        }.font(.caption).foregroundStyle(TodoPalette.muted)
    }
}

private struct ErrorStrip: View {
    let model: TodoListModel
    var body: some View {
        if let message = model.error {
            HStack {
                Image(systemName: "exclamationmark.circle")
                Text(message).font(.footnote)
                Spacer()
                Button("关闭", systemImage: "xmark") { model.error = nil }.labelStyle(.iconOnly)
            }.padding(12).background(.regularMaterial)
        }
    }
}

private struct CheckMark: View {
    let done: Bool
    var size: CGFloat?
    var body: some View {
        Image(systemName: done ? "checkmark.circle.fill" : "circle")
            .foregroundStyle(done ? TodoPalette.done : TodoPalette.muted)
            .font(size.map { Font.system(size: $0) } ?? .body)
    }
}

/// 一条操作记录：头像、操作人、动作、时间；操作人是当前账号时带「（我）」。
private struct RecordLine: View {
    let model: TodoListModel
    let record: CheckRecord
    let timeZone: TimeZone
    let identifier: String

    private var actor: String { record.actorName + (model.isMine(record) ? "（我）" : "") }
    private var time: String { RecordTime.label(milliseconds: record.at, timeZone: timeZone) }

    var body: some View {
        HStack(spacing: 4) {
            MemberAvatar(model: model, member: Member(id: record.actorId, name: record.actorName), size: 16)
            Text(actor).foregroundStyle(TodoPalette.ink)
            Text(record.actionLabel).foregroundStyle(record.checked ? TodoPalette.done : TodoPalette.muted)
            Text("· " + time).foregroundStyle(TodoPalette.muted)
        }
        .font(.caption).lineLimit(1)
        .frame(minHeight: 22, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(actor) \(record.actionLabel) \(time)")
        .accessibilityIdentifier(identifier)
    }
}

/// 事项下方的操作记录区：最新一条常显；多条时展开全部（按需向服务拉取）。
private struct ItemRecords: View {
    let model: TodoListModel
    let todo: Todo
    let item: TodoItem
    @Environment(\.timeZone) private var timeZone

    var body: some View {
        if let latest = item.lastRecord {
            VStack(alignment: .leading, spacing: 0) {
                if model.isExpanded(item.id), !model.records(for: item.id).isEmpty {
                    ForEach(model.records(for: item.id)) { record in
                        RecordLine(model: model, record: record, timeZone: timeZone, identifier: lineIdentifier(record))
                    }
                } else {
                    RecordLine(model: model, record: latest, timeZone: timeZone, identifier: lineIdentifier(latest))
                }
                if item.recordCount > 1 {
                    Button {
                        Task {
                            if model.recordsFailed(item.id) { await model.retryRecords(todo, item) }
                            else { await model.toggleRecords(todo, item) }
                        }
                    } label: {
                        Text(toggleLabel).font(.caption.weight(.semibold)).foregroundStyle(ochre)
                            .frame(minHeight: 44, alignment: .leading).contentShape(Rectangle())
                    }
                    .disabled(model.isLoadingRecords(item.id))
                    .accessibilityIdentifier("todo.records." + item.title)
                }
            }
            .padding(.leading, 9)
            .overlay(alignment: .leading) { Rectangle().fill(TodoPalette.line).frame(width: 1.5) }
        }
    }

    private func lineIdentifier(_ record: CheckRecord) -> String {
        "todo.record." + item.title + "." + record.id
    }

    private var toggleLabel: String {
        if model.isLoadingRecords(item.id) { return "加载中…" }
        if model.recordsFailed(item.id) { return "加载失败 · 重试" }
        if model.isExpanded(item.id) { return "收起" }
        return "还有 \(item.recordCount - 1) 条 · 展开"
    }
}

private struct BoardRow: View {
    let model: TodoListModel
    let todo: Todo
    @Binding var request: BoardActionRequest?
    @State private var press = BoardPressState()

    var body: some View {
        Button { press.tap { model.path.append(todo.id) } } label: {
            HStack(spacing: 8) {
                // 本人创建的清单用左侧竖条区分；颜色之外还有创建者行的「我」。
                if model.isMine(todo) {
                    Rectangle().fill(TodoPalette.accent).frame(width: 3)
                }
                Image(systemName: todo.shared ? "person.2" : "checklist")
                    .foregroundStyle(ochre).frame(width: 32, height: 32)
                    .background(todo.shared ? TodoPalette.collaboration : TodoPalette.subtle, in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 4) {
                    Text(todo.title).lineLimit(2).foregroundStyle(TodoPalette.ink)
                    CreatorLine(model: model, todo: todo)
                    if let lock = todo.lock, !lock.mine {
                        Label(lock.name + "正在编辑", systemImage: "lock.fill").font(.caption).foregroundStyle(ochre)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    CollaboratorStack(model: model, todo: todo, avatarSize: 18)
                    Text(todo.items.isEmpty ? "暂无事项" : todo.progress).font(.caption.weight(.semibold).monospacedDigit())
                    if todo.isComplete { Text("已完成").font(.caption).foregroundStyle(TodoPalette.done) }
                }
            }.frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(BoardButtonStyle(press: press))
        .listRowBackground(press.highlighted ? TodoPalette.subtle : surface)
        .overlay {
            if press.highlighted {
                RoundedRectangle(cornerRadius: 10).stroke(TodoPalette.accent, lineWidth: 1.5)
                    .padding(2).allowsHitTesting(false)
            }
        }
        .modifier(BoardActions(model: model, todo: todo, press: press, request: $request, allowsSwipe: true))
        .accessibilityIdentifier("todo.row." + todo.title).accessibilityHint("长按打开菜单")
    }
}

private struct BoardCard: View {
    let model: TodoListModel
    let todo: Todo
    @Binding var request: BoardActionRequest?
    @State private var press = BoardPressState()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { press.tap { model.path.append(todo.id) } } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .top, spacing: 6) {
                        Text(todo.title).font(.callout.weight(.semibold)).foregroundStyle(TodoPalette.ink)
                            .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                        CollaboratorStack(model: model, todo: todo, avatarSize: 18)
                    }
                    CreatorLine(model: model, todo: todo)
                    if let lock = todo.lock, !lock.mine {
                        Label(lock.name + "正在编辑", systemImage: "lock.fill").font(.caption).foregroundStyle(ochre)
                    }
                    Text(todo.progress).font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(TodoPalette.muted)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(BoardButtonStyle(press: press)).accessibilityIdentifier("todo.card." + todo.title)
                .accessibilityHint("长按打开菜单").padding(.bottom, 2)
            Divider()
            if todo.items.isEmpty {
                Text("暂无事项").font(.caption).foregroundStyle(.secondary).padding(.vertical, 8).allowsHitTesting(false)
            }
            ForEach(todo.previewItems) { entry in
                HStack(spacing: 0) {
                    Button {
                        // Gated inside the action (not .disabled) so the touch-up
                        // still reports the finger lift to BoardPressState.
                        press.tap {
                            guard !(todo.readOnly || model.busy || model.syncMessage != nil) else { return }
                            Task { await model.toggle(todo, entry) }
                        }
                    } label: {
                        // The hit area stays 44×44 and overflows the 34pt row;
                        // where two rows overlap the lower one wins.
                        CheckMark(done: entry.done).frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityRespondsToUserInteraction(!(todo.readOnly || model.busy || model.syncMessage != nil))
                        .accessibilityLabel((entry.done ? "取消完成 " : "完成 ") + entry.title)
                    Button { press.tap { model.path.append(todo.id) } } label: {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(entry.title).lineLimit(1).strikethrough(entry.done)
                                .font(.subheadline).foregroundStyle(entry.done ? TodoPalette.muted : TodoPalette.ink)
                            // 卡片上只给「谁做了什么」，时间与全部记录留给详情页。
                            if let record = entry.lastRecord {
                                Text(record.actorName + " " + record.actionLabel).lineLimit(1)
                                    .font(.caption).foregroundStyle(record.checked ? TodoPalette.done : TodoPalette.muted)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading).contentShape(Rectangle())
                    }.accessibilityHint("查看 Todo 详情")
                }
                // A row without a record stays 34pt with the 44×44 hit area overflowing
                // it; a row with a record grows to fit both lines.
                .frame(height: entry.lastRecord == nil ? 34 : nil)
            }
            if todo.items.count > Todo.previewLimit {
                Button { press.tap { model.path.append(todo.id) } } label: {
                    Text("查看全部 \(todo.items.count) 项").font(.footnote.weight(.semibold))
                        .frame(minHeight: 34)
                }
            }
        }
        .buttonStyle(BoardButtonStyle(press: press))
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: todo.previewItems.map(\.id))
        .padding(10).frame(maxWidth: .infinity, alignment: .topLeading)
        .background {
            // A Button (not a tap gesture) so the whole card surface reports
            // the finger lift even after the long press recognises.
            Button { press.tap { model.path.append(todo.id) } } label: {
                RoundedRectangle(cornerRadius: 14).fill(press.highlighted ? TodoPalette.subtle : surface)
                    .contentShape(Rectangle())
            }.buttonStyle(BoardButtonStyle(press: press)).accessibilityHidden(true)
        }
        .overlay {
            // 本人创建的清单用强调色描边区分；颜色之外还有创建者行的「我」。
            RoundedRectangle(cornerRadius: 14)
                .stroke(strokeColor, lineWidth: press.highlighted ? 2 : (model.isMine(todo) ? 1.5 : 1))
                .allowsHitTesting(false)
        }
        .modifier(BoardActions(model: model, todo: todo, press: press, request: $request))
    }

    private var strokeColor: Color {
        press.highlighted || model.isMine(todo) ? TodoPalette.accent : TodoPalette.line
    }
}

private struct DetailScreen: View {
    let model: TodoListModel
    let id: String
    @State private var deletingTodo = false
    @State private var deletingItem: TodoItem?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let todo = model.todo(id) { detail(todo) }
    }

    private func detail(_ todo: Todo) -> some View {
        List {
            VStack(alignment: .leading, spacing: 8) {
                if let notice = model.notice {
                    Text(notice).font(.caption).foregroundStyle(.secondary)
                        .task(id: notice) {
                            do { try await Task.sleep(for: .seconds(3)) } catch { return }
                            model.dismissNotice(notice)
                        }
                }
                if todo.isArchived {
                    HStack {
                        Label("已归档", systemImage: "archivebox").foregroundStyle(.secondary)
                        Button("取消归档") { Task { await model.toggleArchive(todo) } }.disabled(model.busy)
                    }.font(.subheadline)
                }
                CreationTime(createdAt: todo.createdAt)
                Button {
                    Task { await model.editTitle(todo) }
                } label: {
                    HStack {
                        Text(todo.title).font(.title3.weight(.semibold)).foregroundStyle(TodoPalette.ink)
                        if todo.titleVersion != nil { Image(systemName: todo.readOnly ? "lock" : "chevron.right").font(.caption) }
                    }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityHint("编辑标题")
                    .disabled(todo.titleVersion == nil || todo.readOnly || model.busy || model.syncMessage != nil)
                HStack {
                    Text(todo.items.isEmpty ? "暂无事项" : "已完成 " + todo.progress).font(.subheadline).foregroundStyle(.secondary)
                    if !todo.items.isEmpty {
                        ProgressView(value: Double(todo.items.filter(\.done).count), total: Double(todo.items.count))
                            .tint(TodoPalette.done)
                    }
                }
                LockBanner(todo: todo)
            }.listRowBackground(paper).listRowSeparator(.hidden)
            ForEach(todo.displayItems) { item in
                itemRow(item, in: todo)
            }
        }
        .listStyle(.plain).scrollContentBackground(.hidden).background(paper)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: todo.items)
        .navigationTitle(todo.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    model.openMembers(todo.id)
                } label: { Label("成员 · \(todo.members.count)", systemImage: "person.2").labelStyle(.titleAndIcon) }
            }
            ToolbarItem(placement: .topBarTrailing) {
                if todo.titleVersion != nil {
                    Menu {
                        Button("编辑标题", systemImage: "pencil") { Task { await model.editTitle(todo) } }
                            .disabled(todo.readOnly || model.syncMessage != nil)
                        if model.canDelete(todo.ownerId) {
                            Button(role: .destructive) { deletingTodo = true } label: {
                                Label("删除 Todo", systemImage: "trash")
                            }.disabled(todo.readOnly || model.syncMessage != nil)
                        }
                    } label: { Image(systemName: "ellipsis.circle") }
                    .accessibilityLabel("Todo 操作")
                    .disabled(model.busy)
                }
            }
        }
        .alert("删除此 Todo？", isPresented: $deletingTodo) {
            Button("删除 Todo", role: .destructive) { Task { await model.delete(todo, item: nil) } }
            Button("取消", role: .cancel) {}
        } message: { Text("删除后协作成员会同时失去这张 Todo，不可恢复") }
        .confirmationDialog("删除此事项？", isPresented: Binding(
            get: { deletingItem != nil }, set: { if !$0 { deletingItem = nil } }
        ), titleVisibility: .visible, presenting: deletingItem) { item in
            Button("删除事项", role: .destructive) { Task { await model.delete(todo, item: item) } }
            Button("取消", role: .cancel) {}
        } message: { item in Text(item.title) }
        .safeAreaInset(edge: .bottom) {
            Button { Task { await model.open(todo, item: nil) } } label: {
                Label(todo.readOnly ? "写一条草稿" : "添加事项", systemImage: "plus")
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(TodoPalette.actionText).background(TodoPalette.action, in: RoundedRectangle(cornerRadius: 10))
            }.buttonStyle(.plain).disabled(model.busy).padding(.horizontal).padding(.vertical, 8).background(paper)
        }
    }

    private func itemRow(_ item: TodoItem, in todo: Todo) -> some View {
        let canDelete = model.canDelete(item.creatorId) && !todo.readOnly && model.syncMessage == nil
        return HStack(alignment: .top, spacing: 4) {
            Button {
                Task { await model.toggle(todo, item) }
            } label: {
                CheckMark(done: item.done, size: 22).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .disabled(todo.readOnly || model.busy || model.syncMessage != nil)
            .accessibilityLabel((item.done ? "取消完成 " : "完成 ") + item.title)
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    Task { await model.open(todo, item: item) }
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).font(.subheadline.weight(.medium)).lineLimit(1).strikethrough(item.done)
                            if !item.summary.isEmpty {
                                Text(item.summary).font(.caption).foregroundStyle(TodoPalette.muted).lineLimit(1)
                            }
                        }
                        Spacer()
                        Image(systemName: todo.readOnly ? "lock" : "chevron.right").font(.caption).accessibilityHidden(true)
                    }.frame(minHeight: 38).contentShape(Rectangle())
                }.disabled(model.busy).accessibilityIdentifier("todo.item." + item.title)
                ItemRecords(model: model, todo: todo, item: item)
            }
        }
        .buttonStyle(.plain).listRowBackground(surface)
        .listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 2, trailing: 16))
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if canDelete {
                Button("删除", systemImage: "trash", role: .destructive) { deletingItem = item }
                    .disabled(model.busy).accessibilityIdentifier("todo.deleteItem." + item.title)
            }
        }
        .contextMenu {
            if canDelete {
                Button("删除事项", systemImage: "trash", role: .destructive) { deletingItem = item }
                    .disabled(model.busy)
            }
        }
    }
}

private struct LockBanner: View {
    let todo: Todo
    var body: some View {
        if let lock = todo.lock {
            Label {
                VStack(alignment: .leading, spacing: 3) {
                    Text(lock.mine ? "你正在编辑" : lock.name + "正在编辑 · 只读").font(.subheadline.bold())
                    Text("保存或取消后解锁").font(.caption)
                }
            } icon: { Image(systemName: lock.mine ? "pencil" : "lock") }
            .frame(maxWidth: .infinity, alignment: .leading).padding(12)
            .foregroundStyle(ochre).background(TodoPalette.collaboration, in: RoundedRectangle(cornerRadius: 14))
        }
    }
}

private struct LoginScreen: View {
    @Bindable var model: TodoListModel
    @State private var username = ""
    @State private var password = ""
    @State private var register = false

    var body: some View {
        NavigationStack {
            Form {
                Picker("账户", selection: $register) {
                    Text("登录").tag(false)
                    Text("注册").tag(true)
                }.pickerStyle(.segmented)
                Section("账户") {
                    TextField("用户名", text: $username).textContentType(.username)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField(register ? "密码（至少 6 个字符）" : "密码", text: $password)
                        .textContentType(register ? .newPassword : .password)
                }
                Section("同步服务") {
                    TextField("服务地址", text: $model.endpoint).keyboardType(.URL)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                Button {
                    Task { await model.signIn(username, password: password, register: register) }
                } label: {
                    HStack {
                        Text(register ? "注册并进入面板" : "登录")
                        if model.busy { Spacer(); ProgressView() }
                    }
                }
                .accessibilityIdentifier("login.submit")
                .disabled(model.busy || username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.isEmpty ||
                          (register && (password.count < 6 || password.count > 128 || username.count > 40)))
            }
            .navigationTitle("相互记")
            .scrollContentBackground(.hidden).background(paper)
            .safeAreaInset(edge: .bottom) { ErrorStrip(model: model) }
        }
    }
}

private struct TodoInput: View {
    let model: TodoListModel
    let joining: Bool
    @State private var value = ""
    @State private var scanning = false
    @State private var selected: [Member] = []
    @FocusState private var focused: Bool
    var body: some View {
        Form {
            Section(joining ? "邀请码" : "标题") {
                TextField(joining ? "输入创建者分享的邀请码" : "例如：周末采购", text: $value)
                    .focused($focused).textInputAutocapitalization(joining ? .characters : .never).autocorrectionDisabled()
                    .onChange(of: value) { _, newValue in
                        if joining { value = newValue.filter { !$0.isWhitespace }.uppercased() }
                    }
                if joining {
                    Button("扫描邀请二维码", systemImage: "qrcode.viewfinder") {
                        focused = false
                        model.error = nil
                        scanning = true
                    }.disabled(model.busy)
                }
            }
            if !joining {
                 Section("邀请协作（可选）") {
                    if selected.isEmpty {
                        Text("暂不邀请，创建后可在详情邀请协作").font(.footnote).foregroundStyle(.secondary)
                    } else {
                        ScrollView(.horizontal) {
                            HStack {
                                ForEach(selected) { person in
                                    Button {
                                        selected.removeAll { $0.id == person.id }
                                    } label: {
                                        HStack {
                                            MemberAvatar(model: model, member: person, size: 22)
                                            Text(person.readableName)
                                                .foregroundStyle(model.invalidInvitees.contains(person.id) && model.error != nil ? Color.red : Color.primary)
                                            Image(systemName: "xmark").font(.caption2)
                                        }
                                    }.buttonStyle(.borderless).accessibilityLabel("移除 " + person.readableName)
                                }
                            }
                        }
                    }
                    NavigationLink("最近协作人") { RecentCollaboratorPicker(model: model, selected: $selected) }
                }
            }
        }
        .scrollContentBackground(.hidden).background(paper)
        .navigationTitle(joining ? "加入协作" : "新建 Todo")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("取消") { model.sheet = nil }.disabled(model.busy) }
            ToolbarItem(placement: .confirmationAction) {
                Button(joining ? "确认加入" : "创建") {
                    Task { await model.createOrJoin(value, joining: joining, invitees: selected) }
                }
                    .disabled(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.busy)
            }
        }
        .onAppear { focused = !joining }
        .fullScreenCover(isPresented: $scanning) {
            InviteScanner { code in
                value = code
                scanning = false
            }
        }
    }
}

private struct MembersScreen: View {
    let model: TodoListModel
    let id: String
    @State private var removing: Member?
    @State private var username = ""
    var body: some View {
        Form {
            if let todo = model.todo(id) {
                Section("成员") {
                    ForEach(todo.members) { member in
                        HStack {
                            NavigationLink {
                                MemberProfileScreen(model: model, member: member)
                            } label: {
                                HStack {
                                    MemberAvatar(model: model, member: member, size: 36)
                                    Text(member.readableName)
                                }
                            }
                            Spacer()
                            if member.id == todo.ownerId { Text("创建者").font(.caption).foregroundStyle(.secondary) }
                            else if todo.ownerId == model.account?.id {
                                Button("移除", role: .destructive) { removing = member }.buttonStyle(.borderless)
                            }
                        }
                    }
                }
                ForEach(InvitationStatus.allCases, id: \.self) { status in
                    let entries = todo.invites.filter { $0.currentStatus == status }
                    if !entries.isEmpty {
                        Section(status.label) {
                            ForEach(entries) { entry in
                                HStack {
                                    MemberAvatar(model: model, member: entry.invitee, size: 26)
                                    Text(entry.invitee.readableName)
                                    Spacer()
                                    if status != .declined {
                                        Button("撤回邀请") { Task { await model.withdraw(entry, from: id) } }
                                            .buttonStyle(.borderless).disabled(model.busy)
                                    }
                                    if status != .pending && todo.ownerId == model.account?.id {
                                        Button("再次邀请") { Task { await model.sendInvitation(to: entry.invitee.id, for: todo) } }
                                            .buttonStyle(.borderless).disabled(model.busy || todo.members.count >= 50)
                                    }
                                }
                            }
                        }
                    }
                }
                if todo.ownerId == model.account?.id {
                    Section("定向邀请") {
                        TextField("用户名", text: $username).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .disabled(model.busy || todo.members.count >= 50)
                        Button("发送邀请") {
                            let account = username.trimmingCharacters(in: .whitespacesAndNewlines)
                            Task {
                                await model.sendInvitation(to: account, byUsername: true, for: todo)
                                if model.error == nil { username = "" }
                            }
                        }.disabled(model.busy || todo.members.count >= 50 || username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        if todo.members.count >= 50 { Text("成员已满").foregroundStyle(.secondary) }
                        NavigationLink("邀请协作人") {
                            RecentCollaboratorPicker(model: model, selected: .constant([]), todoId: id)
                        }.disabled(model.busy || todo.members.count >= 50)
                    }
                    Section("链接邀请") {
                        if let code = model.invitation {
                            InviteBadge(code: code).equatable()
                            Text(code).font(.title3.monospaced()).textSelection(.enabled)
                            Button("复制邀请码", systemImage: "doc.on.doc") { UIPasteboard.general.string = code }
                            ShareLink(item: "在相互记的「用邀请码加入」中输入 " + code) { Label("分享邀请码", systemImage: "square.and.arrow.up") }
                            Text("邀请码可使用一次，24 小时内有效。").font(.caption).foregroundStyle(.secondary)
                        }
                        Button(model.invitation == nil ? "生成邀请码" : "生成新的邀请码") { Task { await model.generateCode(id) } }
                            .disabled(model.busy || todo.members.count >= 50)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden).background(paper)
        .navigationTitle("协作成员").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { model.sheet = nil }.disabled(model.busy) } }
        .confirmationDialog("移除协作成员？", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { member in
            Button("移除 " + member.name, role: .destructive) { Task { await model.remove(member.id, from: id) } }
        }
    }
}

private struct InviteBadge: View, Equatable {
    let code: String

    var body: some View {
        Group {
            if let image = InviteQRCode.image(for: code) {
                Image(image, scale: 1, label: Text("协作邀请二维码")).interpolation(.none).resizable()
                    .scaledToFit().frame(maxWidth: 240)
            } else {
                Text("可使用下方邀请码加入").font(.footnote)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct EditorScreen: View {
    @Bindable var model: TodoListModel
    @FocusState private var focused: Bool
    @State private var confirmExit = false
    @State private var revising = false
    var body: some View {
        Group {
            if let entry = model.draft, let latest = model.conflict, !revising {
                Form {
                    Section(entry.isTitle ? "最新标题" : "最新正文") { Text(latest.text).textSelection(.enabled) }
                    Section("本地草稿") { Text(entry.text).textSelection(.enabled) }
                    Button("保留最新版") { Task { await model.leave(keepingDraft: false) } }
                    Button("保存我的草稿") { Task { model.acceptMerge(); await model.save() } }
                        .disabled(entry.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }.disabled(model.busy).scrollContentBackground(.hidden).background(paper)
                    .navigationTitle(entry.isTitle ? "标题冲突" : "正文冲突").navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("返回编辑") { revising = true }.disabled(model.busy) }
                    }
            } else if let entry = model.draft, let todo = model.todo(entry.todoId) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label(todo.title, systemImage: "checklist").lineLimit(2)
                        Spacer()
                        Text(model.lease != nil ? "已锁定 Todo" : "本地草稿")
                    }.font(.caption).foregroundStyle(.secondary)
                    Divider()
                    if entry.submitted {
                        Text("正在确认上次提交，点「完成」重试。")
                            .font(.caption).foregroundStyle(.secondary)
                    } else if let lock = todo.lock, !lock.mine {
                        Text(lock.name + "正在编辑，草稿已保留。").font(.caption).foregroundStyle(ochre)
                    }
                    if entry.isTitle {
                        TextField("Todo 标题", text: Binding(get: { model.draft?.text ?? "" }, set: { value in
                            if value.unicodeScalars.count <= 120 { model.changeText(value) }
                        }))
                        .textFieldStyle(.roundedBorder).focused($focused).disabled(model.busy || entry.submitted)
                    } else {
                        ZStack(alignment: .topLeading) {
                            if entry.text.isEmpty { Text("写下你要做的事…").foregroundStyle(.tertiary).padding(.top, 8).padding(.leading, 5) }
                            TextEditor(text: Binding(get: { model.draft?.text ?? "" }, set: model.changeText))
                                .focused($focused).scrollContentBackground(.hidden)
                                .disabled(model.busy || entry.submitted)
                                .accessibilityLabel("事项正文")
                        }
                    }
                }.padding().background(paper)
                .navigationTitle(entry.isTitle ? "编辑标题" : (entry.itemId == nil ? "添加事项" : "编辑事项"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") {
                            let savedText = entry.isTitle ? todo.title : (todo.items.first(where: { $0.id == entry.itemId })?.text ?? "")
                            if entry.submitted || entry.text == savedText {
                                Task { await model.leave(keepingDraft: entry.submitted) }
                            } else { confirmExit = true }
                        }.disabled(model.busy)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成") {
                            if model.conflict != nil { revising = false }
                            else { Task { await model.save() } }
                        }.disabled(model.busy || entry.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .confirmationDialog("如何处理本次编辑？", isPresented: $confirmExit) {
                    Button("保留草稿并退出") { Task { await model.leave(keepingDraft: true) } }
                    Button("放弃修改", role: .destructive) { Task { await model.leave(keepingDraft: false) } }
                    Button("继续编辑", role: .cancel) {}
                }
                .onAppear { focused = !entry.submitted }
            }
        }
    }
}

private struct ReadScreen: View {
    let model: TodoListModel
    let id: String
    let itemId: String
    var body: some View {
        if let todo = model.todo(id), let item = todo.items.first(where: { $0.id == itemId }) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    LockBanner(todo: todo)
                    Text(item.text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }.padding()
            }
            .background(paper)
            .navigationTitle("事项详情").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("返回") { model.sheet = nil } }
                if !todo.readOnly {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("编辑") { Task { await model.open(todo, item: item) } }.disabled(model.busy)
                    }
                }
            }
        }
    }
}
