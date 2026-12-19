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
    static let danger = adaptive(0xA03A2B, 0xF0A08F)
    static let dangerFill = adaptive(0xF8E5E0, 0x472823)
    static let done = adaptive(0x40604B, 0xACCFB5)
}

private let ochre = TodoPalette.accent
private let paper = TodoPalette.paper
private let surface = TodoPalette.surface

extension ToolbarContent {
    @ToolbarContentBuilder
    func paperToolbar() -> some ToolbarContent {
        if #available(iOS 26.0, *) {
            self.sharedBackgroundVisibility(.hidden)
        } else {
            self
        }
    }
}

extension View {
    func fieldBox() -> some View {
        self.font(.system(size: 15)).padding(.horizontal, 12).frame(minHeight: 44)
            .background(TodoPalette.surface, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(TodoPalette.line))
    }
    func commitStyle(_ primary: Bool = true) -> some View {
        self.font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 44)
            .foregroundStyle(primary ? TodoPalette.actionText : TodoPalette.ink)
            .background(primary ? TodoPalette.action : TodoPalette.subtle, in: RoundedRectangle(cornerRadius: 10))
    }
    func statusTag() -> some View {
        self.font(.caption.bold()).foregroundStyle(ochre).padding(.horizontal, 8).padding(.vertical, 4)
            .background(TodoPalette.collaboration, in: Capsule())
    }
    func deletionPanel(_ title: String?, item: Bool, cancel: @escaping () -> Void, confirm: @escaping () -> Void) -> some View {
        overlay {
            if let title {
                ZStack(alignment: .bottom) {
                    Color.black.opacity(0.3).ignoresSafeArea().onTapGesture(perform: cancel)
                    VStack(alignment: .leading, spacing: 12) {
                        Text("永久删除「\(title)」？").bold().lineLimit(3)
                        Text((item ? "这条事项及其操作记录" : "整张清单、全部事项及操作记录") + "将对所有成员永久删除，归档中也会消失，无法恢复。")
                            .font(.subheadline).foregroundStyle(TodoPalette.muted)
                        Divider()
                        Button("确认永久删除", systemImage: "trash", role: .destructive, action: confirm)
                            .foregroundStyle(TodoPalette.danger).frame(minHeight: 44)
                        Divider()
                        Button("取消", action: cancel).frame(maxWidth: .infinity, minHeight: 44)
                    }.buttonStyle(.plain).padding(16).background(surface, in: RoundedRectangle(cornerRadius: 18)).padding(16)
                }
            }
        }
    }
}

private struct CommitButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.8 : 1)
    }
}

struct SwipeReveal: ViewModifier {
    let enabled: Bool
    let action: () -> Void

    func body(content: Content) -> some View {
        content.swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if enabled {
                Button("删除", action: action).tint(TodoPalette.danger)
            }
        }
    }
}

private struct GuidancePage<Body: View>: View {
    let title: String
    let close: () -> Void
    @ViewBuilder var content: () -> Body
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14, content: content)
                    .font(.subheadline).foregroundStyle(TodoPalette.muted)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(16)
            }.background(paper).navigationTitle(title).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { close() } label: {
                            HStack(spacing: 3) { Image(systemName: "chevron.left"); Text("返回") }
                        }
                    }.paperToolbar()
                }
        }.tint(ochre)
    }
}

