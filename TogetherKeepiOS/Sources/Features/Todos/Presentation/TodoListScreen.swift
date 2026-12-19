import SwiftUI
import UIKit

enum TodoPalette {
    private static func uiAdaptive(_ light: Int, _ dark: Int) -> UIColor {
        UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        }
    }

    private static func adaptive(_ light: Int, _ dark: Int) -> Color { Color(uiAdaptive(light, dark)) }

    static let paper = adaptive(0xFFFDF8, 0x1E1D1A)
    static let surface = adaptive(0xFFFEFA, 0x2C2923)
    static let subtle = adaptive(0xF6F2E9, 0x282621)
    static let line = adaptive(0xE9E3D7, 0x454037)
    static let rim = adaptive(0xDCD5C6, 0x504A3E)
    static let ink = adaptive(0x26231D, 0xF7F2E7)
    static let muted = adaptive(0x6E685C, 0xBDB6A7)
    static let accent = adaptive(0x765014, 0xF5CC77)
    static let collaboration = adaptive(0xF6EAD0, 0x3D311D)
    static let action = adaptive(0xEED397, 0xEFD397)
    static let actionText = adaptive(0x33240A, 0x33240A)
    static let danger = adaptive(0xA03A2B, 0xF0A08F)
    static let dangerFill = adaptive(0xF8E5E0, 0x45251F)
    static let done = adaptive(0x40604B, 0xACCFB5)
    /// 已完成勾选框的底色（设计稿 `--green-fill`）。
    static let greenFill = adaptive(0xE6EFE6, 0x293A2E)
    /// 禁用文字：弱化色 × 0.55 叠在纸色上（设计稿 `.nav .text:disabled`）。
    static let disabledText = adaptive(0xAFABA2, 0x757168)
    /// 禁用图标：金色 × 0.55 叠在纸色上（设计稿 `.phone button:disabled`）。
    static let disabledIcon = adaptive(0xB49E7B, 0x947D4D)
    /// 禁用主按钮：设计稿是整组 0.55 透明度叠在纸色上——底色 = 0.55×金 + 0.45×纸色，
    /// 文字 = 0.55×字色 + 0.45×纸色。SwiftUI 的 opacity 是逐层叠的，所以直接给预混色。
    static let actionDisabled = adaptive(0xF6E6C3, 0x90815F)
    static let actionDisabledText = adaptive(0x8E8574, 0x2A2111)
    /// 禁用危险按钮：0.55×红 + 0.45×纸色；文字仍是纸色（纸色叠纸色不变）。
    static let dangerDisabled = adaptive(0xCB9287, 0x92655A)

    // 自绘导航栏（UIKit）直接用 UIColor。
    static let uiPaper = uiAdaptive(0xFFFDF8, 0x1E1D1A)
    static let uiSurface = uiAdaptive(0xFFFEFA, 0x2C2923)
    static let uiSubtle = uiAdaptive(0xF6F2E9, 0x282621)
    static let uiLine = uiAdaptive(0xE9E3D7, 0x454037)
    static let uiRim = uiAdaptive(0xDCD5C6, 0x504A3E)
    static let uiInk = uiAdaptive(0x26231D, 0xF7F2E7)
    static let uiMuted = uiAdaptive(0x6E685C, 0xBDB6A7)
    static let uiAccent = uiAdaptive(0x765014, 0xF5CC77)
    static let uiCollaboration = uiAdaptive(0xF6EAD0, 0x3D311D)
    static let uiAction = uiAdaptive(0xEED397, 0xEFD397)
    static let uiActionText = uiAdaptive(0x33240A, 0x33240A)
    static let uiDanger = uiAdaptive(0xA03A2B, 0xF0A08F)
    static let uiDangerFill = uiAdaptive(0xF8E5E0, 0x45251F)
    static let uiDone = uiAdaptive(0x40604B, 0xACCFB5)
    static let uiDisabledText = uiAdaptive(0xAFABA2, 0x757168)
    static let uiDisabledIcon = uiAdaptive(0xB49E7B, 0x947D4D)
}

private let ochre = TodoPalette.accent
private let paper = TodoPalette.paper
private let surface = TodoPalette.surface
/// 设计稿的 irreversible 文案：新建清单页、清单成员页共用。
private let irreversibleCopy = "只共享这张清单。首次发出邀请或生成码后，永久归为单独共享，即使没人加入也不会转回个人。"

/// 设计稿 `.tag`：10.5pt/720，行高 16.8，内边距 2/6，圆角 6，金色字，不换行。
/// 编辑页上下文行用金色浅底，横幅里用纸面底。
private struct PaperStatusTag: View {
    let text: String
    var fill: Color = TodoPalette.collaboration

    var body: some View {
        PaperText(text, size: 10.5, weight: .semibold, color: ochre, lineHeight: 16.8, wraps: false)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(fill, in: RoundedRectangle(cornerRadius: 6))
    }
}

/// 设计稿 `.scroll.sheet` 里的分组：`.group` 上下内边距 12/4、行距 8，可带 1pt 顶线。
private struct SheetGroup<Content: View>: View {
    var topLine = false
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8, content: content)
            // 顶线占 1pt：内边距从线下起算，所以带线的分组上内边距是 12 + 1。
            .padding(.top, topLine ? 13 : 12).padding(.bottom, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) {
                if topLine { Rectangle().fill(TodoPalette.line).frame(height: 1) }
            }
    }
}

private struct GuidancePage<Body: View>: View {
    let title: String
    /// 设计稿没有返回入口的说明页：导航栏左侧留空，只留一个不可见、但可点可朗读的「返回」，并支持从左缘右滑关闭。
    var showsBack = true
    let close: () -> Void
    @ViewBuilder var content: () -> Body
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0, content: content)
                    .padding(.top, 6).padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(paper)
            .paperNavigation(title: title,
                             left: [showsBack ? .textButton("返回", icon: .chevronLeft, action: close)
                                              : .hiddenButton("返回", action: close)])
            .modifier(EdgeSwipeToClose(enabled: !showsBack, action: close))
        }.tint(ochre)
    }
}

/// 从左缘向右滑关闭（设计稿没有可见返回入口的页面）。
private struct EdgeSwipeToClose: ViewModifier {
    let enabled: Bool
    let action: () -> Void
    @GestureState private var drag: CGFloat?

    func body(content: Content) -> some View {
        if enabled {
            content.simultaneousGesture(
                DragGesture(minimumDistance: 12, coordinateSpace: .global)
                    .updating($drag) { value, state, _ in
                        guard value.startLocation.x <= 40,
                              abs(value.translation.width) > abs(value.translation.height) else { return }
                        state = value.translation.width
                    }
                    .onEnded { value in
                        guard value.startLocation.x <= 40, value.translation.width >= 56,
                              abs(value.translation.width) > abs(value.translation.height) * 1.5 else { return }
                        action()
                    }
            )
        } else {
            content
        }
    }
}

/// 单独共享清单的成员行：设计稿 `.who`，11.5pt、行高 18.4，弱化色，可换行。
private struct ScopeSummary: View {
    let model: TodoListModel
    let todo: Todo
    private var text: String {
        let names = todo.members.count <= 1 ? "目前仅自己可见"
            : todo.members.map { $0.id == model.account?.id ? "我" : $0.readableName }.joined(separator: "、")
        return todo.invites.contains { $0.currentStatus == .pending } ? names + " · 待接受" : names
    }
    var body: some View {
        // 设计稿 `.who`：11.5pt、行高 18.4，弱化色；`.phone .row .who { white-space: normal }`，可换行。
        PaperText(text, size: 11.5, color: TodoPalette.muted, lineHeight: 18.4,
                  breakAnywhere: true, newlines: .preserveLines, width: .fill)
    }
}

/// 设计稿 `.scope-head`：30×30 图标块 + 10pt 间距 + 标题（16pt、行高 1.45）+ 3pt + 说明（手机端 12pt、`small` 的行高 1.55），上下各 10pt。
private struct ScopeHead: View {
    let shared: Bool

