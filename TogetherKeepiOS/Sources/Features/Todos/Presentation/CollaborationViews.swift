import SwiftUI
import UIKit

// v1.3: overlapping collaborator avatars each get a 2px "paper" ring that
// matches the card/list surface so neighbouring faces stay visually separated.
private let avatarRing = TodoPalette.surface

struct MemberAvatar: View {
    let model: TodoListModel
    let member: Member
    @State private var loadedImage: UIImage?
    let size: CGFloat

    private var fallback: some View {
        let palette: [UInt32] = [0x426950, 0x6b526b, 0x3b6476, 0x81583d, 0x765242, 0x476682]
        let hash = member.id.utf8.reduce(UInt32(0)) { $0 &* 31 &+ UInt32($1) }
        let rgb = palette[Int(hash % UInt32(palette.count))]
        let color = Color(red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255,
                          blue: Double(rgb & 255) / 255)
        // 设计稿 `.avatar`：字母字号 = round(尺寸 × 0.48)、字重 700、行高 1，圆形底上居中。
        // iOS 变体的字体栈是 -apple-system, "PingFang SC"：拉丁首字母取 SF Pro Bold，汉字取 PingFang SC Semibold。
        let fontSize = (size * 0.48).rounded()
        let initial = String(member.readableName.prefix(1))
        return Text(initial)
            .font(initial.unicodeScalars.allSatisfy(\.isASCII) ? .system(size: fontSize, weight: .bold) : .paper(fontSize, .semibold))
            .foregroundStyle(.white).frame(width: size, height: size).background(color)
    }

    var body: some View {
        Group {
            if let value = member.avatar, value.hasPrefix("data:"), let separator = value.firstIndex(of: ","),
               let data = Data(base64Encoded: String(value[value.index(after: separator)...])),
               let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else if let loadedImage {
                Image(uiImage: loadedImage).resizable().scaledToFill()
            } else {
                fallback
            }
        }.frame(width: size, height: size).clipShape(Circle()).accessibilityHidden(true)
            .task(id: member.avatarUrl) {
                loadedImage = nil
                guard member.avatarUrl != nil else { return }
                while !Task.isCancelled {
                    let data = try? await model.avatarData(for: member)
                    guard !Task.isCancelled else { return }
                    loadedImage = data.flatMap { UIImage(data: $0) }
                    do { try await Task.sleep(nanoseconds: 300_000_000_000) }
                    catch { return }
                }
            }
    }
}

/// 创建者行：由 [头像] 名字 在 YYYY-MM-DD 创建；创建时间缺失时省略「在 …」。
struct CreatorLine: View {
    let model: TodoListModel
    let todo: Todo
    /// 设计稿：列表行用 17pt 头像，卡片用 14pt。
    var avatarSize: CGFloat = 14
    @Environment(\.timeZone) private var timeZone

    private var name: String { model.creatorName(todo) }
    /// 设计稿 `.creator-line .name`：最宽 74，短名字按内容宽度占位（否则居中会把两侧各撑开一半）。
    private var nameWidth: CGFloat {
        let full = (name as NSString).size(withAttributes: [.font: PaperFont.uiFont(size: 11)]).width
        return min(74, ceil(full))
    }
    private var style: Date.ISO8601FormatStyle {
        Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day()
    }
    private var created: String {
        guard let createdAt = todo.createdAt else { return "创建" }
        return "在 " + Date(timeIntervalSince1970: Double(createdAt) / 1_000).formatted(style) + " 创建"
    }

