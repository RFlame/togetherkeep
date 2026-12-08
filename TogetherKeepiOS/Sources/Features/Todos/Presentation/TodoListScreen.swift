import SwiftUI

private let ochre = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.98, green: 0.80, blue: 0.44, alpha: 1) : UIColor(red: 0.48, green: 0.31, blue: 0.08, alpha: 1) })
private let paper = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.10, green: 0.10, blue: 0.09, alpha: 1) : UIColor(red: 0.98, green: 0.97, blue: 0.94, alpha: 1) })
private let surface = Color(UIColor.secondarySystemGroupedBackground)

struct TodoListScreen: View {
    @Bindable var model: TodoListModel
    @Environment(\.scenePhase) private var phase
    @AppStorage("todo.board.cards") private var cards = true

    var body: some View {
        Group {
            if let account = model.account {
                NavigationStack(path: $model.path) {
                    ScrollView {
                        VStack(spacing: 16) {
                            HStack(spacing: 10) {
                                Picker("筛选", selection: $model.filter) {
                                    ForEach(BoardFilter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                                }
                                Picker("展示方式", selection: $cards) {
                                    Image(systemName: "square.grid.2x2").accessibilityLabel("卡片").tag(true)
                                    Image(systemName: "list.bullet").accessibilityLabel("列表").tag(false)
                                }.frame(width: 86)
                            }.pickerStyle(.segmented)
                            if let sync = model.syncMessage {
                                Label(sync, systemImage: "arrow.triangle.2.circlepath").font(.caption).foregroundStyle(.secondary)
                            }
                            if model.visibleTodos.isEmpty {
                                ContentUnavailableView {
                                    Label("暂无 Todo", systemImage: "checklist")
                                } actions: {
                                    Button("新建 Todo") { model.sheet = .create }
                                }.padding(.top, 40)
                            } else if cards {
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 146), spacing: 10)], alignment: .leading, spacing: 10) {
                                    ForEach(model.visibleTodos) { BoardCard(model: model, todo: $0) }
                                }
                            } else {
                                LazyVStack(alignment: .leading, spacing: 0) {
                                    ForEach(model.visibleTodos) { todo in
                                        NavigationLink(value: todo.id) {
                                            HStack {
                                                Image(systemName: todo.shared ? "person.2" : "checklist").foregroundStyle(ochre)
                                                    .frame(width: 32)
                                                VStack(alignment: .leading, spacing: 4) {
                                                    Text(todo.title).foregroundStyle(.primary)
                                                    membership(todo)
                                                    CreationTime(createdAt: todo.createdAt)
                                                }
                                                Spacer()
                                                Text(todo.progress).font(.subheadline.monospacedDigit())
                                                Image(systemName: "chevron.right").font(.caption)
                                            }.padding(12).contentShape(Rectangle())
                                        }.buttonStyle(.plain)
                                        Divider()
                                    }
                                }.background(surface, in: RoundedRectangle(cornerRadius: 14))
                            }
                        }.padding()
                    }
                    .refreshable { await model.refresh() }
                    .background(paper)
                    .navigationTitle("Todo 面板")
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Menu {
                                Text(account.name)
                                Button("用邀请码加入", systemImage: "person.badge.plus") { model.error = nil; model.sheet = .join }
                                Button("退出登录", role: .destructive) { model.signOut() }
                            } label: { Image(systemName: "person.crop.circle") }
                            .disabled(model.busy)
                            .accessibilityLabel("账户与加入协作")
                        }
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("新建 Todo", systemImage: "plus") { model.error = nil; model.sheet = .create }
                        }
                    }
                    .navigationDestination(for: String.self) { id in
                        DetailScreen(model: model, id: id)
                    }
                }
                .safeAreaInset(edge: .bottom) { if model.sheet == nil { ErrorStrip(model: model) } }
                .sheet(item: $model.sheet) { sheet in
                    NavigationStack {
                        switch sheet {
                        case .create: TodoInput(model: model, joining: false)
                        case .join: TodoInput(model: model, joining: true)
                        case .members(let id): MembersScreen(model: model, id: id)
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
}

private func membership(_ todo: Todo) -> some View {
    Group {
        if let lock = todo.lock, !lock.mine {
            Label(lock.name + "正在编辑", systemImage: "lock.fill").foregroundStyle(ochre)
        } else {
            Text(todo.shared ? "协作 · \(todo.members.count) 人" : "仅自己").foregroundStyle(.secondary)
        }
    }.font(.caption)
}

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
        }.font(.caption).foregroundStyle(.secondary)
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
    var body: some View {
        Image(systemName: done ? "checkmark.circle.fill" : "circle")
            .foregroundStyle(done ? Color.green : Color.secondary).font(.body)
    }
}