    var body: some View {
        HStack(spacing: 10) {
            PaperIcon(name: shared ? .userPlus : .lock, size: 17)
                .foregroundStyle(shared ? TodoPalette.accent : TodoPalette.muted)
                .frame(width: 30, height: 30)
                .background(shared ? TodoPalette.collaboration : TodoPalette.subtle, in: RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 3) {
                PaperText(shared ? "单独共享" : "个人", size: 16, weight: .semibold, color: TodoPalette.ink, lineHeight: 23.2)
                PaperText(shared ? "逐张邀请，接受后仅共享该张" : "仅自己可见", size: 12, color: TodoPalette.muted, lineHeight: 18.6)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 10)
    }
}

struct TodoListScreen: View {
    @Bindable var model: TodoListModel
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var panel: String?
    @State private var hiddenInvite: String?
    @State private var boardActions: BoardActionRequest?
    @State private var swipe = SwipeCoordinator()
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
            // 设计稿 `.empty`：上距 56、左右 16、下距 20，行距 10，内容盒 338pt 宽。
            VStack(spacing: 10) {
                PaperIcon(name: .checklist, size: 30).foregroundStyle(TodoPalette.muted)
                PaperText("先记一件自己的事", size: 15, weight: .semibold, color: TodoPalette.ink, lineHeight: 24)
                PaperCommitButton(title: "新建个人清单") { create() }
                Button { early = true } label: {
                    PaperText("建立关系", size: 12.5, weight: .semibold, color: TodoPalette.accent).linkButton()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("建立关系"))
            }
            .frame(width: 338)
            .padding(.top, 56).padding(.bottom, 20)
            .frame(maxWidth: .infinity)
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
            .listRowBackground(paper).listRowSeparator(.hidden)
        } else if model.visibleTodos.isEmpty {
            // 空状态提示跟工具行放在同一行里（见上面 List 的首行），单独成行会被列表行的最小高度往下挤。
            EmptyView()
        } else {
            let sharedFirst = !model.visibleTodos.contains { !$0.shared }
            ForEach([sharedFirst, !sharedFirst], id: \.self) { shared in
                let items = model.visibleTodos.filter { $0.shared == shared }
                if !items.isEmpty || model.filter == .all {
                    // 设计稿 `.set`：下外边距 12；卡片网格的行高向上取整（`ceil(卡高 + 8)`），实际在末张卡片下留出约 8.7pt，
                    // 所以卡片底到下一组顶线是 8 + 6 + 12 再多约 1pt（设计节点：卡片底 446 → 顶线 473 → 分组头 480）。
                    BoardSet(model: model, shared: shared, items: items, cards: cards,
                             showsTopLine: shared != sharedFirst, request: $boardActions, swipe: swipe,
                             create: { create(shared) })
                        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 13, trailing: 16))
                        .listRowBackground(paper).listRowSeparator(.hidden)
                }
            }
        }
    }

    var body: some View {
        Group {
            if model.account != nil {
                NavigationStack(path: $model.path) {
                    List {
                        // 设计稿：筛选分段紧贴导航栏（顶距 0），工具行上下各 6，邀请横幅下 8。
                        VStack(alignment: .leading, spacing: 6) {
                            filterPicker
                            if !firstUse { toolsRow }
                            if let first = model.incomingInvitations.first, first.id != hiddenInvite {
                                let count = model.incomingInvitations.count
                                // 设计稿 `.banner.invite-hint`：上下 4、左右 10、圆角 10；文字按钮 44 高，关闭 44×44。
                                HStack(spacing: 9) {
                                    Button {
                                        model.error = nil
                                        model.sheet = .inbox
                                    } label: {
                                        // 设计稿的按钮内容是「图标 + 4pt 外边距 + ` 1 份邀请待确认`」：图标右侧那个空格要保留，
                                        // 所以图标到数字的间距是 4pt + 一个 12.5pt 粗体空格的宽度。
                                        HStack(spacing: 4 + PaperFont.spaceWidth(size: 12.5, weight: .semibold)) {
                                            PaperIcon(name: .users, size: 18).foregroundStyle(TodoPalette.accent).offset(y: 1)
                                            PaperText("\(count) 份邀请待确认", size: 12.5, weight: .semibold,
                                                      color: TodoPalette.accent, wraps: false, truncates: true)
                                        }
                                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                        .contentShape(Rectangle())
                                    }
                                    .accessibilityLabel(Text("\(count) 份邀请待确认"))
                                    Button { hiddenInvite = first.id } label: {
                                        // 图标在 44pt 按钮里偏左 2pt：设计稿给图标留了 4pt 右外边距再居中。
                                        PaperIcon(name: .x, size: 18).foregroundStyle(TodoPalette.accent).offset(x: -2, y: 1)
                                            .frame(width: 44, height: 44).contentShape(Rectangle())
                                    }.accessibilityLabel("收起邀请提示")
                                }
                                .buttonStyle(.plain)
                                .padding(.horizontal, 10).padding(.vertical, 4)
                                .background(TodoPalette.collaboration, in: RoundedRectangle(cornerRadius: 10))
                            }
                            if let notice = model.notice {
                                PaperText(notice, size: 11.5, color: TodoPalette.muted).hintText()
                                    .task(id: notice) {
                                        do { try await Task.sleep(for: .seconds(3)) } catch { return }
                                        model.dismissNotice(notice)
                                    }
                            }

                            if let sync = model.syncMessage {
                                Label {
                                    PaperText(sync, size: 11.5, color: TodoPalette.muted)
                                } icon: {
                                    Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(TodoPalette.muted)
                                }
                            }

                            // 设计稿：没有分组时，提示紧跟工具行下方 6pt（工具行 102..146 → 提示 152）。
                            if !firstUse && model.visibleTodos.isEmpty {
                                PaperText(model.filter == .archived ? "暂无归档清单" : "暂无清单", size: 11.5, color: TodoPalette.muted).hintText()
                            }
                        }
                        .listRowInsets(EdgeInsets(top: 0, leading: 16,
                                                  bottom: firstUse ? 0 : (model.incomingInvitations.first?.id == hiddenInvite ? 6 : 8),
                                                  trailing: 16))
                        .listRowSeparator(.hidden).listRowBackground(paper)
                        groups
                    }
                    .listStyle(.plain).scrollContentBackground(.hidden)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: model.visibleTodos.map(\.id))
                    .refreshable { await model.refresh() }
                    .background(paper)
                    .paperNavigation(title: "相互记", identifier: "面板", left: boardLeft, right: boardRight)
                    .safeAreaInset(edge: .bottom) {
                        if !firstUse {
                            PaperCommitButton(title: "＋ 新建清单 · 默认个人") { create() }.paperDetailFoot()
                        }
                    }
                    .fullScreenCover(isPresented: $early) {
                        GuidancePage(title: "统一切换前", showsBack: false, close: { early = false }) {
                            SheetGroup {
                                PaperText("当前版本", size: 13, color: TodoPalette.muted).sheetGroupTitle()
                                PaperNotice(text: "关系协作将在统一切换后开放。").padding(.vertical, 6)
                                PaperText("仍可按原规则使用个人与协作清单。旧邀请码仍按原期限有效，暂不更改分类或权限。",
                                          size: 12, color: TodoPalette.muted).sheetHint()
                            }
                            .padding(.bottom, 8)
                            SheetGroup(topLine: true) {
                                PaperText("提前安装的设备", size: 13, color: TodoPalette.muted).sheetGroupTitle()
                                PaperText("请留意原安装渠道的切换时间。切换后旧页面上的确认失效，请联网核对后重新操作。",
                                          size: 12, color: TodoPalette.muted).sheetHint()
                            }
                        }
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
                        if panel == "账户" {
                            PaperMenu(title: "账户与加入协作", cancel: { self.panel = nil }) {
                                PaperMenuRow(title: "个人资料", icon: .users) {
                                    self.panel = nil
                                    Task { await model.openProfile() }
                                }
                                PaperMenuRow(title: "用邀请码加入", icon: .userPlus) {
                                    self.panel = nil
                                    model.error = nil
                                    model.sheet = .join
                                }
                                PaperMenuInfoRow(title: "服务地址", icon: .info, detail: model.endpoint)
                                PaperMenuRow(title: "退出登录", icon: .x, danger: true) { self.panel = "退出登录？" }
                            }
                        } else if panel == "退出登录？" {
                            PaperMenu(title: "退出登录？", message: "重新登录后可以继续查看你的清单。", cancel: { self.panel = nil }) {
                                PaperMenuRow(title: "退出登录", icon: .x, danger: true) { self.panel = nil; model.signOut() }
                            }
                        } else {
                            let count = model.incomingInvitations.count
                            PaperMenu(title: "更多", cancel: { self.panel = nil }) {
                                PaperMenuRow(title: count > 0 ? "协作邀请 · \(count)" : "协作邀请", icon: .users) {
                                    self.panel = nil
                                    model.error = nil
                                    model.sheet = .inbox
                                }
                            }
                        }
                    }
                }
                .onChange(of: model.sheet) { _, next in if next == nil { sharedCreation = false } }
                .fullScreenCover(item: $model.sheet, onDismiss: {
                    // 拒绝邀请后跳到协作邀请页：等加入页收起再弹出。
                    if let toast = model.consumePendingInbox() {
                        model.sheet = .inbox
                        model.showToast(toast)
                    }
                }) { sheet in
                    NavigationStack {
                        switch sheet {
                        case .create: TodoInput(model: model, startShared: sharedCreation)
                        case .join: JoinScreen(model: model)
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
                    .overlay(alignment: .bottom) { ToastLayer(model: model).padding(.bottom, 84) }
                }
            } else {
                LoginScreen(model: model)
            }
        }
        .tint(ochre)
        .overlay(alignment: .bottom) { ToastLayer(model: model).padding(.bottom, 84) }
        .task(id: phase == .active ? model.account?.id : nil) {
            guard phase == .active, model.account != nil else { return }
            await model.observe()
        }
    }

    /// 导航栏左侧：账户头像（30pt），无障碍标签「账户与加入协作」。
    private var boardLeft: [PaperNavItem] {
        guard let account = model.account else { return [] }
        return [.avatarButton(model: model, member: account, label: "账户与加入协作",
                              identifier: "board.account", disabled: model.busy) { panel = "账户" }]
    }

    /// 导航栏右侧：建立关系、更多（带待确认邀请数角标）。
    private var boardRight: [PaperNavItem] {
        [.iconButton(.userPlus, label: "建立关系") { early = true },
         .iconButton(.more, label: "更多", badge: model.incomingInvitations.count) { panel = "更多" }]
    }

    /// 设计稿 `.tools`：左侧「建立关系」文字按钮，右侧视图切换，两端对齐。
    /// 图标比居中低 1pt、文字高 0.4pt，是设计稿行内对齐的结果。
    private var toolsRow: some View {
        HStack(spacing: 6) {
            Button { early = true } label: {
                HStack(spacing: 4) {
                    PaperIcon(name: .plus, size: 18).foregroundStyle(TodoPalette.accent).offset(y: 1)
                    PaperText("建立关系", size: 12.5, weight: .semibold, color: TodoPalette.accent).offset(y: -0.4)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("建立关系"))
            Spacer(minLength: 6)
            layoutPicker.fixedSize(horizontal: true, vertical: false)
        }
    }

    /// 设计稿 `.phone .segment`：浅底圆角 12、内边距 3、项间距 2、按钮高 44、圆角 9；
    /// 五个页签按「内容宽 + 均分剩余」排（`.phone .segment button { flex: auto }`），不是等宽。
    /// 选中项为纸面底 + 墨色字（设计稿的 0 1px 4px 投影在渲染图里看不出来，不画）。
    private var filterPicker: some View {
        PaperFlexRow(spacing: 2) {
            ForEach(BoardFilter.allCases, id: \.self) { filter in
                if filter == .shared {
                    boardSegment(selected: false, action: { early = true }, identifier: "board.filter.relations",
                                 spoken: "筛选 关系", title: "关系")
                }
                boardSegment(selected: model.filter == filter, action: { model.filter = filter },
                             identifier: "board.filter." + filter.rawValue, spoken: "筛选 " + filter.rawValue,
                             title: filter == .shared ? "单独共享" : filter.rawValue)
            }
        }
        .padding(3)
        .background(TodoPalette.subtle, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .contain).accessibilityLabel("筛选")
    }

    /// 设计稿 `.phone .layout`：无底色、项间距 4、左右各 7pt；选中项为金色字 + 金色浅底。
    private var layoutPicker: some View {
        PaperFlexRow(spacing: 4) {
            layoutSegment(selected: cards, action: { cards = true },
                          identifier: "board.layout.cards", spoken: "卡片", icon: .grid, title: "瀑布流")
            layoutSegment(selected: !cards, action: { cards = false },
                          identifier: "board.layout.list", spoken: "列表", icon: .list, title: "列表")
        }
        .accessibilityElement(children: .contain).accessibilityLabel("展示方式")
    }

    private func boardSegment(
        selected: Bool, action: @escaping () -> Void, identifier: String, spoken: String, title: String
    ) -> some View {
        Button(action: action) {
            PaperText(title, size: 12, weight: .semibold, color: selected ? TodoPalette.ink : TodoPalette.muted,
                      alignment: .center, wraps: false)
                .padding(.horizontal, 2)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background {
                    if selected {
                        RoundedRectangle(cornerRadius: 9).fill(surface)
                    }
                }
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            // The 「归档」 filter and the 「归档」 panel action must not share a label.
            .accessibilityIdentifier(identifier).accessibilityLabel(spoken)
    }

    private func layoutSegment(
        selected: Bool, action: @escaping () -> Void, identifier: String, spoken: String,
        icon: PaperIconName, title: String
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                PaperIcon(name: icon, size: 13).foregroundStyle(selected ? TodoPalette.accent : TodoPalette.muted)
                PaperText(title, size: 12, weight: .semibold, color: selected ? TodoPalette.accent : TodoPalette.muted, wraps: false)
            }
            .padding(.horizontal, 7)
            .frame(minWidth: 44, minHeight: 44)
            .background(selected ? TodoPalette.collaboration : Color.clear, in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier(identifier).accessibilityLabel(spoken)
    }
}

/// 设计稿 `.set`：分组头（`.spread` + `.scope-head` + `.group-add`）、清单区（卡片瀑布流 / 列表行）和空分组提示。
private struct BoardSet: View {
    let model: TodoListModel
    let shared: Bool
    let items: [Todo]
    let cards: Bool
    let showsTopLine: Bool
    @Binding var request: BoardActionRequest?
    let swipe: SwipeCoordinator
    let create: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if showsTopLine { Rectangle().fill(TodoPalette.line).frame(height: 1) }
            HStack(spacing: 6) {
                // 设计稿 `.scope-head`：30×30 图标块 + 10pt + 文字块，上下内边距 10。
                HStack(spacing: 10) {
                    PaperIcon(name: shared ? .userPlus : .lock, size: 17)
                        .foregroundStyle(TodoPalette.muted)
                        .frame(width: 30, height: 30)
                        .background(TodoPalette.subtle, in: RoundedRectangle(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 3) {
                        PaperText(shared ? "单独共享" : "个人", size: 16, weight: .semibold, color: TodoPalette.ink, lineHeight: 23.2)
                        PaperText(shared ? "逐张邀请，接受后仅共享该张" : "仅自己可见", size: 12, color: TodoPalette.muted, lineHeight: 18.6)
                    }
                }
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                if model.filter != .archived {
                    Button(action: create) {
                        PaperIcon(name: .plus, size: 18).foregroundStyle(TodoPalette.accent)
                            .frame(width: 44, height: 44)
                            .background(TodoPalette.collaboration, in: RoundedRectangle(cornerRadius: 13))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(shared ? "新建单独共享清单" : "新建个人清单")
                }
            }
            .padding(.top, showsTopLine ? 6 : 0)
            if items.isEmpty {
                // 设计稿 `.phone .set > .hint`：12pt，行高 18.6，左缩进 40。
                PaperText("暂无未归档清单", size: 12, color: TodoPalette.muted, lineHeight: 18.6)
                    .padding(.leading, 40).frame(maxWidth: .infinity, alignment: .leading)
            } else if cards {
                // 设计稿 `.cards`：每张卡片下留 8pt（瀑布流行距），容器再留 6pt。
                TodoWaterfall {
                    ForEach(items) { BoardCard(model: model, todo: $0, request: $request, swipe: swipe) }
                }
                .padding(.bottom, 6)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, todo in
                        BoardRow(model: model, todo: todo, request: $request, swipe: swipe, showsSeparator: index > 0)
                    }
                }
            }
        }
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
        // 末张卡片下方也留一个行距（设计稿每张卡片都有 8pt 下外边距）。
        return (heights.max() ?? 0, positions, columnWidth)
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

/// 详情页的创建时间（设计稿 `.created-line`）：12pt 时钟图标 + 4pt + 「M月D日 HH:mm」，11.5pt 弱化色。
/// 缺失时显示「创建时间未知」。
private struct CreationTime: View {
    let createdAt: Int64?
    @Environment(\.timeZone) private var timeZone

    var body: some View {
        HStack(spacing: 4) {
            if let createdAt {
                PaperIcon(name: .clock, size: 12).foregroundStyle(TodoPalette.muted)
                PaperText(Self.label(milliseconds: createdAt, timeZone: timeZone), size: 11.5, color: TodoPalette.muted, lineHeight: 18.4)
            } else {
                PaperText("创建时间未知", size: 11.5, color: TodoPalette.muted, lineHeight: 18.4)
            }
        }
    }

    /// 设计稿 `shortDate(todo) + " " + createdTime`：「12月18日 08:00」。
    static func label(milliseconds: Int64, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.month, .day, .hour, .minute], from: Date(timeIntervalSince1970: Double(milliseconds) / 1_000))
        return String(format: "%d月%d日 %02d:%02d", parts.month ?? 0, parts.day ?? 0, parts.hour ?? 0, parts.minute ?? 0)
    }
}