    var body: some View {
        // 设计稿 `.creator-line`：11pt、行高 17.6、弱化色、各项间距 4，名字最宽 74。
        HStack(spacing: 4) {
            PaperText("由", size: 11, color: TodoPalette.muted, lineHeight: 17.6, wraps: false)
            if let owner = todo.owner {
                MemberAvatar(model: model, member: owner, size: avatarSize)
            }
            // The name is the only part allowed to shrink: a long name must never
            // push the creation date out of a narrow column.
            PaperText(name, size: 11, color: TodoPalette.muted, lineHeight: 17.6, wraps: false, truncates: true)
                .frame(maxWidth: nameWidth, alignment: .leading)
            PaperText(created, size: 11, color: TodoPalette.muted, lineHeight: 17.6)
                .layoutPriority(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityIdentifier("todo.creator." + todo.title)
    }

    private var spoken: String { "由 \(name) \(created)" }
}

/// 协作者头像组：最多 3 个 +「+N」，相邻叠压 5pt，每个带 2 单位纸色描边。
/// 窄列按 3→2→1→0 收起；人数始终由朗读标签承担。
struct CollaboratorStack: View {
    let model: TodoListModel
    let todo: Todo
    let avatarSize: CGFloat

    /// 设计稿：除本人以外的全部成员（创建者不是本人时也显示）。
    private var people: [Member] { todo.members.filter { $0.id != model.account?.id } }
    private var count: String { "共 \(todo.members.count) 人" }

    var body: some View {
        if people.isEmpty {
            EmptyView()
        } else {
            ViewThatFits(in: .horizontal) {
                row(avatars: 3)
                row(avatars: 2)
                row(avatars: 1)
                row(avatars: 0)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("协作成员：" + people.map(\.readableName).joined(separator: "、") + "，" + count)
        }
    }

    private func row(avatars: Int) -> some View {
        let shown = min(avatars, people.count)
        return HStack(spacing: 3) {
            if shown > 0 { stack(Array(people.prefix(shown))) }
            if people.count > shown {
                // 设计稿 `.avatar-extra`：左侧 3pt，10pt，行高 1（10pt），弱化色。
                // 行高按设计稿给 10：头像组的行高仍是头像高度（14 / 17），不会把卡片撑高。
                PaperText("+\(people.count - shown)", size: 10, color: TodoPalette.muted, lineHeight: 10, wraps: false)
            }
        }
        .fixedSize()
    }

    private func stack(_ people: [Member]) -> some View {
        // 设计稿 `.avatars .avatar + .avatar { margin-left: -5px }`。
        let overlap = min(5, avatarSize * 0.3)
        let step = avatarSize - overlap
        return ZStack(alignment: .leading) {
            ForEach(Array(people.enumerated()), id: \.element.id) { index, person in
                MemberAvatar(model: model, member: person, size: avatarSize)
                    // 设计稿 `.avatars .avatar { box-shadow: 0 0 0 2px var(--raised) }`：描边在头像之外，
                    // 头像本身仍是 18pt。背景不参与布局，超出头像的那一圈只是画出去。
                    .background(Circle().fill(avatarRing).frame(width: avatarSize + 4, height: avatarSize + 4))
                    .offset(x: CGFloat(index) * step)
            }
        }
        .frame(width: avatarSize + CGFloat(max(0, people.count - 1)) * step, alignment: .leading)
    }
}

// Press state shared between a board card/row and its BoardActions modifier:
// `highlighted` drives the in-place long-press highlight, `suppressTap` stops
// the underlying buttons from firing their tap action when a long press ends.
// Every interactive area routes its action through `tap`, which doubles as the
// finger-lift signal: a suppressed tap consumes the arm and opens the panel.
@MainActor @Observable
final class BoardPressState {
    /// A recognised press stays armed only until this long after the threshold;
    /// older arms are treated as leftovers of a cancelled touch.
    private static let armExpiry: TimeInterval = 5

    var highlighted = false
    var suppressTap = false
    var armedAt: Date?
    var onSuppressedTap: (() -> Void)?
    /// 左滑已露出「删除」：此时点行内容只收起，不触发动作。
    var revealed = false
    /// 一次横向拖拽从开始到松手后的这一刻；期间和刚结束时不算长按，也不算行点击。
    var swiping = false

    func arm() {
        guard !swiping else { return }
        highlighted = true
        suppressTap = true
        armedAt = .now
    }

    func clear() {
        highlighted = false
        suppressTap = false
    }

    /// 手势结束后的那次点按不触发动作；稍后再放行下一次普通点击。
    func endSwipe() {
        swiping = false
        suppressTap = false
        armedAt = nil
    }

    func tap(_ action: () -> Void) {
        if swiping { return }
        if revealed {
            withAnimation(.easeOut(duration: 0.2)) { revealed = false }
            return
        }
        if suppressTap {
            suppressTap = false
            if let armedAt, Date.now.timeIntervalSince(armedAt) < Self.armExpiry {
                onSuppressedTap?()
                // 设计稿没有长按高亮：面板打开时高亮结束，卡片回到平时的 1pt 描边。
                highlighted = false
            } else {
                // Stale arm from a cancelled touch: heal instead of acting.
                highlighted = false
            }
            return
        }
        action()
    }
}

// Plain-looking button style that also reports touch-down: a new touch heals
// leftovers of a cancelled press before the long press can arm again, so a
// stale arm can never turn a later ordinary tap into a panel presentation.
struct BoardButtonStyle: ButtonStyle {
    let press: BoardPressState

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { _, pressed in
                if pressed { press.clear() }
            }
    }
}

/// 一次长按要打开的操作面板请求：清单 id 与触发它的按压状态。
struct BoardActionRequest {
    let todoId: String
    let press: BoardPressState
}

struct BoardActions: ViewModifier {
    let model: TodoListModel
    let todo: Todo
    let press: BoardPressState
    @Binding var request: BoardActionRequest?
    let swipe: SwipeCoordinator
    var allowsSwipe = false

    func body(content: Content) -> some View {
        content
            // Simultaneous so the card's inner buttons keep their taps and the
            // List keeps scrolling/swiping. No drag or tap gesture of our own:
            // they swallow row taps or break swipe actions. The buttons' own
            // touch-up action (via BoardPressState.tap) reports the lift.
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.5, maximumDistance: 10)
                    .onEnded { _ in press.arm() }
            )
            .onAppear { press.onSuppressedTap = { request = BoardActionRequest(todoId: todo.id, press: press) } }
            .sensoryFeedback(.impact(weight: .light), trigger: press.highlighted) { _, highlighted in highlighted }
            .modifier(SwipeReveal(id: todo.id, enabled: allowsSwipe && model.canDelete(todo.ownerId) && !todo.readOnly && model.syncMessage == nil && !model.busy,
                                  coordinator: swipe, press: press) { model.deletingTodo = todo })
    }
}