private struct GuidanceNote: View {
    let message: String
    var body: some View {
        Text(message).font(.body).foregroundStyle(ochre).padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(TodoPalette.collaboration, in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct ScopeSummary: View {
    let model: TodoListModel
    let todo: Todo
    var body: some View {
        Text(todo.members.map { $0.id == model.account?.id ? "我" : $0.readableName }.joined(separator: "、"))
            .font(.caption).foregroundStyle(TodoPalette.muted).multilineTextAlignment(.leading)
    }
}

struct TodoListScreen: View {
    @Bindable var model: TodoListModel
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var panel: String?
    @State private var hiddenInvite: String?
    @State private var boardActions: BoardActionRequest?
    @AppStorage("todo.board.cards") private var cards = true
    @State private var early = false
    @State private var sharedCreation = false
    private func create(_ shared: Bool = false) {
        sharedCreation = shared
        model.error = nil
        model.sheet = .create
    }

    private var firstUse: Bool { model.todos.isEmpty && model.filter == .all }

    @ViewBuilder private var groups: some View {
        if firstUse {
            VStack(spacing: 16) {
                Image(systemName: "checklist").font(.title).foregroundStyle(TodoPalette.muted)
                Text("先记一件自己的事").bold()
                Button { create() } label: { Text("新建个人清单").commitStyle() }
                Button("建立关系") { early = true }.foregroundStyle(ochre)
            }.buttonStyle(.plain).frame(maxWidth: .infinity).padding(.top, 40)
                .listRowBackground(paper).listRowSeparator(.hidden)
        } else if model.visibleTodos.isEmpty {
            Text(model.filter == .archived ? "暂无归档清单" : "暂无清单")
                .font(.footnote).foregroundStyle(TodoPalette.muted).listRowBackground(paper).listRowSeparator(.hidden)
        } else {
            let sharedFirst = !model.visibleTodos.contains { !$0.shared }
            ForEach([sharedFirst, !sharedFirst], id: \.self) { shared in
                let items = model.visibleTodos.filter { $0.shared == shared }
                if !items.isEmpty || model.filter == .all {
                    HStack {
                        Image(systemName: shared ? "person.2" : "lock").foregroundStyle(TodoPalette.muted)
                        VStack(alignment: .leading) {
                            Text(shared ? "单独共享" : "个人").font(.headline)
                            Text(shared ? "逐张邀请，接受后仅共享该张" : "仅自己可见").font(.caption).foregroundStyle(TodoPalette.muted)
                        }
                        Spacer()
                        if model.filter != .archived {
                            Button { create(shared) } label: {
                                Image(systemName: "plus").frame(width: 44, height: 44)
                                    .background(TodoPalette.collaboration, in: RoundedRectangle(cornerRadius: 12))
                            }.buttonStyle(.plain).accessibilityLabel(shared ? "新建单独共享清单" : "新建个人清单")
                        }
                    }.listRowBackground(paper).listRowSeparator(.hidden)
                    if items.isEmpty {
                        Text("暂无未归档清单").font(.caption).foregroundStyle(TodoPalette.muted)
                            .listRowBackground(paper).listRowSeparator(.hidden)
                    } else if cards {
                        TodoWaterfall {
                            ForEach(items) { BoardCard(model: model, todo: $0, request: $boardActions) }
                        }.listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 16, trailing: 16))
                            .listRowSeparator(.hidden).listRowBackground(paper)
                    } else {
                        ForEach(items) { BoardRow(model: model, todo: $0, request: $boardActions) }
                    }
                }
            }
        }
    }

    var body: some View {
        Group {
            if model.account != nil {
                NavigationStack(path: $model.path) {
                    List {
                        VStack(alignment: .leading, spacing: 8) {
                            filterPicker
                            if !firstUse {
                                HStack {
                                    Button("建立关系", systemImage: "plus") { early = true }
                                    Spacer()
                                    layoutPicker.fixedSize(horizontal: true, vertical: false)
                                }.font(.footnote).buttonStyle(.plain)
                            }
                            if let first = model.incomingInvitations.first, first.id != hiddenInvite {
                                let count = model.incomingInvitations.count
                                HStack {
                                    Button {
                                        model.error = nil
                                        model.sheet = .inbox
                                    } label: {
                                        HStack {
                                            Image(systemName: "person.2")
                                            Text("\(count) 份邀请待确认").font(.subheadline)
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

                            if let sync = model.syncMessage {
                                Label(sync, systemImage: "arrow.triangle.2.circlepath").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 16, trailing: 16))
                        .listRowSeparator(.hidden).listRowBackground(paper)
                        groups
                    }
                    .listStyle(.plain).scrollContentBackground(.hidden)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: model.visibleTodos.map(\.id))
                    .refreshable { await model.refresh() }
                    .background(paper)
                    .navigationTitle("面板")
                    .navigationBarTitleDisplayMode(.inline)
                    .safeAreaInset(edge: .bottom) {
                        if !firstUse {
                            Button { create() } label: { Text("＋ 新建清单 · 默认个人").commitStyle() }
                                .padding(.horizontal).padding(.vertical, 8).background(paper)
                        }
                    }
                    .fullScreenCover(isPresented: $early) {
                        GuidancePage(title: "统一切换前", close: { early = false }) {
                            Text("当前版本").font(.headline).foregroundStyle(TodoPalette.ink)
                            GuidanceNote(message: "关系协作将在统一切换后开放。")
                            Text("仍可按原规则使用个人与协作清单。旧邀请码仍按原期限有效，暂不更改分类或权限。")
                            Text("提前安装的设备").font(.headline).foregroundStyle(TodoPalette.ink).padding(.top, 12)
                            Text("请留意原安装渠道的切换时间。切换后旧页面上的确认失效，请联网核对后重新操作。")
                        }
                    }
                    .toolbar {
                        ToolbarItem(placement: .principal) { Text("相互记").font(.headline) }
                        ToolbarItem(placement: .topBarLeading) {
                            Button { panel = "账户" } label: {
                                if let account = model.account { MemberAvatar(model: model, member: account, size: 30) }
                            }
                            .disabled(model.busy)
                            .accessibilityLabel("账户与加入协作")
                            .accessibilityIdentifier("board.account")
                        }.paperToolbar()
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("建立关系", systemImage: "person.badge.plus") { early = true }
                        }.paperToolbar()
                        ToolbarItem(placement: .topBarTrailing) {
                            Button { panel = "更多" } label: {
                                Image(systemName: "ellipsis.circle").overlay(alignment: .topTrailing) {
                                    if !model.incomingInvitations.isEmpty {
                                        Text("\(model.incomingInvitations.count)").font(.caption2.bold())
                                            .padding(3).background(ochre, in: Capsule()).foregroundStyle(paper)
                                            .offset(x: 3, y: -3)
                                    }
                                }
                            }
                            .accessibilityLabel("更多")
                        }.paperToolbar()
                    }
                    .navigationDestination(for: String.self) { id in
                        DetailScreen(model: model, id: id)
                    }
                }
                .modifier(BoardActionsDialog(model: model, request: $boardActions))
                .deletionPanel(model.deletingTodo?.title, item: false, cancel: { model.deletingTodo = nil }) {
                    if let todo = model.deletingTodo {
                        model.deletingTodo = nil
                        Task { await model.delete(todo, item: nil) }
                    }
                }
                .safeAreaInset(edge: .bottom) { if model.sheet == nil { ErrorStrip(model: model) } }
                .overlay {
                    if let panel {
                        ZStack(alignment: .bottom) {
                            Color.black.opacity(0.3).ignoresSafeArea().onTapGesture { self.panel = nil }
                            VStack(alignment: .leading, spacing: 14) {
                                Text(panel == "账户" ? "账户与加入协作" : panel).font(.caption.bold()).foregroundStyle(TodoPalette.muted)
                                if panel == "账户" {
                                    Button("个人资料", systemImage: "person.crop.circle") {
                                        self.panel = nil
                                        Task { await model.openProfile() }
                                    }
                                    Divider()
                                    Button("用邀请码加入", systemImage: "person.badge.plus") {
                                        self.panel = nil
                                        model.error = nil
                                        model.sheet = .join
                                    }
                                    Divider()
                                    HStack {
                                        Label("服务地址", systemImage: "info.circle")
                                        Spacer()
                                        Text(model.endpoint).font(.caption).foregroundStyle(TodoPalette.muted)
                                    }
                                    Divider()
                                    Button("退出登录", systemImage: "xmark", role: .destructive) { self.panel = "退出登录？" }.foregroundStyle(TodoPalette.danger)
                                } else if panel == "退出登录？" {
                                    Text("重新登录后可以继续查看你的清单。").font(.subheadline)
                                    Button("退出登录", systemImage: "xmark", role: .destructive) { self.panel = nil; model.signOut() }.foregroundStyle(TodoPalette.danger)
                                } else {
                                    Button("协作邀请", systemImage: "envelope") {
                                        self.panel = nil
                                        model.error = nil
                                        model.sheet = .inbox
                                    }
                                }
                                Divider()
                                Button("取消") { self.panel = nil }.frame(maxWidth: .infinity, minHeight: 44)
                            }.buttonStyle(.plain).padding(16).background(surface, in: RoundedRectangle(cornerRadius: 16)).padding(16)
                        }
                    }
                }
                .onChange(of: model.sheet) { _, next in if next == nil { sharedCreation = false } }
                .fullScreenCover(item: $model.sheet) { sheet in
                    NavigationStack {
                        switch sheet {
                        case .create: TodoInput(model: model, joining: false, startShared: sharedCreation)
                        case .join: TodoInput(model: model, joining: true)
                        case .profile:
                            if let profile = model.account { ProfileScreen(model: model, profile: profile) }
                        case .members(let id): MembersScreen(model: model, id: id)
                        case .inbox: InvitationInbox(model: model)
                        case .editor: EditorScreen(model: model).interactiveDismissDisabled()
                        case .read(let id, let itemId): ReadScreen(model: model, id: id, itemId: itemId)
                        }
                    }
                    .safeAreaInset(edge: .bottom) { if sheet != .join { ErrorStrip(model: model) } }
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
                if filter == .shared {
                    boardSegment(selected: false, action: { early = true }, identifier: "board.filter.relations", spoken: "筛选 关系") {
                        Text("关系").frame(maxWidth: .infinity)
                    }
                }
                boardSegment(selected: model.filter == filter, action: { model.filter = filter },
                             identifier: "board.filter." + filter.rawValue, spoken: "筛选 " + filter.rawValue) {
                    Text(filter == .shared ? "单独共享" : filter.rawValue).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity)
                }
            }
        }.background(TodoPalette.subtle, in: RoundedRectangle(cornerRadius: 10))
            .accessibilityElement(children: .contain).accessibilityLabel("筛选")
    }

    private var layoutPicker: some View {
        HStack(spacing: 0) {
            boardSegment(selected: cards, action: { cards = true },
                         identifier: "board.layout.cards", spoken: "卡片") {
                Label("瀑布流", systemImage: "square.grid.2x2").labelStyle(.titleAndIcon)
            }
            boardSegment(selected: !cards, action: { cards = false },
                         identifier: "board.layout.list", spoken: "列表") {
                Label("列表", systemImage: "list.bullet").labelStyle(.titleAndIcon)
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
                // Leave enough space before the title for the native trailing swipe action.
                VStack(alignment: .leading, spacing: 4) {
                    Text(todo.title).lineLimit(2).foregroundStyle(TodoPalette.ink)
                    CreatorLine(model: model, todo: todo)
                    if todo.shared { ScopeSummary(model: model, todo: todo) }
                    if let lock = todo.lock, !lock.mine {
                        Label(lock.name + "正在编辑", systemImage: "lock.fill").font(.caption).foregroundStyle(ochre)
                    }
                }.padding(.leading, 16)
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
                    if todo.shared { ScopeSummary(model: model, todo: todo) }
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
                                Text((model.isMine(record) ? "我" : record.actorName) + " " + record.actionLabel).lineLimit(1)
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
    @State private var rebuild = false
    @State private var createAfterRebuild = false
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
                        VStack(alignment: .leading) {
                            Label("已归档", systemImage: "archivebox").bold()
                            Text("取消归档后会重新出现在面板").font(.caption)
                        }
                        Spacer()
                        Button("取消归档") { Task { await model.toggleArchive(todo) } }.disabled(model.busy)
                    }.font(.subheadline).padding(10)
                        .background(TodoPalette.subtle, in: RoundedRectangle(cornerRadius: 10))
                }
                Text(todo.shared ? "单独共享" : "个人").font(.caption).foregroundStyle(TodoPalette.muted)
                if todo.shared { ScopeSummary(model: model, todo: todo) }
                CreationTime(createdAt: todo.createdAt)
                HStack(spacing: 0) {
                    Button {
                        Task { await model.editTitle(todo) }
                    } label: {
                        HStack {
                            Text(todo.title).font(.title3.weight(.semibold)).foregroundStyle(TodoPalette.ink)
                            if todo.readOnly { Image(systemName: "lock").font(.caption) }
                        }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityHint("编辑标题")
                        .disabled(todo.titleVersion == nil || todo.readOnly || model.busy || model.syncMessage != nil)
                    if todo.titleVersion != nil && !todo.readOnly {
                        Menu {
                            Button("编辑标题", systemImage: "pencil") { Task { await model.editTitle(todo) } }
                                .disabled(todo.readOnly || model.syncMessage != nil)
                            if model.canDelete(todo.ownerId) {
                                Button(role: .destructive) { deletingTodo = true } label: {
                                    Label("删除 Todo", systemImage: "trash")
                                }.disabled(todo.readOnly || model.syncMessage != nil)
                            }
                        } label: { Image(systemName: "chevron.right").font(.caption).frame(width: 44, height: 44).contentShape(Rectangle()) }
                        .accessibilityLabel("Todo 操作")
                        .disabled(model.busy)
                    }
                }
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
            if todo.items.isEmpty {
                Text("暂无事项").frame(maxWidth: .infinity).padding(.vertical, 32)
                    .listRowBackground(paper).listRowSeparator(.hidden)
            }
            Button("建错地方了？") { rebuild = true }.foregroundStyle(ochre)
                .frame(maxWidth: .infinity).listRowBackground(paper).listRowSeparator(.hidden)
            if model.canDelete(todo.ownerId) && !todo.readOnly {
                Button("删除整张清单", role: .destructive) { deletingTodo = true }
                    .disabled(model.busy || model.syncMessage != nil).frame(maxWidth: .infinity)
                    .listRowBackground(paper).listRowSeparator(.hidden)
            }
        }
        .fullScreenCover(isPresented: $rebuild, onDismiss: {
            if createAfterRebuild {
                createAfterRebuild = false
                model.sheet = .create
            }
        }) {
            GuidancePage(title: "建错地方了？", close: { rebuild = false }) {
                Text(todo.title).font(.headline).foregroundStyle(TodoPalette.ink)
                GuidanceNote(message: "请在正确位置手动新建空清单，原件、成员和历史保留在原处。")
                Button {
                    createAfterRebuild = true
                    rebuild = false
                } label: { Text("手动新建空清单").commitStyle() }.disabled(model.busy)
                Text("删除原件对所有成员生效，无法收回别人已看过的内容。")
                if model.canDelete(todo.ownerId) && !todo.readOnly {
                    Button {
                        rebuild = false
                        deletingTodo = true
                    } label: {
                        Text("另行删除原件").foregroundStyle(TodoPalette.danger).frame(maxWidth: .infinity, minHeight: 44)
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(TodoPalette.line))
                    }.disabled(model.busy || model.syncMessage != nil)
                }
            }
        }
        .listStyle(.plain).scrollContentBackground(.hidden).background(paper)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: todo.items)
        .navigationTitle(todo.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(todo.title).font(.headline).lineLimit(1).truncationMode(.tail)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    model.openMembers(todo.id)
                } label: { HStack(spacing: 3) { Image(systemName: "person.2").font(.caption); Text("成员 · \(todo.members.count)").font(.caption) } }
            }.paperToolbar()
        }
        .safeAreaInset(edge: .bottom) {
            Button { Task { await model.open(todo, item: nil) } } label: {
                Label(todo.readOnly ? "写一条草稿" : "添加事项", systemImage: "plus")
                    .accessibilityHint(todo.readOnly ? "当前只读，新增内容先保留为草稿" : "")
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(TodoPalette.ink).background(TodoPalette.subtle, in: RoundedRectangle(cornerRadius: 10))
            }.buttonStyle(.plain).disabled(model.busy).padding(.horizontal).padding(.vertical, 8).background(paper)
        }
        .deletionPanel(deletingTodo ? todo.title : nil, item: false, cancel: { deletingTodo = false }) {
            deletingTodo = false
            Task { await model.delete(todo, item: nil) }
        }
        .deletionPanel(deletingItem?.title, item: true, cancel: { deletingItem = nil }) {
            if let item = deletingItem {
                deletingItem = nil
                Task { await model.delete(todo, item: item) }
            }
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
                            Text(item.title).font(.subheadline.weight(.medium)).lineLimit(2).minimumScaleFactor(0.92).strikethrough(item.done)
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
        .buttonStyle(.plain).listRowBackground(paper)
        .listRowInsets(EdgeInsets(top: 2, leading: 32, bottom: 2, trailing: 16))
        .contextMenu {
            if canDelete {
                Button("删除事项", systemImage: "trash", role: .destructive) { deletingItem = item }
                    .disabled(model.busy)
            }
        }
        .modifier(SwipeReveal(enabled: canDelete && !model.busy) { deletingItem = item })
    }
}