private struct ErrorStrip: View {
    let model: TodoListModel
    var body: some View {
        if let message = model.error {
            HStack {
                Image(systemName: "exclamationmark.circle")
                // 系统提示条（不在设计稿里）：原来的 `.footnote` 文字换成 13pt 的 PaperText。
                PaperText(message, size: 13, color: Color.primary)
                Spacer()
                Button("关闭", systemImage: "xmark") { model.error = nil }.labelStyle(.iconOnly)
            }.padding(12).background(.regularMaterial)
        }
    }
}

/// 设计稿 `.check .mark`：19×19 圆圈、描边 1.4；已完成为绿描边 + 浅绿底 + 11pt 绿色对勾。
private struct CheckMark: View {
    let done: Bool
    var body: some View {
        ZStack {
            if done {
                Circle().fill(TodoPalette.greenFill)
                PaperIcon(name: .check, size: 11).foregroundStyle(TodoPalette.done)
            }
            // 设计稿 `.check .mark`：19×19、border 1.4px。Chromium 把 1.4px 的边框落到整设备像素，
            // 参考图里是 19pt 外径内 1.0pt（3px）的描边，这里按参考图取 1.0。
            Circle().strokeBorder(done ? TodoPalette.done : TodoPalette.muted, lineWidth: 1.0)
        }
        .frame(width: 19, height: 19)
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
        // 设计稿 `.record`：12pt 弱化色、行高 19.2，头像 16、间距 4，动作加粗（勾选为绿色），时间 11pt 靠右。
        // 头像与文字之间是 4pt；操作人和动作在设计稿里同属一个 span、中间只有一个空格，
        // 所以 HStack 自身不再带间距（否则空格之外会再叠 4pt）。
        HStack(spacing: 0) {
            MemberAvatar(model: model, member: Member(id: record.actorId, name: record.actorName), size: 16)
                .padding(.trailing, 4)
            PaperText(actor, size: 12, color: TodoPalette.muted, lineHeight: 19.2, wraps: false, truncates: true)
            // 设计稿里操作人和动作之间是一个空格；用实测的空格宽度补出这段间隔。
            PaperText(record.actionLabel, size: 12, weight: .semibold,
                      color: record.checked ? TodoPalette.done : TodoPalette.muted,
                      lineHeight: 19.2, wraps: false, truncates: true)
                .padding(.leading, PaperFont.spaceWidth(size: 12))
            Spacer(minLength: 4)
            PaperText(time, size: 11, color: TodoPalette.muted, wraps: false, truncates: true)
        }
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
            // 设计稿 `.history`：落在事项列（左边距 44），2pt 竖线 + 8pt 内边距，下外边距 10。
            VStack(alignment: .leading, spacing: 0) {
                if model.isExpanded(item.id), !model.records(for: item.id).isEmpty {
                    ForEach(Array(model.records(for: item.id).enumerated()), id: \.element.id) { index, record in
                        RecordLine(model: model, record: record, timeZone: timeZone, identifier: lineIdentifier(record))
                            .padding(.top, index == 0 ? 0 : 6)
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
                        // 设计稿 `.history .linkbtn`：12.5pt/620 金色文字按钮，内容宽（最小 44×44）、44 高，文字左对齐。
                        PaperText(toggleLabel, size: 12.5, weight: .semibold, color: TodoPalette.accent, wraps: false)
                            .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(toggleLabel))
                    .paperDisabled(model.isLoadingRecords(item.id))
                    .accessibilityIdentifier("todo.records." + item.title)
                }
            }
            .padding(.leading, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .leading) { Rectangle().fill(TodoPalette.line).frame(width: 2) }
            .padding(.leading, 44)
            .padding(.bottom, 10)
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
    let swipe: SwipeCoordinator
    /// 设计稿：分隔线只画在行与行之间（`.rows li + li`），每组第一行不画。
    var showsSeparator = true
    @State private var press = BoardPressState()

    var body: some View {
        VStack(spacing: 0) {
            if showsSeparator { Rectangle().fill(TodoPalette.line).frame(height: 1) }
            Button { press.tap { model.path.append(todo.id) } } label: {
                // 设计稿 `.row`：图标块 30、列间距 10、上下内边距 10，内容至少 44 高。
                HStack(spacing: 10) {
                    PaperIcon(name: todo.shared ? .users : .checklist, size: 17)
                        .foregroundStyle(todo.shared ? TodoPalette.accent : TodoPalette.muted)
                        .frame(width: 30, height: 30)
                        .background(todo.shared ? TodoPalette.collaboration : TodoPalette.subtle, in: RoundedRectangle(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 0) {
                        // 设计稿 `.row-copy strong`：15pt/660，行高 19.5，不限行数；`.phone` 上 overflow-wrap: anywhere。
                        PaperText(todo.title, size: 15, weight: .semibold, color: TodoPalette.ink,
                                  lineHeight: 19.5, breakAnywhere: true)
                        CreatorLine(model: model, todo: todo, avatarSize: 17).padding(.top, 7)
                        if todo.shared { ScopeSummary(model: model, todo: todo).padding(.top, 6) }
                        if let lock = todo.lock, !lock.mine {
                            // 设计稿 `.lockline`：12pt 图标 + 4pt 间距 + 12pt/650 金色文字。
                            HStack(spacing: 4) {
                                PaperIcon(name: .lock, size: 12).foregroundStyle(TodoPalette.accent)
                                PaperText(lock.name + "正在编辑", size: 12, weight: .semibold, color: TodoPalette.accent)
                            }
                            .padding(.top, 7)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // 设计稿 `.row-meta`：右对齐，行距 3。
                    VStack(alignment: .trailing, spacing: 3) {
                        CollaboratorStack(model: model, todo: todo, avatarSize: 18)
                        PaperText(todo.items.isEmpty ? "暂无事项" : todo.progress, size: 13, weight: .semibold, color: TodoPalette.muted)
                        if todo.isComplete { PaperText("已完成", size: 12.5, color: TodoPalette.muted, lineHeight: 19.375) }
                    }
                }
                .padding(.leading, model.isMine(todo) ? 9 : 0)
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
                // 本人创建的清单用左侧竖条区分；颜色之外还有创建者行的「我」。
                .overlay(alignment: .leading) {
                    if model.isMine(todo) { Rectangle().fill(TodoPalette.accent).frame(width: 3) }
                }
            }
            .buttonStyle(BoardButtonStyle(press: press))
            .overlay {
                if press.highlighted {
                    RoundedRectangle(cornerRadius: 10).stroke(TodoPalette.accent, lineWidth: 1.5)
                        .padding(2).allowsHitTesting(false)
                }
            }
            .modifier(BoardActions(model: model, todo: todo, press: press, request: $request, swipe: swipe, allowsSwipe: true))
        }
        .accessibilityIdentifier("todo.row." + todo.title).accessibilityHint("长按打开菜单")
    }
}

private struct BoardCard: View {
    let model: TodoListModel
    let todo: Todo
    @Binding var request: BoardActionRequest?
    let swipe: SwipeCoordinator
    @State private var press = BoardPressState()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { press.tap { model.path.append(todo.id) } } label: {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: 8) {
                        // 设计稿 `.card-title`：16pt/690，行高 1.32（21.12），最多 2 行，anywhere。
                        PaperText(todo.title, size: 16, weight: .semibold, color: TodoPalette.ink,
                                  lineHeight: 21.12, lineLimit: 2, truncates: true, breakAnywhere: true, width: .fill)
                        CollaboratorStack(model: model, todo: todo, avatarSize: 18)
                    }
                    // 设计稿 `.creator-line`：上距 4，11pt，行高 17.6。
                    CreatorLine(model: model, todo: todo).padding(.top, 4)
                    if todo.shared { ScopeSummary(model: model, todo: todo).padding(.top, 3) }
                    if let lock = todo.lock, !lock.mine {
                        // 设计稿 `.lockline`：上距 4，12pt 图标 + 4pt 间距 + 12pt/650 金色文字。
                        HStack(spacing: 4) {
                            PaperIcon(name: .lock, size: 12).foregroundStyle(TodoPalette.accent)
                            PaperText(lock.name + "正在编辑", size: 12, weight: .semibold, color: TodoPalette.accent)
                        }
                        .padding(.top, 4)
                    }
                    // 设计稿 `.card-progress`：11.25pt/650 弱化色右对齐，上距 4，下内边距 2，1pt 底线，再下 2。
                    PaperText(todo.progress, size: 11.25, weight: .semibold, color: TodoPalette.muted,
                              lineHeight: 18, alignment: .trailing, width: .fill)
                        .padding(.top, 4).padding(.bottom, 2)
                        .overlay(alignment: .bottom) { Rectangle().fill(TodoPalette.line).frame(height: 1) }
                        .padding(.bottom, 2)
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(BoardButtonStyle(press: press)).accessibilityIdentifier("todo.card." + todo.title)
                .accessibilityHint("长按打开菜单")
            if todo.items.isEmpty {
                // 设计稿 `.card-empty`：12pt 弱化色，上 8 下 2。
                PaperText("暂无事项", size: 12, color: TodoPalette.muted, lineHeight: 19.2)
                    .padding(.top, 8).padding(.bottom, 2).allowsHitTesting(false)
            }
            ForEach(todo.previewItems) { entry in
                // 设计稿 `.preview li`：勾选列 44pt + 2pt 间距 + 文字列；无记录 34 高，有记录 44 高。
                HStack(spacing: 2) {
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
                        // 设计稿 `.task`：15pt、行高 19.5、单行省略、上下内边距 5（有记录时 1）；
                        // `.peek`：上距 1、11.5pt、行高 15.525、恒为绿色；已完成只给标题加删除线。
                        VStack(alignment: .leading, spacing: 1) {
                            PaperText(entry.title, size: 15, color: entry.done ? TodoPalette.muted : TodoPalette.ink,
                                      lineHeight: 19.5, wraps: false, truncates: true, strikethrough: entry.done)
                            // 卡片上只给「谁做了什么」，时间与全部记录留给详情页。
                            if let record = entry.lastRecord {
                                PaperText((model.isMine(record) ? "我" : record.actorName) + " " + record.actionLabel,
                                          size: 11.5, color: TodoPalette.done, lineHeight: 15.525, wraps: false, truncates: true)
                            }
                        }
                        .padding(.vertical, entry.lastRecord == nil ? 5 : 1)
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }.accessibilityHint("查看 Todo 详情")
                }
                // A row without a record stays 34pt with the 44×44 hit area overflowing
                // it; a row with a record is 44pt.
                .frame(height: entry.lastRecord == nil ? 34 : 44)
            }
            if todo.items.count > Todo.previewLimit {
                Button { press.tap { model.path.append(todo.id) } } label: {
                    // 设计稿 `.more`：12.5pt/650 金色，上距 2，左右内边距 2，最小高 34。
                    PaperText("查看全部 \(todo.items.count) 项", size: 12.5, weight: .semibold, color: TodoPalette.accent)
                        .padding(.horizontal, 2).frame(minHeight: 34)
                }
                .accessibilityLabel(Text("查看全部 \(todo.items.count) 项"))
                .padding(.top, 2)
            }
        }
        .buttonStyle(BoardButtonStyle(press: press))
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: todo.previewItems.map(\.id))
        // 设计稿 `.card`：1pt 描边 + 10pt 内边距，内容从 11pt 处起。
        .padding(11).frame(maxWidth: .infinity, alignment: .topLeading)
        .background {
            // A Button (not a tap gesture) so the whole card surface reports
            // the finger lift even after the long press recognises.
            Button { press.tap { model.path.append(todo.id) } } label: {
                RoundedRectangle(cornerRadius: 14).fill(press.highlighted ? TodoPalette.subtle : surface)
                    .contentShape(Rectangle())
            }.buttonStyle(BoardButtonStyle(press: press)).accessibilityHidden(true)
        }
        .overlay {
            // 本人创建的清单用金色描边区分（设计稿 `.card.mine`）；颜色之外还有创建者行的「我」。
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(strokeColor, lineWidth: press.highlighted ? 2 : 1)
                .allowsHitTesting(false)
        }
        .modifier(BoardActions(model: model, todo: todo, press: press, request: $request, swipe: swipe))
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
    @State private var swipe = SwipeCoordinator()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let todo = model.todo(id) { detail(todo) }
    }

