import SwiftUI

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
        return Text(String(member.readableName.prefix(1)))
            .font(.system(size: size * 0.53, weight: .semibold))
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
    @Environment(\.timeZone) private var timeZone

    private var name: String { model.creatorName(todo) }
    private var style: Date.ISO8601FormatStyle {
        Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day()
    }

    var body: some View {
        HStack(spacing: 0) {
            if let owner = todo.owner {
                MemberAvatar(model: model, member: owner, size: 15).padding(.trailing, 3)
            }
            Text("由 ").fixedSize()
            // The name is the only part allowed to shrink: a long name must never
            // push the creation date out of a narrow column.
            Text(name).fontWeight(.semibold).lineLimit(1)
            if let createdAt = todo.createdAt {
                Text(" 在 ").fixedSize()
                Text(Date(timeIntervalSince1970: Double(createdAt) / 1_000), format: style).fixedSize()
            }
            Text(" 创建").fixedSize()
        }
        .font(.caption2).foregroundStyle(TodoPalette.muted)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityIdentifier("todo.creator." + todo.title)
    }

    private var spoken: String {
        guard let createdAt = todo.createdAt else { return "由 \(name) 创建" }
        let date = Date(timeIntervalSince1970: Double(createdAt) / 1_000)
        return "由 \(name) 在 \(date.formatted(style)) 创建"
    }
}

/// 协作者头像组：最多 3 个 +「+N」，相邻叠压约 30%，每个带 2 单位纸色描边。
/// 窄列按 3→2→1→0 收起；人数始终由朗读标签承担。
struct CollaboratorStack: View {
    let model: TodoListModel
    let todo: Todo
    let avatarSize: CGFloat