private struct LockBanner: View {
    let todo: Todo
    var body: some View {
        if let lock = todo.lock {
            Label {
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(lock.mine ? "你正在编辑" : lock.name + "正在编辑").font(.subheadline.bold())
                        Spacer()
                        if !lock.mine { Text("只读").font(.caption.bold()).padding(4).background(surface, in: Capsule()) }
                    }
                    Text(lock.mine ? "保存或取消后解锁" : "当前只读，锁释放后可编辑").font(.caption)
                }
            } icon: { Image(systemName: lock.mine ? "pencil" : "lock") }
            .frame(maxWidth: .infinity, alignment: .leading).padding(12)
            .foregroundStyle(ochre).background(TodoPalette.collaboration, in: RoundedRectangle(cornerRadius: 14))
        }
    }
}

private extension View {
    func authInput() -> some View {
        // Keep the 44 pt hit area, with a 42 pt visible field at the default text size.
        let shape = RoundedRectangle(cornerRadius: 10)
        return self.font(.subheadline).padding(.horizontal, 12).frame(minHeight: 44)
            .background(shape.fill(paper).padding(.vertical, 1))
            .overlay(shape.strokeBorder(TodoPalette.line).padding(.vertical, 1))
            .padding(.top, 5)
    }
}

private struct LoginScreen: View {
    @Bindable var model: TodoListModel
    @State private var username = ""
    @State private var password = ""
    @State private var register = false