    private func detail(_ todo: Todo) -> some View {
        List {
            // 设计稿：归档横幅在 `.detail-head` 之外、紧贴导航栏；`.detail-head` 自身上内边距 2、下内边距 12、栅格行距 9。
            VStack(alignment: .leading, spacing: 0) {
                if todo.isArchived {
                    // 设计稿：归档横幅是浅底弱化色的 `.banner`——18pt 图标 + 标题/说明 + 金色链接「取消归档」（`.linkbtn`）。
                    HStack(spacing: 9) {
                        PaperIcon(name: .archive, size: 18).foregroundStyle(TodoPalette.muted).frame(width: 18, height: 18)
                        VStack(alignment: .leading, spacing: 1) {
                            PaperText("已归档", size: 13, weight: .semibold, color: TodoPalette.muted, lineHeight: 20.8)
                            PaperText("取消归档后会重新出现在面板", size: 11, color: TodoPalette.muted, lineHeight: 15.4)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        Button { Task { await model.toggleArchive(todo) } } label: {
                            PaperText("取消归档", size: 12.5, weight: .semibold, color: TodoPalette.accent).linkButton()
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("取消归档"))
                        .paperDisabled(model.busy)
                    }
                    .padding(.vertical, 9).padding(.horizontal, 10)
                    .background(TodoPalette.subtle, in: RoundedRectangle(cornerRadius: 10))
                }
                VStack(alignment: .leading, spacing: 9) {
                    if let notice = model.notice {
                        PaperNotice(text: notice)
                            .task(id: notice) {
                                do { try await Task.sleep(for: .seconds(3)) } catch { return }
                                model.dismissNotice(notice)
                            }
                    }
                    PaperText(todo.shared ? "单独共享" : "个人", size: 11.5, color: TodoPalette.muted).hintText()
                    if todo.shared { ScopeSummary(model: model, todo: todo).padding(.top, 3) }
                    CreationTime(createdAt: todo.createdAt)
                    Button {
                        guard !(todo.titleVersion == nil || todo.readOnly || model.busy || model.syncMessage != nil) else { return }
                        Task { await model.editTitle(todo) }
                    } label: {
                        // 设计稿 `.title-action`：20pt/700、行高 23、字距 -.03em（-0.6pt）的标题 + 8pt + 16pt 图标，内容宽，最小高 44。
                        HStack(spacing: 8) {
                            PaperText(todo.title, size: 20, weight: .semibold, color: TodoPalette.ink,
                                      lineHeight: 23, tracking: -0.6, breakAnywhere: true)
                            PaperIcon(name: todo.readOnly ? .lock : .chevronRight, size: 16)
                                .foregroundStyle(TodoPalette.muted)
                        }.frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(todo.title))
                    .accessibilityHint("编辑标题")
                    // 设计稿没有单独的菜单按钮：标题本身就是入口，删除走下面的「删除整张清单」。
                    .contextMenu {
                        Button("编辑标题", systemImage: "pencil") { Task { await model.editTitle(todo) } }
                            .disabled(todo.readOnly || model.syncMessage != nil)
                        if model.canDelete(todo.ownerId) {
                            Button("删除 Todo", systemImage: "trash", role: .destructive) { deletingTodo = true }
                                .disabled(todo.readOnly || model.syncMessage != nil)
                        }
                    }
                    // 设计稿 `.progress`：12.5pt 弱化色文字 + 9pt + 5pt 圆角进度条。
                    HStack(spacing: 9) {
                        PaperText(todo.items.isEmpty ? "暂无事项" : "已完成 " + todo.progress, size: 12.5, color: TodoPalette.muted, lineHeight: 20)
                        if !todo.items.isEmpty {
                            GeometryReader { proxy in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(TodoPalette.line)
                                    Capsule().fill(TodoPalette.done)
                                        .frame(width: proxy.size.width * CGFloat(todo.items.filter(\.done).count) / CGFloat(todo.items.count))
                                }
                            }.frame(height: 5)
                        }
                    }
                    LockBanner(todo: todo)
                    if todo.items.isEmpty {
                        PaperText("暂无事项", size: 15, weight: .semibold, color: TodoPalette.ink, lineHeight: 24, alignment: .center, width: .fill)
                            .padding(.top, 36).padding(.bottom, 12)
                    } else {
                        // 设计稿 `.items`：上距 8，每条事项自带 1pt 底边线。
                        VStack(spacing: 0) {
                            ForEach(todo.displayItems) { item in
                                ItemRow(model: model, todo: todo, item: item, swipe: swipe) { deletingItem = item }
                            }
                        }.padding(.top, 8)
                    }
                    // 设计稿：通栏文字按钮，文字居中（浏览器按钮默认 `text-align: center`）。
                    Button { rebuild = true } label: {
                        PaperText("建错地方了？", size: 12.5, weight: .semibold, color: TodoPalette.accent).linkButton()
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("建错地方了？"))
                    .frame(maxWidth: .infinity)
                    if model.canDelete(todo.ownerId) && !todo.readOnly {
                        Button { deletingTodo = true } label: {
                            PaperText("删除整张清单", size: 12.5, weight: .semibold, color: TodoPalette.danger).linkButton(true)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("删除整张清单"))
                        .frame(maxWidth: .infinity)
                        .paperDisabled(model.busy || model.syncMessage != nil)
                    }
                }
                .padding(.top, 2)
            }
            .padding(.bottom, 12)
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
            .listRowBackground(paper).listRowSeparator(.hidden)
        }
        .fullScreenCover(isPresented: $rebuild, onDismiss: {
            if createAfterRebuild {
                createAfterRebuild = false
                model.sheet = .create
            }
        }) {
            GuidancePage(title: "建错地方了？", close: { rebuild = false }) {
                SheetGroup {
                    PaperText(todo.title, size: 13, color: TodoPalette.muted).sheetGroupTitle()
                    // 设计稿 `.notice`：上下各 6pt 外边距，叠在分组的 8pt 行距上。
                    PaperNotice(text: "请在正确位置手动新建空清单，原件、成员和历史保留在原处。").padding(.vertical, 6)
                    PaperCommitButton(title: "手动新建空清单", disabled: model.busy) {
                        createAfterRebuild = true
                        rebuild = false
                    }
                    PaperText("删除原件对所有成员生效，无法收回别人已看过的内容。", size: 12, color: TodoPalette.muted).sheetHint()
                    if model.canDelete(todo.ownerId) && !todo.readOnly {
                        PaperGhostButton(title: "另行删除原件", disabled: model.busy || model.syncMessage != nil, danger: true) {
                            rebuild = false
                            deletingTodo = true
                        }
                    } else {
                        PaperText("当前不能删除原件。", size: 12, color: TodoPalette.muted).sheetHint()
                    }
                }
            }
        }
        .listStyle(.plain).scrollContentBackground(.hidden).background(paper)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: todo.items)
        .paperNavigation(title: todo.title, restoresPopGesture: true,
                         left: [.textButton("面板", icon: .chevronLeft) { if !model.path.isEmpty { model.path.removeLast() } }],
                         right: [.textButton("成员 · \(todo.members.count)", icon: .users) { model.openMembers(todo.id) }])
        .safeAreaInset(edge: .bottom) {
            // 设计稿 `.detail-foot` + `.ghost`：通栏分隔线 + 8pt 间距 + 整行浅底按钮。
            PaperGhostButton(title: todo.readOnly ? "写一条草稿" : "添加事项", icon: .plus,
                             hint: todo.readOnly ? "当前只读，新增内容先保留为草稿" : "", disabled: model.busy) {
                Task { await model.open(todo, item: nil) }
            }
            .paperDetailFoot()
        }
        .deletionPanel(deletingTodo ? todo.title : nil, item: false, cancel: { deletingTodo = false }) {
            deletingTodo = false
            Task { await model.delete(todo, item: nil) }
        }
        // 设计稿用事项的完整正文做标题（换行在标题里显示为空格）。
        .deletionPanel(deletingItem.map { $0.text.replacingOccurrences(of: "\n", with: " ") }, item: true, cancel: { deletingItem = nil }) {
            if let item = deletingItem {
                deletingItem = nil
                Task { await model.delete(todo, item: item) }
            }
        }
    }

}