private struct BoardCard: View {
    let model: TodoListModel
    let todo: Todo

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NavigationLink(value: todo.id) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Image(systemName: todo.shared ? "person.2.fill" : "checklist")
                            .foregroundStyle(ochre).padding(5).background(ochre.opacity(0.1), in: RoundedRectangle(cornerRadius: 7))
                        Spacer()
                        Text(todo.progress).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
                    }
                    Text(todo.title).font(.headline).lineLimit(2)
                    membership(todo)
                    CreationTime(createdAt: todo.createdAt)
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).padding(.bottom, 6)
            Divider()
            if todo.items.isEmpty {
                Text("暂无事项").font(.caption).foregroundStyle(.secondary).padding(.vertical, 8)
            }
            ForEach(todo.previewItems) { entry in
                Button {
                    Task { await model.toggle(todo, entry) }
                } label: {
                    HStack(spacing: 6) {
                        CheckMark(done: entry.done)
                        Text(entry.title).lineLimit(2).strikethrough(entry.done)
                            .font(.subheadline).foregroundStyle(entry.done ? .secondary : .primary)
                        Spacer(minLength: 0)
                    }.frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(todo.readOnly || model.busy)
                .accessibilityLabel((entry.done ? "取消完成 " : "完成 ") + entry.title)
            }
            if todo.items.count > 3 {
                NavigationLink("查看全部 \(todo.items.count) 项", value: todo.id).font(.footnote.weight(.semibold))
                    .frame(minHeight: 44)
            }
            Spacer(minLength: 0)
        }
        .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(surface, in: RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).stroke(.secondary.opacity(0.18)) }
    }
}

private struct DetailScreen: View {
    let model: TodoListModel
    let id: String

    var body: some View {
        if let todo = model.todo(id) { detail(todo) }
    }