    private func groupTitle(_ title: String) -> some View {
        Text(title).font(.caption.bold()).foregroundStyle(TodoPalette.muted)
            .frame(minHeight: 18.5).padding(.top, 12)
    }

    private func fieldLabel(_ label: String) -> some View {
        Text(label).font(.caption.bold()).foregroundStyle(TodoPalette.muted)
            .frame(minHeight: 19)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("相互记").font(.system(size: 27, weight: .bold)).frame(minHeight: 51)
                HStack(spacing: 2) {
                    ForEach([false, true], id: \.self) { mode in
                        Button { register = mode } label: {
                            Text(mode ? "注册" : "登录").font(.subheadline.bold())
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(register == mode ? surface : Color.clear, in: RoundedRectangle(cornerRadius: 9))
                        }.buttonStyle(.plain)
                    }
                }.padding(3).background(TodoPalette.subtle, in: RoundedRectangle(cornerRadius: 12))
                groupTitle("账户")
                fieldLabel("用户名").padding(.top, 8)
                TextField("", text: $username).accessibilityLabel("用户名").textContentType(.username)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().authInput()
                let label = register ? "密码（至少 6 个字符）" : "密码"
                fieldLabel(label).padding(.top, 7)
                SecureField("", text: $password).accessibilityLabel(label)
                    .textContentType(register ? .newPassword : .password).authInput()
                TodoPalette.line.frame(height: 1).padding(.top, 3)
                groupTitle("同步服务")
                fieldLabel("服务地址").padding(.top, 8)
                TextField("", text: $model.endpoint).accessibilityLabel("服务地址").keyboardType(.URL)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().authInput()
                Button {
                    Task { await model.signIn(username, password: password, register: register) }
                } label: {
                    Text(model.busy ? "正在连接…" : (register ? "注册并进入面板" : "登录"))
                        .font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(paper).background(ochre, in: RoundedRectangle(cornerRadius: 10))
                }.buttonStyle(CommitButtonStyle())
                .accessibilityIdentifier("login.submit")
                .padding(.top, 11)
                .disabled(model.busy || username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.isEmpty ||
                          (register && (password.count < 6 || password.count > 128 || username.count > 40)))
            }.padding(16)
        }.background(paper).foregroundStyle(TodoPalette.ink)
            .safeAreaInset(edge: .bottom) { ErrorStrip(model: model) }
    }
}