/// 详情页的一条事项：勾选列 44pt，事项按钮占满剩余宽度，右侧 14pt 图标；操作记录落在事项列（左边距 44pt）。
private struct ItemRow: View {
    let model: TodoListModel
    let todo: Todo
    let item: TodoItem
    let swipe: SwipeCoordinator
    let delete: () -> Void
    @State private var press = BoardPressState()

    private var canDelete: Bool {
        model.canDelete(item.creatorId) && !todo.readOnly && model.syncMessage == nil && !model.busy
    }

    var body: some View {
        VStack(spacing: 0) {
            // 设计稿：可滑动 / 可删除的区域是整行 `li`；左滑时只有 `.item` 收窄 64pt，
            // 记录区和底边线保持整行宽（右侧被「删除」盖住），所以记录区在露出时用负的尾内边距把宽度补回来。
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    Button {
                        guard !(todo.readOnly || model.busy || model.syncMessage != nil) else { return }
                        // 左滑已露出「删除」时，点行内容只收起，不触发动作。
                        press.tap { Task { await model.toggle(todo, item) } }
                    } label: {
                        CheckMark(done: item.done).frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel((item.done ? "取消完成 " : "完成 ") + item.title)
                    // 设计稿 `.check:disabled { opacity: .6 }`：别人锁住时勾选框变淡。
                    .opacity(todo.readOnly ? 0.6 : 1)
                    // 设计稿 `.item`：上下内边距 6、最小高 44；文字块与 14pt 图标之间 6pt。
                    HStack(spacing: 6) {
                        Button {
                            press.tap { Task { await model.open(todo, item: item) } }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                // 设计稿 `.item-text strong`：14.5pt/660，行高 1.3（18.85），anywhere，不限行数。
                                PaperText(item.title, size: 14.5, weight: .semibold,
                                          color: item.done ? TodoPalette.muted : TodoPalette.ink,
                                          lineHeight: 18.85, breakAnywhere: true,
                                          strikethrough: item.done)
                                if !item.summary.isEmpty {
                                    // 设计稿 `.item-text .small`：12.5pt/1.55，正常换行（没有 nowrap / ellipsis），`.phone` 上 anywhere。
                                    PaperText(item.summary, size: 12.5, color: TodoPalette.muted, lineHeight: 19.375,
                                              breakAnywhere: true)
                                }
                            }
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                        }
                        .disabled(model.busy).accessibilityIdentifier("todo.item." + item.title)
                        PaperIcon(name: todo.readOnly ? .lock : .chevronRight, size: 14)
                            .foregroundStyle(TodoPalette.muted).accessibilityHidden(true)
                    }
                }
                .buttonStyle(BoardButtonStyle(press: press))
                .contextMenu {
                    if canDelete {
                        Button("删除事项", systemImage: "trash", role: .destructive) { delete() }
                    }
                }
                VStack(spacing: 0) {
                    ItemRecords(model: model, todo: todo, item: item)
                    // 设计稿：每条事项自带 1px 底边线（#E9E3D7），宽度与内容区一致。
                    Rectangle().fill(TodoPalette.line).frame(height: 1)
                }
                .padding(.trailing, press.revealed ? -SwipeReveal.width : 0)
            }
            .modifier(SwipeReveal(id: item.id, enabled: canDelete, coordinator: swipe, press: press, narrows: true, action: delete))
        }
    }
}

/// 设计稿 `.banner`：金色浅底，18pt 图标 + 标题/说明 + 贴在右上角的「只读」标签。
private struct LockBanner: View {
    let todo: Todo
    var reading = false
    var body: some View {
        if let lock = todo.lock {
            // 图标在整行里垂直居中（设计稿 `align-items: center`），标签贴顶（`align-self: flex-start`）。
            // 图标用叠层画在文字块左侧预留的 27pt（18 + 9）里：叠层跟着文字块的高度居中，又不参与高度分配。
            // 不能用 `maxHeight: .infinity`：列表行按固定高度再排一遍时，它会把后面的事项行挤到 44pt。
            HStack(alignment: .top, spacing: 9) {
                VStack(alignment: .leading, spacing: 1) {
                    PaperText(lock.mine ? "你正在编辑" : lock.name + "正在编辑", size: 13, weight: .semibold,
                              color: TodoPalette.accent, lineHeight: 20.8)
                    PaperText(lock.mine ? "保存或取消后解锁" : (reading ? "当前只读，锁释放后可编辑" : "保存或取消后，你可以修改事项"),
                              size: 11, color: TodoPalette.accent, lineHeight: 15.4)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 27)
                .overlay(alignment: .leading) {
                    PaperIcon(name: lock.mine ? .pencil : .lock, size: 18)
                        .foregroundStyle(TodoPalette.accent)
                        .frame(width: 18, height: 18)
                }
                if !lock.mine { PaperStatusTag(text: "只读", fill: TodoPalette.paper) }
            }
            .padding(.vertical, 9).padding(.horizontal, 10)
            .background(TodoPalette.collaboration, in: RoundedRectangle(cornerRadius: 10))
        }
    }
}

private struct LoginScreen: View {
    @Bindable var model: TodoListModel
    @State private var username = ""
    @State private var password = ""
    @State private var register = false
    /// 三个输入框的焦点（`PaperTextField` 用 `isFocused:` 双向绑定）。
    @State private var focus: Field?

    private enum Field: Hashable { case username, password, endpoint }

    private func focusBinding(_ field: Field) -> Binding<Bool> {
        Binding(get: { focus == field }, set: { focus = $0 ? field : nil })
    }

    private var passwordLabel: String { register ? "密码（至少 6 个字符）" : "密码" }