/// 整个面板只有一个操作面板节点：标题、动作与被归档的清单都来自同一个 id，
/// 卡片各自挂对话框时「标题取被按的那张、动作取最先注册的那张」这类错位不再可能。
struct BoardActionsDialog: ViewModifier {
    let model: TodoListModel
    @Binding var request: BoardActionRequest?

    private var todo: Todo? { request.flatMap { model.todo($0.todoId) } }

    private func dismiss() {
        request?.press.clear()
        request = nil
    }

    func body(content: Content) -> some View {
        content.overlay {
            if let todo {
                PaperMenu(title: todo.title + " · 更多操作", cancel: dismiss) {
                    PaperMenuRow(title: "协作", icon: .users, identifier: "todo.menu.members") {
                        dismiss()
                        model.openMembers(todo.id)
                    }
                    PaperMenuRow(title: todo.isArchived ? "取消归档" : "归档", icon: .archive, disabled: model.busy,
                                 identifier: "todo.menu.archive") {
                        dismiss()
                        guard let current = model.todo(todo.id) else { return }
                        Task { await model.toggleArchive(current) }
                    }
                    if model.canDelete(todo.ownerId) {
                        PaperMenuRow(title: "删除", icon: .trash, hint: "永久删除", danger: true,
                                     disabled: model.busy || todo.readOnly || model.syncMessage != nil,
                                     identifier: "todo.menu.delete") {
                            dismiss()
                            model.deletingTodo = model.todo(todo.id)
                        }
                    }
                }
            }
        }.onChange(of: todo?.id) { _, id in
            if id == nil { dismiss() }
        }
    }
}