    private var people: [Member] { todo.collaborators }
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
                Text("+\(people.count - shown)").fontWeight(.semibold).fixedSize()
            }
        }
        .font(.caption2).foregroundStyle(.secondary).fixedSize()
    }

    private func stack(_ people: [Member]) -> some View {
        let overlap = avatarSize * 0.3
        let step = avatarSize - overlap
        return ZStack(alignment: .leading) {
            ForEach(Array(people.enumerated()), id: \.element.id) { index, person in
                MemberAvatar(model: model, member: person, size: avatarSize)
                    .overlay(Circle().stroke(avatarRing, lineWidth: 2))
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

    func arm() {
        highlighted = true
        suppressTap = true
        armedAt = .now
    }

    func clear() {
        highlighted = false
        suppressTap = false
    }

    func tap(_ action: () -> Void) {
        if suppressTap {
            suppressTap = false
            if let armedAt, Date.now.timeIntervalSince(armedAt) < Self.armExpiry {
                onSuppressedTap?()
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
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if allowsSwipe, model.canDelete(todo.ownerId), !todo.readOnly, model.syncMessage == nil {
                    Button("删除", systemImage: "trash", role: .destructive) { model.deletingTodo = todo }
                        .disabled(model.busy)
                }
            }
    }
}

/// 整个面板只有一个操作面板节点：标题、动作与被归档的清单都来自同一个 id，
/// 卡片各自挂对话框时「标题取被按的那张、动作取最先注册的那张」这类错位不再可能。
struct BoardActionsDialog: ViewModifier {
    let model: TodoListModel
    @Binding var request: BoardActionRequest?

    private var todo: Todo? { request.flatMap { model.todo($0.todoId) } }

    func body(content: Content) -> some View {
        content.confirmationDialog(todo?.title ?? "", isPresented: Binding(
            get: { request != nil },
            set: { shown in
                if !shown {
                    // The highlight stays while the panel is up and clears on dismiss.
                    request?.press.clear()
                    request = nil
                }
            }
        ), titleVisibility: .visible) {
            if let todo {
                Button("协作", systemImage: "person.2") { model.openMembers(todo.id) }
                    .accessibilityIdentifier("todo.menu.members")
                Button(todo.isArchived ? "取消归档" : "归档", systemImage: "archivebox") {
                    // Resolve again at action time: the panel must never act on
                    // anything but the list it was opened for.
                    guard let current = model.todo(todo.id) else { return }
                    Task { await model.toggleArchive(current) }
                }.disabled(model.busy).accessibilityIdentifier("todo.menu.archive")
                if model.canDelete(todo.ownerId) {
                    Button(role: .destructive) { model.deletingTodo = todo } label: { Label("删除", systemImage: "trash") }
                        .disabled(model.busy || todo.readOnly || model.syncMessage != nil)
                        .accessibilityIdentifier("todo.menu.delete")
                }
            }
            Button("取消", role: .cancel) {}
        }
    }
}

struct RecentCollaboratorPicker: View {
    let model: TodoListModel
    @Binding var selected: [Member]
    var todoId: String? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var results: [Member] = []
    @State private var selectionDraft: [Member] = []
    @State private var loading = true
    @State private var failed = false
    @State private var attempt = 0

    private var matches: [Member] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let excluded = Set(todoId.flatMap(model.todo)?.members.map(\.id) ?? [])
        return results.filter { !excluded.contains($0.id) && (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)) }
    }

    var body: some View {
        List {
            if selectionDraft.count >= 50 { Text("成员已满").foregroundStyle(.secondary) }
            if loading {
                ProgressView()
            } else if failed {
                Button("操作失败，请重试") { attempt += 1 }
            } else if matches.isEmpty {
                Text(search.isEmpty ? "还没有协作过的人，可以先创建，再到详情邀请" : "未找到协作人")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(matches) { person in
                    let checked = selectionDraft.contains { $0.id == person.id }
                    Button {
                        if let todoId, let todo = model.todo(todoId) {
                            Task {
                                await model.sendInvitation(to: person.id, for: todo)
                                if model.error == nil { dismiss() }
                            }
                        } else if checked { selectionDraft.removeAll { $0.id == person.id } }
                        else { selectionDraft.append(person) }
                    } label: {
                        HStack {
                            MemberAvatar(model: model, member: person, size: 28)
                            Text(person.readableName)
                            Spacer()
                            Image(systemName: todoId == nil ? (checked ? "checkmark.circle.fill" : "circle") : "paperplane")
                        }
                    }.accessibilityAddTraits(checked ? .isSelected : [])
                        .disabled(model.busy || (!checked && selectionDraft.count >= 50) ||
                                  (todoId.flatMap(model.todo)?.members.count ?? 0) >= 50)
                }
            }
        }
        .navigationTitle(todoId == nil ? "最近协作人" : "选择协作人")
        .onAppear { selectionDraft = selected }
        .searchable(text: $search, prompt: "按名字搜索")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                // UI v1.1: the create picker's footer counts the chosen people
                // and updates as rows are toggled. The member-invite picker
                // sends immediately, so there is no selection to count there.
                Button(todoId == nil ? "完成 · \(selectionDraft.count) 人" : "完成") {
                    if todoId == nil { selected = selectionDraft }
                    dismiss()
                }
            }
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

    var body: some View {
        List {
            if model.incomingInvitations.isEmpty {
                Text("暂无协作邀请").foregroundStyle(.secondary)
            }
            ForEach(model.incomingInvitations) { entry in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        MemberAvatar(model: model, member: entry.inviter, size: 30)
                        VStack(alignment: .leading) {
                            Text(entry.todo.title)
                            Text(entry.inviter.readableName + " 邀请你协作").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    HStack {
                        Button("拒绝", role: .destructive) { Task { await model.respond(to: entry, accept: false) } }
                        Button("接受") { Task { await model.respond(to: entry, accept: true) } }
                    }.buttonStyle(.bordered).disabled(model.busy)
                }
            }
        }
        .navigationTitle("协作邀请")
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { model.sheet = nil } } }
    }
}