    /// 设计稿的必填校验由浏览器原生完成，按钮本身不因表单为空而变淡；这里改成点击时校验并给出提示。
    private func submit() {
        guard !model.busy else { return }
        if username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            model.error = "请填写用户名"
            focus = .username
            return
        }
        if password.isEmpty {
            model.error = "请填写密码"
            focus = .password
            return
        }
        if register, password.count < 6 || password.count > 128 {
            model.error = "密码需为 6 到 128 个字符"
            focus = .password
            return
        }
        if username.count > 40 {
            model.error = "用户名最多 40 个字符"
            focus = .username
            return
        }
        if model.endpoint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            model.error = "请填写服务地址"
            focus = .endpoint
            return
        }
        model.error = nil
        Task { await model.signIn(username, password: password, register: register) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // 设计稿 `.title-row`：上 8 下 12；`.h1`：27pt/770，行高 1.15，字距 -.03em。
                PaperText("相互记", size: 27, weight: .semibold, color: TodoPalette.ink, lineHeight: 31.05, tracking: -0.81)
                    .padding(.top, 8).padding(.bottom, 12)
                // 设计稿 `.segment`：内边距 3、项间距 2，每项最小高 44；选中项浅底 + 墨色字。
                HStack(spacing: 2) {
                    ForEach([false, true], id: \.self) { mode in
                        Button { register = mode } label: {
                            PaperText(mode ? "注册" : "登录", size: 12, weight: .semibold,
                                      color: register == mode ? TodoPalette.ink : TodoPalette.muted,
                                      alignment: .center, width: .fill)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(register == mode ? surface : Color.clear, in: RoundedRectangle(cornerRadius: 9))
                                // 未选中项的底色是透明的，不加 contentShape 整个 44pt 高都点不到（筛选页签也是这么写的）。
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(register == mode ? .isSelected : [])
                        .accessibilityLabel(Text(mode ? "注册" : "登录"))
                    }
                }
                .padding(3)
                .background(TodoPalette.subtle, in: RoundedRectangle(cornerRadius: 12))
                // 设计稿 `.group`（第一个没有顶线）：上 12 下 4，行距 8。
                VStack(alignment: .leading, spacing: 8) {
                    PaperText("账户", size: 11.5, color: TodoPalette.muted).groupTitle()
                    field("用户名") {
                        PaperTextField(text: $username, label: "用户名", textContentType: .username,
                                       autocapitalization: .never, autocorrectionDisabled: true, isFocused: focusBinding(.username))
                    }
                    field(passwordLabel) {
                        PaperTextField(text: $password, label: passwordLabel, isSecure: true,
                                       textContentType: register ? .newPassword : .password, isFocused: focusBinding(.password))
                    }
                }
                .padding(.top, 12).padding(.bottom, 4)
                VStack(alignment: .leading, spacing: 8) {
                    PaperText("同步服务", size: 11.5, color: TodoPalette.muted).groupTitle()
                    field("服务地址") {
                        PaperTextField(text: $model.endpoint, label: "服务地址", keyboardType: .URL,
                                       autocapitalization: .never, autocorrectionDisabled: true, isFocused: focusBinding(.endpoint))
                    }
                }
                // 顶线占 1pt：内边距从线下起算（设计稿标题在 302 + 1 + 12 = 315）。
                .padding(.top, 13).padding(.bottom, 4)
                .overlay(alignment: .top) { Rectangle().fill(TodoPalette.line).frame(height: 1) }
                // 设计稿：连接失败的提示是表单里的 `.banner`，在主按钮上方。
                if let error = model.error {
                    PaperBanner(message: error).padding(.top, 8)
                }
                // 设计稿 `.primary`（手机端）：最小高 44、上距 8、金色底、13pt/680 纸色字。
                Button(action: submit) {
                    let title = model.busy ? "正在连接…" : (register ? "注册并进入面板" : "登录")
                    PaperText(title, size: 13, weight: .semibold, color: paper, alignment: .center, width: .fill)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(model.busy ? TodoPalette.disabledIcon : ochre, in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(model.busy ? "正在连接…" : (register ? "注册并进入面板" : "登录")))
                // 设计稿的禁用态是整组 0.55 透明度：底色变成 0.55×金 + 0.45×纸色（= disabledIcon），文字仍是纸色。
                // SwiftUI 的 opacity 逐层叠，直接用会把文字也压暗，所以换成预混好的底色。
                .allowsHitTesting(!model.busy)
                .accessibilityValue(Text(model.busy ? "已停用" : ""))
                .accessibilityIdentifier("login.submit")
                .padding(.top, 8)
            }
            .padding(.top, 16).padding(.horizontal, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(paper).foregroundStyle(TodoPalette.ink)
    }

    /// 设计稿 `.field`：12pt/680 弱化色标签 + 6pt + 输入框。
    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            PaperText(label, size: 12, weight: .semibold, color: TodoPalette.muted, lineHeight: 19.2)
            content()
        }
    }
}

private struct TodoInput: View {
    let model: TodoListModel
    @State private var value = ""
    @State private var selected: [Member] = []
    var startShared = false
    @State private var presentedInitialPicker = false
    @State private var choosing = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // 设计稿的 `.sheet .group`：第一个分组没有顶线，分组之间 8pt。
                SheetGroup {
                    // 这里设计稿是 `<label class="field">清单标题<input></label>`：文字是 label 自己的文本节点，
                    // 命中的是 `.sheet .field { font-size: 13px }`，所以是 13pt 正文色、20.8pt 行框（不是 `.field label` 的 12pt/680 弱化色）。
                    VStack(alignment: .leading, spacing: 6) {
                        PaperText("清单标题", size: 13, color: TodoPalette.ink, lineHeight: 20.8)
                        // 设计稿的占位文字是 #757575（浏览器默认占位色），不是系统的浅灰。
                        PaperTextField(text: $value, placeholder: "例如，周末采购", autocorrectionDisabled: true)
                    }
                }
                .padding(.bottom, 8)
                // 设计稿 `d.warning ? note(d.warning, "alert")`：保存被拒时在两个分组之间给出原因
                // （8pt 与 6pt 外边距折叠成 8pt，下方留 6pt）。
                if let error = model.error {
                    PaperNotice(text: error, alert: true).padding(.bottom, 6)
                }
                SheetGroup(topLine: true) {
                    PaperText("共享范围", size: 13, color: TodoPalette.muted).sheetGroupTitle()
                    ScopeHead(shared: !selected.isEmpty)
                    if !selected.isEmpty {
                        PaperNotice(text: "将邀请 " + selected.map(\.readableName).joined(separator: "、") + "。" + irreversibleCopy)
                            .padding(.vertical, 6)
                    }
                    // 设计稿的 `.actions`：次要按钮按内容宽（12pt 内边距 + 1pt 描边），间距 8。
                    HStack(spacing: 8) {
                        Button { choosing = true } label: {
                            PaperText("更改范围", size: 12.5, weight: .semibold, color: TodoPalette.ink).miniBox(fillsWidth: false)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("更改范围"))
                        if !selected.isEmpty {
                            Button { choosing = true } label: {
                                PaperText("更改人选", size: 12.5, weight: .semibold, color: TodoPalette.ink).miniBox(fillsWidth: false)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("更改人选"))
                        }
                    }
                }
            }
            .padding(.top, 6).padding(.horizontal, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(paper)
        .navigationDestination(isPresented: $choosing) { RecentCollaboratorPicker(model: model, selected: $selected) }
        .paperNavigation(title: "新建清单",
                         left: [.textButton("取消", icon: .chevronLeft, disabled: model.busy) { model.error = nil; model.sheet = nil }])
        .safeAreaInset(edge: .bottom) {
            let disabled = value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.busy
            PaperCommitButton(title: selected.isEmpty ? "保存为个人清单" : "保存并发出邀请", disabled: disabled) {
                Task { await model.create(value, invitees: selected) }
            }
            .paperDetailFoot()
        }
        .onAppear {
            if startShared && !presentedInitialPicker {
                presentedInitialPicker = true
                choosing = true
            }
        }
    }
}

private struct MembersScreen: View {
    let model: TodoListModel
    let id: String
    @State private var removing: Member?
    @State private var username = ""
    /// 点「发送邀请」时用户名为空：给出提示（按钮本身始终是可用态）。
    @State private var missingName = false
    /// 设计稿 `.actions` 的快捷按钮：静默读取最近协作人，读取失败时只是没有快捷按钮。
    @State private var recent: [Member] = []

    /// 设计稿的 `.group` 自带 1pt 顶线（顶线占 1pt，内边距从线下起算）；`<form class="group">`（定向邀请）是同级的第一个
    /// form，命中 `:first-of-type`，所以它上面没有线。
    private func group<Content: View>(_ title: String, topLine: Bool = true, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            PaperText(title, size: 11.5, color: TodoPalette.muted, breakAnywhere: true).groupTitle()
            content()
        }
        .padding(.top, topLine ? 13 : 12).padding(.bottom, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { if topLine { Rectangle().fill(TodoPalette.line).frame(height: 1) } }
    }

