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
                guard member.avatarUrl != nil, let data = try? await model.avatarData(for: member),
                      !Task.isCancelled else { return }
                loadedImage = UIImage(data: data)
            }
    }
}

struct CollaborationLine: View {
    let model: TodoListModel
    let todo: Todo
    let avatarSize: CGFloat

    private var count: String { "共 \(todo.members.count) 人" }

    var body: some View {
        if todo.shared {
            ViewThatFits(in: .horizontal) {
                row(avatars: 3, nameWidth: 30)
                row(avatars: 2, nameWidth: 24)
                row(avatars: 1, nameWidth: 20)
                row(avatars: 0, nameWidth: 16)
            }
        } else {
            HStack(spacing: 4) {
                creator(maxWidth: nil)
                Text("仅自己").fixedSize()
            }.font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func creator(maxWidth: CGFloat?) -> some View {
        HStack(spacing: 3) {
            if let owner = todo.owner { MemberAvatar(model: model, member: owner, size: avatarSize) }
            Text(todo.owner?.readableName ?? "创建者").lineLimit(1).frame(maxWidth: maxWidth)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("创建者 " + (todo.owner?.readableName ?? "未知"))
    }

    private func row(avatars: Int, nameWidth: CGFloat) -> some View {
        let people = todo.collaborators
        let shown = min(avatars, people.count)
        return HStack(spacing: 4) {
            creator(maxWidth: nameWidth)
            HStack(spacing: 4) {
                if shown > 0 {
                    avatarStack(Array(people.prefix(shown)))
                }
                if people.count > shown {
                    Text("+\(people.count - shown)").fontWeight(.semibold).fixedSize()
                }
                Text(count).fixedSize()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("协作成员：" + people.map(\.readableName).joined(separator: "、") + "，" + count)
        }
        .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
    }

    // v1.3: collaborator avatars overlap by ~30% of their diameter, each ringed
    // with a 2px paper-coloured border; the creator avatar + name stay in front.
    private func avatarStack(_ people: [Member]) -> some View {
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

struct BoardActions: ViewModifier {
    let model: TodoListModel
    let todo: Todo
    var allowsSwipe = false
    @State private var deleting = false

    func body(content: Content) -> some View {
        content
            .contextMenu {
                Button("协作", systemImage: "person.2") { model.openMembers(todo.id) }
                Button(todo.isArchived ? "取消归档" : "归档", systemImage: "archivebox") {
                    Task { await model.toggleArchive(todo) }
                }.disabled(model.busy)
                if model.canDelete(todo.ownerId) {
                    Button(role: .destructive) { deleting = true } label: { Label("删除", systemImage: "trash") }
                        .disabled(model.busy || todo.readOnly || model.syncMessage != nil)
                }
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if allowsSwipe, model.canDelete(todo.ownerId), !todo.readOnly, model.syncMessage == nil {
                    Button("删除", systemImage: "trash", role: .destructive) { deleting = true }
                        .disabled(model.busy)
                }
            }
            .alert("删除此 Todo？", isPresented: $deleting) {
                Button("取消", role: .cancel) {}
                Button("删除", role: .destructive) { Task { await model.delete(todo, item: nil) } }
            } message: {
                Text("删除后协作成员会同时失去这张 Todo，不可恢复")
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
            if selected.count >= 50 { Text("成员已满").foregroundStyle(.secondary) }
            if loading {
                ProgressView()
            } else if failed {
                Button("操作失败，请重试") { attempt += 1 }
            } else if matches.isEmpty {
                Text(search.isEmpty ? "还没有协作过的人，可以先创建，再到详情邀请" : "未找到协作人")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(matches) { person in
                    let checked = selected.contains { $0.id == person.id }
                    Button {
                        if let todoId, let todo = model.todo(todoId) {
                            Task {
                                await model.sendInvitation(to: person, for: todo)
                                if model.error == nil { dismiss() }
                            }
                        } else if checked { selected.removeAll { $0.id == person.id } }
                        else { selected.append(person) }
                    } label: {
                        HStack {
                            MemberAvatar(model: model, member: person, size: 28)
                            Text(person.readableName)
                            Spacer()
                            Image(systemName: todoId == nil ? (checked ? "checkmark.circle.fill" : "circle") : "paperplane")
                        }
                    }.accessibilityAddTraits(checked ? .isSelected : [])
                        .disabled(model.busy || (!checked && selected.count >= 50) ||
                                  (todoId.flatMap(model.todo)?.members.count ?? 0) >= 50)
                }
            }
        }
        .navigationTitle("选择协作人")
        .searchable(text: $search, prompt: "按名字搜索")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                // UI v1.1: the create picker's footer counts the chosen people
                // and updates as rows are toggled. The member-invite picker
                // sends immediately, so there is no selection to count there.
                Button(todoId == nil ? "完成 · \(selected.count) 人" : "完成") { dismiss() }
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
                NavigationLink {
                    IncomingInvitationScreen(model: model, id: entry.id, fromInbox: true)
                } label: {
                    HStack {
                        MemberAvatar(model: model, member: entry.inviter, size: 30)
                        VStack(alignment: .leading) {
                            Text(entry.todo.title)
                            Text(entry.inviter.readableName).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("协作邀请")
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { model.sheet = nil } } }
    }
}

struct IncomingInvitationScreen: View {
    let model: TodoListModel
    let id: String
    var fromInbox = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            if let entry = model.incomingInvitations.first(where: { $0.id == id }) {
                HStack {
                    MemberAvatar(model: model, member: entry.inviter, size: 30)
                    VStack(alignment: .leading) {
                        Text(entry.todo.title).font(.headline)
                        Text("邀请人 " + entry.inviter.readableName).foregroundStyle(.secondary)
                    }
                }
                Button("接受") { respond(entry, accept: true) }.disabled(model.busy)
                Button("拒绝", role: .destructive) { respond(entry, accept: false) }.disabled(model.busy)
            } else {
                Text("此邀请已失效").foregroundStyle(.secondary)
            }
        }
        .navigationTitle("邀请详情")
        .toolbar {
            if !fromInbox {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { model.sheet = nil }.disabled(model.busy) }
            }
        }
    }

    private func respond(_ entry: IncomingInvitation, accept: Bool) {
        Task {
            await model.respond(to: entry, accept: accept, fromInbox: fromInbox)
            if fromInbox && model.error == nil { dismiss() }
        }
    }
}