struct RecentCollaboratorPicker: View {
    let model: TodoListModel
    @Binding var selected: [Member]
    @Environment(\.dismiss) private var dismiss
    @State private var results: [Member] = []
    @State private var selectionDraft: [Member] = []
    @State private var loading = true
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // 设计稿的说明块上下各带 6pt 外边距；页面内容从导航栏下沿起算（`.sheet` 上内边距 6）。
                PaperNotice(text: "先选人，再写标题。只共享这张清单。首次发出邀请或生成码后，永久归为单独共享，即使没人加入也不会转回个人。")
                    .padding(.top, 12).padding(.bottom, 6)
                // 设计稿的 `.group`：标题 13pt/720 + 8pt 行距 + 成员行（44 高，头像 26，名字 14pt）。
                VStack(alignment: .leading, spacing: 8) {
                    PaperText("当前协作人", size: 13, weight: .bold, color: TodoPalette.muted,
                              lineHeight: 20.8, tracking: 0.78)
                    if selectionDraft.count >= 50 {
                        PaperText("成员已满", size: 12, color: TodoPalette.muted, lineHeight: 20.4)
                    }
                    if loading {
                        ProgressView()
                    } else if failed {
                        Button { attempt += 1 } label: {
                            PaperText("操作失败，请重试", size: 12.5, weight: .semibold, color: TodoPalette.accent)
                                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("操作失败，请重试"))
                    } else if results.isEmpty {
                        PaperText("暂无最近协作人。先保存个人清单，再按账号或邀请码邀请。",
                                  size: 12, color: TodoPalette.muted, lineHeight: 20.4)
                    } else {
                        ForEach(results) { person in
                            let checked = selectionDraft.contains { $0.id == person.id }
                            Button {
                                if checked { selectionDraft.removeAll { $0.id == person.id } }
                                else { selectionDraft.append(person) }
                            } label: {
                                HStack(spacing: 9) {
                                    MemberAvatar(model: model, member: person, size: 26)
                                    PaperText(person.readableName, size: 14, color: TodoPalette.ink,
                                              wraps: false, truncates: true)
                                    Spacer(minLength: 9)
                                    PaperCheckbox(checked: checked)
                                }
                                .padding(.trailing, 3)
                                .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text(person.readableName))
                            .accessibilityAddTraits(checked ? .isSelected : [])
                            .paperDisabled(model.busy || (!checked && selectionDraft.count >= 50))
                        }
                    }
                }
                .padding(.top, 12).padding(.bottom, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                Button { selected = []; dismiss() } label: {
                    PaperText("改为仅自己", size: 13.5, weight: .semibold, color: TodoPalette.ink)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(TodoPalette.subtle, in: RoundedRectangle(cornerRadius: 12))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("改为仅自己"))
                .padding(.top, 8)
            }
            .padding(.horizontal, 16)
        }
        .background(TodoPalette.paper)
        .paperNavigation(title: "最近协作人", restoresPopGesture: true,
                         left: [.textButton("取消", icon: .chevronLeft) { dismiss() }])
        .onAppear { selectionDraft = selected }
        .safeAreaInset(edge: .bottom) {
            // 设计稿 `.phone .detail-foot`：通栏 1pt 分隔线 + 8pt 间距 + 底部主按钮。
            PaperCommitButton(title: "完成 · \(selectionDraft.count) 人", disabled: selectionDraft.isEmpty) {
                selected = selectionDraft
                dismiss()
            }
            .paperDetailFoot()
        }
        .task(id: attempt) {
            loading = true
            failed = false
            do {
                let people = try await model.recentCollaborators()
                try Task.checkCancellation()
                results = people
                loading = false
            } catch {
                guard !Task.isCancelled else { return }
                failed = true
                loading = false
            }
        }
    }
}

struct InvitationInbox: View {
    let model: TodoListModel
    /// 正在查看的邀请。确认页由这两个显式状态推入和收起：拒绝后条目从收件箱移除，
    /// 页面也不会像 NavigationLink 那样被系统连带弹回，更不会把整个收件箱一起关掉。
    @State private var opened: IncomingInvitation?
    @State private var showing = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // 设计稿的 `.group`：标题 13pt/720 + 8pt 行距 + 邀请行（上下内边距 10）。
                VStack(alignment: .leading, spacing: 8) {
                    PaperText("收到的邀请", size: 13, weight: .bold, color: TodoPalette.muted,
                              lineHeight: 20.8, tracking: 0.78)
                    if model.incomingInvitations.isEmpty {
                        PaperText("暂无邀请", size: 12, color: TodoPalette.muted, lineHeight: 20.4)
                    }
                    ForEach(model.incomingInvitations) { entry in
                        invitationRow(entry)
                    }
                }
                .padding(.top, 12).padding(.bottom, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                joinByCodeButton
            }
            // 设计稿 `.sheet { padding-top: 6px }`（分组自带 12pt 上内边距）。
            .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 12)
        }
        .background(TodoPalette.paper)
        .navigationDestination(isPresented: $showing) {
            if let opened {
                InboxConfirmScreen(model: model, entry: opened) { showing = false }
            }
        }
        .paperNavigation(title: "协作邀请", left: [.textButton("返回", icon: .chevronLeft) { model.sheet = nil }])
    }

    /// 邀请行说明：邀请人 · 仅此清单 · 状态。
    private func subtitle(_ entry: IncomingInvitation) -> String {
        entry.inviter.readableName + " · 仅此清单 · " + (entry.isExpired ? "已过期" : "待接受")
    }

    /// 设计稿 `.scope-head`：30pt 图标块 + 10pt 间距 + 标题 16pt/说明 12pt + 右箭头。
    private func invitationRow(_ entry: IncomingInvitation) -> some View {
        Button { opened = entry; showing = true } label: {
            HStack(spacing: 10) {
                PaperIcon(name: .checklist, size: 17)
                    .foregroundStyle(TodoPalette.accent)
                    .frame(width: 30, height: 30)
                    .background(TodoPalette.collaboration, in: RoundedRectangle(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 3) {
                    // 设计稿 `.scope-copy strong`：16pt，行高 1.45（23.2），pre-wrap + overflow-wrap: anywhere。
                    PaperText(entry.todo.title, size: 16, weight: .semibold, color: TodoPalette.ink,
                              lineHeight: 23.2, breakAnywhere: true, newlines: .preserve)
                    // 设计稿 `.scope-copy small`（手机端 12pt）：`small` 的行高 1.55（18.6），margin-top 3，pre-line。
                    PaperText(subtitle(entry), size: 12, color: TodoPalette.muted, lineHeight: 18.6,
                              newlines: .preserveLines)
                }
                Spacer(minLength: 10)
                PaperIcon(name: .chevronRight, size: 14)
                    .foregroundStyle(TodoPalette.muted).frame(width: 14, height: 18)
            }
            .padding(.vertical, 10).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(entry.todo.title + "、" + subtitle(entry)))
        .paperDisabled(entry.isExpired)
    }

    /// 「用邀请码加入」：整行次要按钮（13.5pt/650，浅底，圆角 12）。
    private var joinByCodeButton: some View {
        Button { model.error = nil; model.sheet = .join } label: {
            PaperText("用邀请码加入", size: 13.5, weight: .semibold, color: TodoPalette.ink)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(TodoPalette.subtle, in: RoundedRectangle(cornerRadius: 12))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("用邀请码加入"))
        .padding(.top, 8)
    }
}