    private func detail(_ todo: Todo) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                CreationTime(createdAt: todo.createdAt)
                HStack {
                    Text(todo.items.isEmpty ? "暂无事项" : "已完成 " + todo.progress).font(.subheadline).foregroundStyle(.secondary)
                    if !todo.items.isEmpty {
                        ProgressView(value: Double(todo.items.filter(\.done).count), total: Double(todo.items.count))
                            .tint(.green)
                    }
                }
                LockBanner(todo: todo)
                ForEach(todo.displayItems) { item in
                    HStack(spacing: 6) {
                        Button {
                            Task { await model.toggle(todo, item) }
                        } label: { CheckMark(done: item.done).frame(width: 44, height: 44) }
                        .disabled(todo.readOnly || model.busy)
                        .accessibilityLabel((item.done ? "取消完成 " : "完成 ") + item.title)
                        Button {
                            Task { await model.open(todo, item: item) }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.title).font(.body.weight(.medium)).strikethrough(item.done)
                                    if !item.summary.isEmpty { Text(item.summary).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                                    CreationTime(createdAt: item.createdAt)
                                }
                                Spacer()
                                Image(systemName: todo.readOnly ? "lock" : "chevron.right").font(.caption).foregroundStyle(.secondary)
                            }.frame(minHeight: 44).contentShape(Rectangle())
                        }.disabled(model.busy)
                    }.buttonStyle(.plain)
                    Divider()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .background(paper)
        .navigationTitle(todo.title)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(todo.shared ? "成员" : "邀请协作", systemImage: "person.2") {
                    model.invitation = nil; model.error = nil; model.sheet = .members(todo.id)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button { Task { await model.open(todo, item: nil) } } label: {
                Label(todo.readOnly ? "写一条草稿" : "添加事项", systemImage: "plus")
                    .frame(maxWidth: .infinity).padding(.vertical, 7)
            }.buttonStyle(.bordered).disabled(model.busy).padding(.horizontal).background(paper)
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
            .foregroundStyle(ochre).background(ochre.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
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
                .disabled(model.busy || username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.isEmpty ||
                          (register && (password.count < 6 || password.count > 128 || username.count > 40)))
            }
            .navigationTitle("TogetherKeep")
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
    @FocusState private var focused: Bool
    var body: some View {
        Form {
            Section(joining ? "邀请码" : "标题") {
                TextField(joining ? "输入创建者分享的邀请码" : "例如：周末采购", text: $value)
                    .focused($focused).textInputAutocapitalization(.never).autocorrectionDisabled()
                if joining {
                    Button("扫描邀请二维码", systemImage: "qrcode.viewfinder") {
                        focused = false
                        model.error = nil
                        scanning = true
                    }.disabled(model.busy)
                }
            }
        }
        .navigationTitle(joining ? "加入协作" : "新建 Todo")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("取消") { model.sheet = nil }.disabled(model.busy) }
            ToolbarItem(placement: .confirmationAction) {
                Button(joining ? "确认加入" : "创建") { Task { await model.createOrJoin(value, joining: joining) } }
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
    var body: some View {
        Form {
            if let todo = model.todo(id) {
                Section("成员") {
                    ForEach(todo.members) { member in
                        HStack {
                            Text(member.name)
                            Spacer()
                            if member.id == todo.ownerId { Text("创建者").font(.caption).foregroundStyle(.secondary) }
                            else if todo.ownerId == model.account?.id {
                                Button("移除", role: .destructive) { removing = member }.buttonStyle(.borderless)
                            }
                        }
                    }
                }
                if todo.ownerId == model.account?.id {
                    Section("邀请协作") {
                        if let code = model.invitation {
                            InviteBadge(code: code).equatable()
                            Text(code).font(.title3.monospaced()).textSelection(.enabled)
                            ShareLink(item: "在 TogetherKeep 的「用邀请码加入」中输入 " + code) { Label("分享邀请码", systemImage: "square.and.arrow.up") }
                            Text("邀请码可使用一次，24 小时内有效。").font(.caption).foregroundStyle(.secondary)
                        }
                        Button(model.invitation == nil ? "生成邀请码" : "生成新的邀请码") { Task { await model.generateCode(id) } }
                            .disabled(model.busy)
                    }
                }
            }
        }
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
    var body: some View {
        Group {
            if let entry = model.draft, let todo = model.todo(entry.todoId) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label(todo.title, systemImage: "checklist").lineLimit(2)
                        Spacer()
                        Text(model.lease != nil ? "Todo 已锁定" : "本地草稿")
                    }.font(.caption).foregroundStyle(.secondary)
                    Divider()
                    if let latest = model.conflict {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("这条事项已有新版本").font(.headline)
                            ScrollView { Text(latest.text).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled) }
                                .frame(maxHeight: 110)
                            Button("确认按下方草稿保存") { model.acceptMerge() }.font(.subheadline.bold())
                        }.padding(10).background(ochre.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
                    }
                    if entry.submitted {
                        Text("正在确认上次提交，点「完成」重试。")
                            .font(.caption).foregroundStyle(.secondary)
                    } else if let lock = todo.lock, !lock.mine {
                        Text(lock.name + "正在编辑，草稿已保留。").font(.caption).foregroundStyle(ochre)
                    }
                    ZStack(alignment: .topLeading) {
                        if entry.text.isEmpty { Text("写下你要做的事…").foregroundStyle(.tertiary).padding(.top, 8).padding(.leading, 5) }
                        TextEditor(text: Binding(get: { model.draft?.text ?? "" }, set: model.changeText))
                            .focused($focused).scrollContentBackground(.hidden)
                            .disabled(model.busy || entry.submitted)
                            .accessibilityLabel("事项正文")
                    }
                }.padding().background(paper)
                .navigationTitle(entry.itemId == nil ? "添加事项" : "编辑事项").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") {
                            let savedText = todo.items.first(where: { $0.id == entry.itemId })?.text ?? ""
                            if entry.submitted || entry.text == savedText {
                                Task { await model.leave(keepingDraft: entry.submitted) }
                            } else { confirmExit = true }
                        }.disabled(model.busy)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成") { Task { await model.save() } }
                            .disabled(model.busy || model.conflict != nil || entry.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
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