    private func memberRow(_ member: Member, in todo: Todo) -> some View {
        HStack(spacing: 9) {
            MemberAvatar(model: model, member: member, size: 26)
            NavigationLink {
                MemberProfileScreen(model: model, member: member)
            } label: {
                // 设计稿 `.member-profile-link`：铺满剩余宽度、12.5pt/620 金色、文字左对齐（短名字也不居中）。
                PaperText(member.readableName, size: 12.5, weight: .semibold, color: TodoPalette.accent,
                          breakAnywhere: true, width: .fill)
                    .linkRow()
            }
            // 设计稿 `.member .role`：11.5pt 弱化色；`.linkbtn` 最小 44×44。
            PaperText(member.id == todo.ownerId ? "创建者" : "成员", size: 11.5, color: TodoPalette.muted, lineHeight: 18.4)
            if todo.ownerId == model.account?.id, member.id != todo.ownerId {
                Button { removing = member } label: {
                    PaperText("移除", size: 12.5, weight: .semibold, color: TodoPalette.danger).linkButton(true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("移除"))
            }
        }.frame(minHeight: 44)
    }

    private func inviteRow(_ entry: SentInvitation, status: InvitationStatus, in todo: Todo) -> some View {
        // 设计稿里行内按钮只给清单创建者：待接受是「撤回」，其余（已拒绝 / 已过期）都是「再次邀请」。
        let owner = todo.ownerId == model.account?.id
        return HStack(spacing: 9) {
            MemberAvatar(model: model, member: entry.invitee, size: 26)
            // 设计稿 `.member .grow`：14pt、单行省略、占满剩余宽度。
            PaperText(entry.invitee.readableName, size: 14, color: TodoPalette.ink, wraps: false, truncates: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if owner {
                if status == .pending {
                    Button { Task { await model.withdraw(entry, from: id) } } label: {
                        PaperText("撤回", size: 12.5, weight: .semibold, color: TodoPalette.danger).linkButton(true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("撤回"))
                    .paperDisabled(model.busy)
                } else {
                    Button { Task { await model.sendInvitation(to: entry.invitee.id, for: todo) } } label: {
                        PaperText("再次邀请", size: 12.5, weight: .semibold, color: TodoPalette.accent).linkButton()
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("再次邀请"))
                    .paperDisabled(model.busy || todo.members.count >= 50)
                }
            }
        }.frame(minHeight: 44)
    }

    var body: some View {
        ScrollView {
            if let todo = model.todo(id) {
                VStack(alignment: .leading, spacing: 0) {
                    PaperNotice(text: todo.shared
                        ? "只共享这张清单。关系和其他清单不受影响。"
                        : irreversibleCopy)
                        .padding(.vertical, 6)
                    group("成员") {
                        ForEach(todo.members) { member in
                            memberRow(member, in: todo)
                        }
                    }
                    if todo.ownerId == model.account?.id {
                        let full = todo.members.count >= 50
                        group("定向邀请", topLine: false) {
                            // 设计稿 `.field`：12pt/680 弱化色标签（19.2pt 行框）+ 6pt + `.input`。
                            VStack(alignment: .leading, spacing: 6) {
                                PaperText("用户名", size: 12, weight: .semibold, color: TodoPalette.muted, lineHeight: 19.2)
                                // 设计稿的输入框没有占位文字。
                                PaperTextField(text: $username, label: "用户名",
                                               autocapitalization: .never, autocorrectionDisabled: true)
                                    .disabled(model.busy || full)
                                    .onChange(of: username) { _, _ in missingName = false }
                            }
                            if missingName {
                                PaperText("请填写用户名", size: 15, color: TodoPalette.danger, lineHeight: 24)
                            }
                            // 设计稿 `.actions`：最近协作人快捷填入用户名（不含已是成员的人和自己）；
                            // 为空时输入框和「发送邀请」之间仍留 8 + 8pt。
                            WrappingRow(spacing: 8) {
                                ForEach(recent.filter { person in
                                    person.id != model.account?.id && !todo.members.contains { $0.id == person.id }
                                }) { person in
                                    Button { username = person.readableName } label: {
                                        PaperText(person.readableName, size: 12.5, weight: .semibold, color: TodoPalette.ink)
                                            .miniBox(fillsWidth: false)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(Text(person.readableName))
                                    .paperDisabled(model.busy || full)
                                }
                            }
                            // 设计稿里这个按钮没有禁用态：用户名为空时也在点击动作里拦下并提示。
                            Button {
                                let account = username.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !account.isEmpty else { missingName = true; return }
                                missingName = false
                                Task {
                                    await model.sendInvitation(to: account, byUsername: true, for: todo)
                                    if model.error == nil { username = "" }
                                }
                            } label: {
                                PaperText("发送邀请", size: 12.5, weight: .semibold, color: TodoPalette.ink).miniBox()
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("发送邀请"))
                            .paperDisabled(model.busy || full)
                            if full { PaperText("成员已满", size: 11.5, color: TodoPalette.muted).hintText() }
                        }
                    }
                    // 设计稿：待接受 / 已拒绝的邀请分组对所有成员显示（行内按钮只给创建者）。
                    ForEach(InvitationStatus.allCases, id: \.self) { status in
                        let entries = todo.invites.filter { $0.currentStatus == status }
                        if !entries.isEmpty {
                            group(status.label) {
                                ForEach(entries) { entry in
                                    inviteRow(entry, status: status, in: todo)
                                }
                            }
                        }
                    }
                    if todo.ownerId == model.account?.id {
                        group("链接邀请") {
                            if let code = model.invitation {
                                InviteBadge(code: code).equatable()
                                // 设计稿 `.share-row`：两列等宽的次要按钮（14pt 线性图标 + 5pt + 文字）。
                                HStack(spacing: 8) {
                                    ShareLink(item: "在相互记的「用邀请码加入」中输入 " + code) {
                                        HStack(spacing: 5) {
                                            PaperIcon(name: .share, size: 14)
                                            PaperText("分享邀请码", size: 12.5, weight: .semibold, color: TodoPalette.ink)
                                        }.miniBox()
                                    }
                                    .accessibilityLabel(Text("分享邀请码"))
                                    Button { UIPasteboard.general.string = code } label: {
                                        HStack(spacing: 5) {
                                            PaperIcon(name: .copy, size: 14)
                                            PaperText("复制邀请码", size: 12.5, weight: .semibold, color: TodoPalette.ink)
                                        }.miniBox()
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(Text("复制邀请码"))
                                }
                            }
                            PaperText("邀请码可使用一次，24 小时内有效。对方在「用邀请码加入」中手输或扫码，核对后点「仅加入这张清单」。",
                                      size: 11.5, color: TodoPalette.muted).hintText()
                            // 设计稿：通栏文字按钮，文字居中（浏览器按钮默认 `text-align: center`）。
                            Button { Task { await model.generateCode(id) } } label: {
                                PaperText(model.invitation == nil ? "生成邀请码" : "生成新的邀请码",
                                          size: 12.5, weight: .semibold, color: TodoPalette.accent).linkButton()
                            }
                            .accessibilityLabel(Text(model.invitation == nil ? "生成邀请码" : "生成新的邀请码"))
                            .frame(maxWidth: .infinity)
                            .buttonStyle(.plain).paperDisabled(model.busy || todo.members.count >= 50)
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
        .background(paper)
        .paperNavigation(title: "清单成员", right: [.textButton("完成", disabled: model.busy) { model.sheet = nil }])
        .task(id: id) { recent = (try? await model.recentCollaborators()) ?? [] }
        .confirmationDialog("移除协作成员？", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { member in
            Button("移除 " + member.name, role: .destructive) { Task { await model.remove(member.id, from: id) } }
        }
    }
}

/// 设计稿 `.phone .actions { flex-wrap: wrap; gap: 8px }`：放不下时换行，行距与列距都是 8。
private struct WrappingRow: Layout {
    var spacing: CGFloat = 8

    private func rows(width: CGFloat, subviews: Subviews) -> [[(index: Int, size: CGSize)]] {
        var result: [[(index: Int, size: CGSize)]] = [[]]
        var x: CGFloat = 0
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width + 0.5 {
                result.append([])
                x = 0
            }
            if x > 0 { x += spacing }
            x += size.width
            result[result.count - 1].append((index, size))
        }
        return result
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(width: proposal.width ?? .greatestFiniteMagnitude, subviews: subviews)
        var height: CGFloat = 0
        var used: CGFloat = 0
        for (index, row) in rows.enumerated() {
            let rowHeight: CGFloat = row.map(\.size.height).max() ?? 0
            var rowWidth: CGFloat = 0
            for (position, entry) in row.enumerated() {
                if position > 0 { rowWidth += spacing }
                rowWidth += entry.size.width
            }
            if index > 0 { height += spacing }
            height += rowHeight
            used = max(used, rowWidth)
        }
        return CGSize(width: proposal.width ?? used, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(width: bounds.width, subviews: subviews) {
            let height = row.map(\.size.height).max() ?? 0
            var x = bounds.minX
            for (index, size) in row {
                subviews[index].place(at: CGPoint(x: x, y: y + (height - size.height) / 2), anchor: .topLeading,
                                      proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += height + spacing
        }
    }
}

private struct InviteBadge: View, Equatable {
    let code: String

    var body: some View {
        // 设计稿 `.qr-wrap`：居中、间距 6、上下内边距 6/2；二维码 168×168（白底、内边距 10、圆角 12、淡阴影）；
        // 说明 10.5pt 弱化色；邀请码 17pt/720、字距 .08em。
        VStack(spacing: 6) {
            if let image = InviteQRCode.image(for: code) {
                // 生成的图是「模块数 + 8」个 8px 像素（四周各留 4 模块静区），148pt 正好每模块 4pt。
                Image(decorative: image, scale: 1).interpolation(.none).resizable()
                    .scaledToFit().frame(width: 148, height: 148)
                    .padding(10)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 12))
                    .shadow(color: Color.black.opacity(0.086), radius: 3, x: 0, y: 1)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text("协作邀请二维码"))
            } else {
                PaperText("可使用下方邀请码加入", size: 10.5, color: TodoPalette.muted, lineHeight: 16.8)
            }
            PaperText("邀请二维码示意图", size: 10.5, color: TodoPalette.muted, lineHeight: 16.8)
            PaperText(code, size: 17, weight: .semibold, color: TodoPalette.ink, lineHeight: 27.2, tracking: 1.36,
                      alignment: .center, width: .fill)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 6).padding(.bottom, 2)
    }
}

/// 设计稿 `textarea.writing`：整页宽、内边距 14/16/6、16.5pt、行高 26.40625（1.6 量化到 1/64 pt）。
/// SwiftUI 的 TextEditor 自带约 5pt 左内边距、且行高压不到设计值，这里直接用 UITextView 把几何定死。
///
/// 首行基线在视图顶下 32pt（设计稿 14pt 内边距 + floor(asc) = 18）。TextKit 把行高多出来的部分全放在基线之上
/// （16.5pt PingFang SC 实测：基线 = 行片段顶 + 行高 − 6），所以 `textContainerInset.top` 要按这个偏移反推；
/// 视图原点是小数时再按绝对坐标吸附到整数 pt（与 PaperText / PaperTextField 同一规则）。
private final class WritingTextViewBox: UITextView {
    static let baselineFromTop: CGFloat = 32
    static let baselineInFragment: CGFloat = 26.40625 - 6

    override func layoutSubviews() {
        super.layoutSubviews()
        guard window != nil else { return }
        let originY = convert(CGPoint.zero, to: nil).y
        let baseline = (originY + Self.baselineFromTop).rounded(.toNearestOrAwayFromZero) - originY
        let inset = baseline - Self.baselineInFragment
        if abs(textContainerInset.top - inset) > 0.0001 { textContainerInset.top = inset }
    }
}

private struct WritingTextView: UIViewRepresentable {
    @Binding var text: String
    var focus: Binding<Bool>
    var editable: Bool

    private static let font = PaperFont.uiFont(size: 16.5)
    private static let paragraph: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = 26.40625
        style.maximumLineHeight = 26.40625
        return style
    }()
    private static var attributes: [NSAttributedString.Key: Any] {
        [.font: font, .foregroundColor: TodoPalette.uiInk, .paragraphStyle: paragraph]
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: WritingTextView
        var style: UIUserInterfaceStyle?
        init(_ parent: WritingTextView) { self.parent = parent }
        func textViewDidChange(_ textView: UITextView) { parent.text = textView.text }
        func textViewDidBeginEditing(_ textView: UITextView) { parent.focus.wrappedValue = true }
        func textViewDidEndEditing(_ textView: UITextView) { parent.focus.wrappedValue = false }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WritingTextViewBox {
        let view = WritingTextViewBox()
        view.backgroundColor = .clear
        view.textContainerInset = UIEdgeInsets(top: WritingTextViewBox.baselineFromTop - WritingTextViewBox.baselineInFragment,
                                               left: 16, bottom: 6, right: 16)
        view.textContainer.lineFragmentPadding = 0
        view.font = Self.font
        view.textColor = TodoPalette.uiInk
        view.tintColor = TodoPalette.uiAccent
        view.typingAttributes = Self.attributes
        view.adjustsFontForContentSizeCategory = false
        view.delegate = context.coordinator
        view.accessibilityLabel = "事项正文"
        view.attributedText = NSAttributedString(string: text, attributes: Self.attributes)
        view.isEditable = editable
        return view
    }

    func updateUIView(_ view: WritingTextViewBox, context: Context) {
        context.coordinator.parent = self
        let style = view.traitCollection.userInterfaceStyle
        if context.coordinator.style != style {
            // 深浅色切换：动态颜色要重新解析一遍。
            context.coordinator.style = style
            view.attributedText = NSAttributedString(string: view.text, attributes: Self.attributes)
        } else if view.text != text {
            let location = min(view.selectedRange.location, text.utf16.count)
            view.attributedText = NSAttributedString(string: text, attributes: Self.attributes)
            view.selectedRange = NSRange(location: location, length: 0)
        }
        view.typingAttributes = Self.attributes
        view.isEditable = editable
        // 焦点跟着 `focus` 绑定走：进入编辑页自动聚焦，退出或失焦时收起键盘。
        if focus.wrappedValue != view.isFirstResponder {
            DispatchQueue.main.async {
                let wanted = focus.wrappedValue
                if wanted, !view.isFirstResponder, view.isEditable { view.becomeFirstResponder() }
                else if !wanted, view.isFirstResponder { view.resignFirstResponder() }
            }
        }
    }

    /// 铺满父视图给的范围（设计稿 `flex: 1`），不让 UITextView 按内容收缩。
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: WritingTextViewBox, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? uiView.contentSize.width, height: proposal.height ?? uiView.contentSize.height)
    }
}

private struct EditorScreen: View {
    @Bindable var model: TodoListModel
    /// 标题框和正文框共用的焦点（`PaperTextField` / `WritingTextView` 用 `isFocused:` 双向绑定）。
    @State private var focused = false
    @State private var confirmExit = false
    @State private var revising = false
    /// 设计稿 `.group`：1pt 顶线 + 上 12 下 4 内边距 + 8pt 行距；正文是 `.read-text`（16pt/1.65，pre-wrap，anywhere，上下 14）。
    private func conflictGroup(title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            PaperText(title, size: 11.5, color: TodoPalette.muted, breakAnywhere: true).groupTitle()
            PaperText(text, size: 16, color: TodoPalette.ink, lineHeight: 26.4,
                      breakAnywhere: true, newlines: .preserve, width: .fill)
                .selectable()
                .padding(.vertical, 14)
        }
        // 顶线占 1pt：内边距从线下起算。
        .padding(.top, 13).padding(.bottom, 4)
        .overlay(alignment: .top) { Rectangle().fill(TodoPalette.line).frame(height: 1) }
    }

    var body: some View {
        Group {
            if let entry = model.draft, let latest = model.conflict, !revising {
                // 设计稿 conflictView()：提示条 + 两个 `.group`（最新 / 本地草稿）+ 靠右的 `.form-actions`。
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        PaperBanner(message: "重新获得编辑锁后发现内容已变更，请确认要保留哪一版。")
                        conflictGroup(title: entry.isTitle ? "最新标题" : "最新正文", text: latest.text)
                        conflictGroup(title: "本地草稿", text: entry.text)
                        // 设计稿 `.form-actions`：靠右排列，间距 8，上内边距 6。
                        HStack(spacing: 8) {
                            // 设计稿的 textButton()：文字按钮（13pt/650，金色，最小 44×44，左右 6）。
                            Button { Task { await model.leave(keepingDraft: false) } } label: {
                                PaperText("保留最新版", size: 13, weight: .semibold, color: TodoPalette.accent)
                                    .padding(.horizontal, 6).frame(minHeight: 44).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("保留最新版"))
                            .paperDisabled(model.busy)
                            // 设计稿 `.primary`（手机端）：最小高 44、左右 16、金色底、13pt/680 纸色字。
                            Button { Task { model.acceptMerge(); await model.save() } } label: {
                                PaperText("保存我的草稿", size: 13, weight: .semibold, color: paper)
                                    .padding(.horizontal, 16).frame(minHeight: 44)
                                    .background(ochre, in: RoundedRectangle(cornerRadius: 10))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("保存我的草稿"))
                            .paperDisabled(model.busy || entry.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.top, 6)
                    }
                    .padding(.horizontal, 16).padding(.bottom, 12)
                }
                .background(paper)
                .paperNavigation(title: entry.isTitle ? "标题冲突" : "正文冲突",
                                 left: [.textButton("返回编辑", disabled: model.busy) { revising = true }])
            } else if let entry = model.draft, let todo = model.todo(entry.todoId) {
                VStack(alignment: .leading, spacing: 0) {
                    // 设计稿 `.context`：左右外边距 16、上下内边距 9、底部 1pt 分隔线（整行高 40，线算在内）；
                    // 图标 14pt + 5pt + 12pt 弱化色标题，右侧是标签。
                    HStack(spacing: 8) {
                        HStack(spacing: 5) {
                            PaperIcon(name: .checklist, size: 14).foregroundStyle(TodoPalette.muted)
                            PaperText(todo.title, size: 12, color: TodoPalette.muted, lineHeight: 19.2, breakAnywhere: true)
                        }
                        Spacer(minLength: 8)
                        PaperStatusTag(text: model.lease != nil ? "已锁定 Todo" : (entry.itemId == nil && !todo.readOnly ? "新增事项" : "本地草稿"))
                    }
                    .padding(.horizontal, 16)
                    .frame(height: 39)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(TodoPalette.line).frame(height: 1).padding(.horizontal, 16)
                    }
                    // 设计稿 `.editor-alert`：分隔线下 8pt 的横幅。
                    if entry.submitted {
                        PaperBanner(message: "正在确认上次提交，点「完成」重试。").padding(.top, 8).padding(.horizontal, 16)
                    } else if let lock = todo.lock, !lock.mine, !entry.text.isEmpty {
                        PaperBanner(message: "草稿已保留。等 " + lock.name + " 结束编辑后，再点「完成」。")
                            .padding(.top, 8).padding(.horizontal, 16)
                    }
                    if entry.isTitle {
                        // 设计稿 `.field`：紧贴分隔线，12pt/680 弱化色标签（19.2pt 行框）+ 6pt + `.input`。
                        VStack(alignment: .leading, spacing: 6) {
                            PaperText("Todo 标题", size: 12, weight: .semibold, color: TodoPalette.muted, lineHeight: 19.2)
                            PaperTextField(text: Binding(get: { model.draft?.text ?? "" }, set: { value in
                                if value.unicodeScalars.count <= 120 { model.changeText(value) }
                            }), placeholder: "Todo 标题", label: "Todo 标题",
                            isFocused: Binding(get: { focused }, set: { focused = $0 }))
                            .disabled(model.busy || entry.submitted)
                        }
                        .padding(.horizontal, 16)
                        Spacer(minLength: 0)
                    } else {
                        ZStack(alignment: .topLeading) {
                            if entry.text.isEmpty {
                                PaperText("写下你要做的事…", size: 16.5, color: TodoPalette.muted, lineHeight: 26.4)
                                    .padding(.top, 14).padding(.leading, 16).allowsHitTesting(false)
                            }
                            WritingTextView(text: Binding(get: { model.draft?.text ?? "" }, set: model.changeText),
                                            focus: Binding(get: { focused }, set: { focused = $0 }), editable: !(model.busy || entry.submitted))
                        }
                        .frame(maxWidth: .infinity, minHeight: 150, maxHeight: .infinity, alignment: .topLeading)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(paper)
                .paperNavigation(title: entry.isTitle ? "编辑标题" : (entry.itemId == nil ? "添加事项" : "编辑事项"),
                                 left: [.textButton("取消", disabled: model.busy) {
                                    let savedText = entry.isTitle ? todo.title : (todo.items.first(where: { $0.id == entry.itemId })?.text ?? "")
                                    if entry.submitted || entry.text == savedText {
                                        Task { await model.leave(keepingDraft: entry.submitted) }
                                    } else { confirmExit = true }
                                 }],
                                 right: [.textButton("完成", disabled: model.busy || entry.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                                    if model.conflict != nil { revising = false }
                                    else { Task { await model.save() } }
                                 }])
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
                VStack(alignment: .leading, spacing: 0) {
                    LockBanner(todo: todo, reading: true)
                    // 设计稿 `.read-text`：上下内边距 14；标题 20pt/700、行高 28；与备注间距 6；备注 16pt/1.65，都是正文墨色。
                    PaperText(item.title, size: 20, weight: .semibold, color: TodoPalette.ink, lineHeight: 28,
                              breakAnywhere: true, newlines: .preserve, width: .fill)
                        .selectable()
                        .padding(.top, 14)
                    if let tail = item.text.split(separator: "\n", maxSplits: 1).dropFirst().first {
                        PaperText(String(tail), size: 16, color: TodoPalette.ink, lineHeight: 26.4,
                                  breakAnywhere: true, newlines: .preserve, width: .fill)
                            .selectable()
                            .padding(.top, 6).padding(.bottom, 14)
                    }
                }
                .padding(.top, 4).padding(.horizontal, 16)
            }
            .background(paper)
            .paperNavigation(title: "事项详情",
                             left: [.textButton("返回", icon: .chevronLeft) { model.sheet = nil }],
                             right: todo.readOnly ? [] : [.textButton("编辑", disabled: model.busy) {
                                Task { await model.open(todo, item: item) }
                             }])
        }
    }
}