/// 收件箱推入的确认页：「返回」只收起这一页回到收件箱列表（不关整个收件箱）；
/// 「拒绝邀请」成功后同样回到列表并提示「已拒绝邀请」，失败时留在本页显示服务端文案。
private struct InboxConfirmScreen: View {
    let model: TodoListModel
    let entry: IncomingInvitation
    /// 收起确认页，回到收件箱列表。
    let close: () -> Void

    var body: some View {
        InvitationConfirmPage(title: entry.todo.title, inviter: entry.inviter.readableName, expiresAt: entry.expiresAt,
                              busy: model.busy,
                              back: close,
                              decline: {
                                  Task {
                                      guard await model.respond(to: entry, accept: false) else { return }
                                      model.showToast("已拒绝邀请")
                                      close()
                                  }
                              },
                              accept: { Task { await model.respond(to: entry, accept: true) } })
    }
}

/// 「确认邀请」页：定向邀请和邀请码预览共用同一套版面。
struct InvitationConfirmPage: View {
    let title: String
    let inviter: String
    let expiresAt: Int64
    let busy: Bool
    /// 返回上一页的操作；为空时沿用系统返回按钮。
    var back: (() -> Void)?
    let decline: () -> Void
    let accept: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                // 设计稿是一个 .sheet 里的 .group：分组标题 13pt/720，下面依次是清单名、邀请人、
                // 有效期、说明块和「拒绝邀请」，行距 8；说明块上下各带 6pt 外边距。
                VStack(alignment: .leading, spacing: 8) {
                    PaperText("单张清单邀请", size: 13, weight: .bold, color: TodoPalette.muted,
                              lineHeight: 20.8, tracking: 0.78)
                    // 设计稿 h2：21pt/740、行高 1.3（27.3）、字距 -.015em；pre-wrap + overflow-wrap: anywhere。
                    PaperText(title, size: 21, weight: .semibold, color: TodoPalette.ink,
                              lineHeight: 27.3, tracking: -0.315, breakAnywhere: true, newlines: .preserve,
                              width: .fill)
                    PaperText("邀请人 " + inviter, size: 15, color: TodoPalette.ink, lineHeight: 24)
                    let expiry = Date(timeIntervalSince1970: Double(expiresAt) / 1_000)
                    PaperText(expiry.formatted(.dateTime.month().day().hour().minute()) + " 前有效",
                              size: 12, color: TodoPalette.muted, lineHeight: 20.4)
                    PaperNotice(text: "只共享这张清单的已有及后续内容，不会建立关系。").padding(.vertical, 6)
                    // 设计稿：通栏的链接按钮（高 44），文字居中。
                    Button(action: decline) {
                        PaperText("拒绝邀请", size: 12.5, weight: .semibold, color: TodoPalette.danger)
                            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("拒绝邀请"))
                    .paperDisabled(busy)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16).padding(.top, 18).padding(.bottom, 4)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            // 设计稿 `.phone .detail-foot`：通栏 1pt 分隔线 + 8pt 间距 + 底部主按钮。
            PaperCommitButton(title: "仅加入这张清单", disabled: busy, action: accept)
                .paperDetailFoot()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(TodoPalette.paper)
        .paperNavigation(title: "确认邀请", restoresPopGesture: back != nil,
                         left: back == nil ? [] : [.textButton("返回", icon: .chevronLeft) { back?() }])
    }
}