private struct TodoInput: View {
    let model: TodoListModel
    let joining: Bool
    @State private var scanHint = ""
    @State private var value = ""
    @State private var scanning = false
    @State private var selected: [Member] = []
    var startShared = false
    @State private var presentedInitialPicker = false
    @State private var choosing = false
    @FocusState private var focused: Bool
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if joining {
                    if let message = model.error ?? (scanHint.isEmpty ? nil : scanHint) {
                        Text(message).font(.subheadline).foregroundStyle(ochre).padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(TodoPalette.collaboration, in: RoundedRectangle(cornerRadius: 10))
                    }
                    Text("邀请码").font(.caption.bold()).foregroundStyle(TodoPalette.muted)
                }
                Text(joining ? "输入收到的邀请码" : "清单标题").font(.subheadline)
                TextField(joining ? "例如 8ACD26E74F190B83" : "例如，周末采购", text: $value)
                    .fieldBox()
                    .focused($focused).textInputAutocapitalization(joining ? .characters : .never).autocorrectionDisabled()
                    .onChange(of: value) { _, newValue in
                        if joining { model.error = nil; scanHint = ""; value = newValue.filter { !$0.isWhitespace }.uppercased() }
                    }
                if joining {
                    Button("扫描邀请二维码", systemImage: "qrcode.viewfinder") {
                        focused = false
                        model.error = nil
                        scanHint = ""
                        scanning = true
                    }.disabled(model.busy).frame(maxWidth: .infinity).fieldBox()
                    Text("扫码只会填入邀请码，请核对后再确认加入。").font(.footnote)
                    Label("已使用、已过期或不属于 TogetherKeep 的邀请码将无法使用。", systemImage: "info.circle")
                        .font(.caption).foregroundStyle(TodoPalette.muted).padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(TodoPalette.subtle, in: RoundedRectangle(cornerRadius: 10))
                } else {
                    Divider()
                    Text("共享范围").font(.caption.bold()).foregroundStyle(TodoPalette.muted)
                    Label(selected.isEmpty ? "个人" : "单独共享", systemImage: selected.isEmpty ? "lock" : "person.2").bold()
                    if selected.isEmpty {
                        Text("仅自己可见").font(.caption).foregroundStyle(TodoPalette.muted)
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
                    Button("更改范围") { choosing = true }.fieldBox()
                }
            }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(paper)
        .navigationDestination(isPresented: $choosing) { RecentCollaboratorPicker(model: model, selected: $selected) }
        .navigationTitle(joining ? "加入协作" : "新建清单")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("取消") { model.error = nil; model.sheet = nil }.disabled(model.busy) }
            if joining {
                ToolbarItem(placement: .confirmationAction) {
                    Button("确认加入") { Task { await model.createOrJoin(value, joining: true) } }
                        .disabled(value.isEmpty || model.busy)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !joining {
                let disabled = value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.busy
                Button { Task { await model.createOrJoin(value, joining: false, invitees: selected) } } label: {
                    Text(selected.isEmpty ? "保存为个人清单" : "保存并邀请 \(selected.count) 人").commitStyle()
                }.buttonStyle(CommitButtonStyle()).disabled(disabled).opacity(disabled ? 0.55 : 1).padding(16)
            }
        }
        .onAppear {
            if startShared && !joining && !presentedInitialPicker {
                presentedInitialPicker = true
                choosing = true
            }
        }
        .fullScreenCover(isPresented: $scanning) {
            InviteScanner(onUnavailable: { message in
                scanHint = message
                scanning = false
            }) { code in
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
                Text(todo.shared ? "只共享这张清单。关系和其他清单不受影响。" : "发出邀请后，对方接受才能看到这张清单。").statusTag()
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
                if todo.ownerId == model.account?.id {
                    Section {

                        VStack(alignment: .leading, spacing: 8) {
                            Text("用户名").font(.subheadline)
                            TextField("用户名", text: $username).textInputAutocapitalization(.never).autocorrectionDisabled()
                                .fieldBox().disabled(model.busy || todo.members.count >= 50)
                        }.listRowBackground(paper).listRowInsets(EdgeInsets()).listRowSeparator(.hidden)
                        Button {
                            let account = username.trimmingCharacters(in: .whitespacesAndNewlines)
                            Task {
                                await model.sendInvitation(to: account, byUsername: true, for: todo)
                                if model.error == nil { username = "" }
                            }
                        } label: { Text("发送邀请").fieldBox() }
                        .buttonStyle(.plain).listRowBackground(paper).listRowInsets(EdgeInsets()).listRowSeparator(.hidden)
                        .disabled(model.busy || todo.members.count >= 50 || username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        if todo.members.count >= 50 { Text("成员已满").foregroundStyle(.secondary) }
                    } header: {
                        HStack {
                            Text("定向邀请")
                            Spacer()
                            NavigationLink {
                                RecentCollaboratorPicker(model: model, selected: .constant([]), todoId: id)
                            } label: { Image(systemName: "person.badge.plus").frame(width: 44, height: 44) }
                            .accessibilityLabel("邀请协作人").disabled(model.busy || todo.members.count >= 50)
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
                                        Button("撤回", role: .destructive) { Task { await model.withdraw(entry, from: id) } }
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
                    Section("链接邀请") {
                        Text("邀请码可使用一次，24 小时内有效。请对方在「用邀请码加入」中输入并核对。").font(.caption)
                        if let code = model.invitation {
                            InviteBadge(code: code).equatable()
                            Text(code).font(.title3.monospaced()).textSelection(.enabled)
                            Button("复制邀请码", systemImage: "doc.on.doc") { UIPasteboard.general.string = code }
                            ShareLink(item: "在相互记的「用邀请码加入」中输入 " + code) { Label("分享邀请码", systemImage: "square.and.arrow.up") }

                        }
                        Button(model.invitation == nil ? "生成邀请码" : "生成新的邀请码") { Task { await model.generateCode(id) } }
                            .disabled(model.busy || todo.members.count >= 50)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden).background(paper)
        .navigationTitle("清单成员").navigationBarTitleDisplayMode(.inline)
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
                        Text(model.lease != nil ? "已锁定 Todo" : (entry.itemId == nil && !todo.readOnly ? "新增事项" : "本地草稿")).statusTag()
                    }.font(.caption).foregroundStyle(.secondary)
                    Divider()
                    if entry.submitted {
                        Text("正在确认上次提交，点「完成」重试。")
                            .font(.caption).foregroundStyle(.secondary)
                    } else if let lock = todo.lock, !lock.mine, !entry.text.isEmpty {
                        Text(lock.name + "正在编辑，草稿已保留。").font(.caption).foregroundStyle(ochre)
                    }
                    if entry.isTitle {
                        Text("Todo 标题").font(.subheadline)
                        TextField("Todo 标题", text: Binding(get: { model.draft?.text ?? "" }, set: { value in
                            if value.unicodeScalars.count <= 120 { model.changeText(value) }
                        }))
                        .fieldBox().focused($focused).disabled(model.busy || entry.submitted)
                        Spacer()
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
                    }.paperToolbar()
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成") {
                            if model.conflict != nil { revising = false }
                            else { Task { await model.save() } }
                        }.disabled(model.busy || entry.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }.paperToolbar()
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
                    Text(item.title).font(.title2.bold()).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    if let tail = item.text.split(separator: "\n", maxSplits: 1).dropFirst().first {
                        Text(String(tail)).textSelection(.enabled)
                    }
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
