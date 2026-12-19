import Foundation
import Observation

enum BoardFilter: String, CaseIterable {
    case all = "全部", personal = "个人", shared = "协作", archived = "归档"

    func includes(_ todo: Todo) -> Bool {
        if todo.isArchived { return self == .archived }
        return self == .all || (self == .shared && todo.shared) || (self == .personal && !todo.shared)
    }
}

enum TodoSheet: Identifiable, Equatable {
    case create, join, profile, members(String), editor(String), read(String, String), inbox
    var id: String {
        switch self {
        case .create: return "create"
        case .join: return "join"
        case .profile: return "profile"
        case .inbox: return "inbox"
        case .members(let id): return "members-" + id
        case .editor(let key): return "editor-" + key
        case .read(let todo, let item): return "read-" + todo + "/" + item
        }
    }
}

@MainActor @Observable
final class TodoListModel {
    private let repository: any TodoRepository
    private(set) var todos: [Todo] = []
    private(set) var account: Member?
    private(set) var draftMap: [String: Draft] = [:]
    private(set) var lease: String?
    private var renewAt = Date.distantFuture
    private var refreshSerial = 0
    private var lastAppliedRefresh = 0
    private var sessionGeneration = 0
    private var pendingCheck: (todo: String, item: String, done: Bool)?
    /// 已展开操作记录的事项 id；全部记录只存在内存里，不进离线缓存。
    private(set) var expandedRecords: Set<String> = []
    private(set) var recordHistory: [String: [CheckRecord]] = [:]
    private var recordLoading: [String: UUID] = [:]
    private var recordFailures: Set<String> = []
    /// 上次为某事项请求历史时的记录条数；只有条数相对它变了才重新请求。
    private var recordAttempted: [String: Int] = [:]
    private var invitationRevision = 0
    private var inbox: [IncomingInvitation] = []
    var incomingInvitations: [IncomingInvitation] { inbox.filter { !$0.isExpired } }
    private(set) var notice: String?
    var conflict: (text: String, version: Int)?
    var filter = BoardFilter.all
    var sheet: TodoSheet?
    var path: [String] = []
    var error: String?
    private(set) var invalidInvitees: Set<String> = []
    var syncMessage: String?
    var deletingTodo: Todo?
    var invitation: String?
    var endpoint: String
    var busy = false
    /// 「查看邀请」拿到的预览；为空表示停在加入页。
    private(set) var invitePreview: InvitePreview?
    /// 预览对应的规范化邀请码，「仅加入这张清单」时原样提交。
    private var previewCode: String?
    /// 拒绝邀请后要跳到协作邀请页：等加入页收起后再弹出。
    private(set) var pendingInbox = false
    /// 底部短提示，2.4 秒后自动消失。
    var toast: String?

    init(repository: any TodoRepository) {
        self.repository = repository
        endpoint = repository.endpoint
        account = repository.session?.user
        if account != nil { restoreAccount() }
    }

    var visibleTodos: [Todo] {
        todos.filter { filter.includes($0) }.map(applyingPendingCheck)
            .withCompletedLast(where: \.isComplete)
    }

    func todo(_ id: String) -> Todo? { todos.first { $0.id == id }.map(applyingPendingCheck) }

    private func applyingPendingCheck(_ todo: Todo) -> Todo {
        guard let check = pendingCheck, todo.id == check.todo,
              let index = todo.items.firstIndex(where: { $0.id == check.item }) else { return todo }
        var visible = todo
        visible.items[index].done = check.done
        return visible
    }
    var draft: Draft? {
        guard case .editor(let key) = sheet else { return nil }
        return draftMap[key]
    }

    private func restoreAccount() {
        todos = repository.cachedBoard()
        draftMap = repository.drafts()
    }

    func perform(collaboration: Bool = false, _ work: () async throws -> Void) async {
        guard !busy else { return }
        busy = true
        error = nil
        defer { busy = false }
        do { try await work() }
        catch is CancellationError { }
        catch {
            if collaboration { handleCollaborationError(error) }
            else { handle(error) }
        }
    }

    private func handle(_ failure: Error) {
        if let issue = failure as? ServiceError, issue.status == 401, account != nil {
            signOut()
            error = "请重新登录"
            return
        }
        error = failure.localizedDescription
    }

    func signIn(_ username: String, password: String, register: Bool) async {
        await perform {
            repository.endpoint = endpoint
            try await repository.signIn(username: username.trimmingCharacters(in: .whitespacesAndNewlines), password: password, registering: register)
            sessionGeneration += 1
            restoreAccount()
            account = repository.session?.user
            if let profile = try? await repository.profile(), account?.id == profile.id { account = profile }
            await refresh()
        }
    }

    func signOut() {
        sessionGeneration += 1
        pendingCheck = nil
        repository.signOut()
        account = nil
        todos = []
        draftMap = [:]
        sheet = nil
        path = []
        lease = nil
        conflict = nil
        syncMessage = nil
        invitation = nil
        inbox = []
        notice = nil
        invitePreview = nil
        previewCode = nil
        pendingInbox = false
        toast = nil
        filter = .all
        expandedRecords = []
        recordHistory = [:]
        recordLoading = [:]
        recordFailures = []
        recordAttempted = [:]
    }

    func observe() async {
        await loadProfile()
        while account != nil && !Task.isCancelled {
            await refresh()
            guard account != nil, !Task.isCancelled else { return }
            await refreshInvitations()
            if Task.isCancelled { return }
            if let current = draft, let held = lease, Date() >= renewAt {
                renewAt = Date().addingTimeInterval(20)
                do { try await repository.renew(current.todoId, lease: held) }
                catch {
                    if !Task.isCancelled, lease == held, (error as? ServiceError)?.status == 401 {
                        handle(error)
                        return
                    }
                    if !Task.isCancelled, lease == held, let server = error as? ServiceError, [403, 409, 423].contains(server.status) {
                        lease = nil
                        self.error = "编辑锁已失效。草稿已保留，点完成重新检查。"
                    }
                }
            }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
        }
    }

    private func loadProfile() async {
        let generation = sessionGeneration
        let serial = lastAppliedRefresh
        guard !busy, let profile = try? await repository.profile(), !Task.isCancelled, !busy,
              generation == sessionGeneration, serial == lastAppliedRefresh, account?.id == profile.id else { return }
        account = profile
    }

    func refresh() async {
        guard account != nil else { return }
        refreshSerial += 1
        let serial = refreshSerial
        let generation = sessionGeneration
        do {
            let latest = try await repository.snapshot()
            guard !Task.isCancelled, serial > lastAppliedRefresh, generation == sessionGeneration else { return }
            lastAppliedRefresh = serial
            syncMessage = nil
            if let account, latest.user.id == account.id, latest.user.name != account.name {
                self.account = Member(id: account.id, name: latest.user.name, avatar: account.avatar, gender: account.gender)
            }
            if latest.todos != todos {
                let previous = todos
                todos = latest.todos
                repository.cache(todos)
                syncRecordHistory(previous: previous)
            }
            if let id = path.last, todo(id) == nil { path = []; sheet = nil; lease = nil; conflict = nil }
        } catch {
            guard !Task.isCancelled, serial == refreshSerial, generation == sessionGeneration else { return }
            if let failure = error as? ServiceError, failure.status == 401 { handle(error) }
            else { syncMessage = "等待同步 · 正在重试" }
        }
    }

    func openProfile() async {
        await perform {
            let profile = try await repository.profile()
            guard account?.id == profile.id else { return }
            lastAppliedRefresh = refreshSerial
            account = profile
            sheet = .profile
        }
    }

    func memberProfile(_ id: String) async throws -> Member {
        try await repository.memberProfile(id)
    }

    func saveProfile(original: Member, name: String, avatar: String?, gender: String?) async {
        await perform {
            guard account?.id == original.id else { return }
            let saved = try await repository.updateProfile(
                original: original, name: name.trimmingCharacters(in: .whitespacesAndNewlines), avatar: avatar, gender: gender
            )
            guard account?.id == saved.id else { return }
            lastAppliedRefresh = refreshSerial
            account = saved
            sheet = nil
            await refresh()
        }
    }

    /// 邀请码规范化：去掉首尾空白并转大写，服务端按同样规则比对。
    static func normalizedCode(_ code: String) -> String {
        code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    /// 「查看邀请」：只读预览，不消耗邀请码。失败时留在加入页并显示服务端文案。
    func previewInvite(_ code: String) async {
        let normalized = Self.normalizedCode(code)
        guard !normalized.isEmpty else { return }
        await perform {
            invitePreview = nil
            previewCode = nil
            let preview = try await repository.previewInvite(normalized)
            invitePreview = preview
            previewCode = normalized
        }
    }

    /// 「仅加入这张清单」：成功进入清单详情；失败回到加入页并显示服务端文案。
    func joinPreviewed() async {
        guard let code = previewCode else { return }
        await perform {
            do {
                let id = try await repository.join(code)
                invitePreview = nil
                previewCode = nil
                await refresh()
                sheet = nil
                filter = .all
                if todo(id) != nil { path = [id] }
            } catch {
                invitePreview = nil
                previewCode = nil
                throw error
            }
        }
    }

    /// 「返回」：回到加入页，输入的邀请码保留，不带横幅。
    func dismissPreview() {
        invitePreview = nil
        previewCode = nil
        error = nil
    }

    /// 「拒绝邀请」：不发任何请求、不消耗邀请码，收起加入页后跳到协作邀请页。
    func declinePreview() {
        invitePreview = nil
        previewCode = nil
        error = nil
        pendingInbox = true
        sheet = nil
    }

    /// 协作邀请页出现后取走跳转标记和要显示的提示。
    /// 提示必须等新页面出现再显示，否则会在页面切换的动画里过期。
    func consumePendingInbox() -> String? {
        guard pendingInbox else { return nil }
        pendingInbox = false
        return "已拒绝邀请"
    }

    func showToast(_ message: String) { toast = message }

    func dismissToast(_ shown: String) { if toast == shown { toast = nil } }

    func create(_ value: String, invitees: [Member] = []) async {
        await perform(collaboration: true) {
            invalidInvitees = []
            let input = value.trimmingCharacters(in: .whitespacesAndNewlines)
            let receipt = try await repository.create(input, inviting: invitees.map(\.id))
            lastAppliedRefresh = refreshSerial
            if todo(receipt.id) == nil, let account {
                todos.insert(Todo(id: receipt.id, title: input, ownerId: account.id, members: [account], items: [],
                                  lock: nil, createdAt: nil, titleVersion: nil,
                                  invites: receipt.invites ?? []), at: 0)
                repository.cache(todos)
            }
            sheet = nil
            filter = .all
            path = [receipt.id]
            if !invitees.isEmpty { notice = "已发送 \(invitees.count) 个邀请，对方确认后加入" }
            await refresh()
        }
    }

    func dismissNotice(_ shown: String) {
        if notice == shown { notice = nil }
    }

    func recentCollaborators() async throws -> [Member] {
        let matches = try await repository.recentCollaborators()
        var seen = Set<String>()
        return Array(matches.map(\.user)
            .filter { $0.id != account?.id && seen.insert($0.id).inserted }
            .prefix(20))
    }

    private func handleCollaborationError(_ failure: Error) {
        let service = failure as? ServiceError
        // A dead session must end the session here too, not only on plain reads.
        if service?.status == 401 { handle(failure); return }
        switch service?.code {
        case "members_full": error = "成员已满"
        case "already_member": error = "对方已是成员"
        case "invalid_invitee":
            if sheet == .create { invalidInvitees = Set(service?.invalidUserIds ?? []) }
            error = "部分协作人不可用"
        default: error = "操作失败，请重试"
        }
    }

    private func refreshInvitations() async {
        let generation = sessionGeneration
        let revision = invitationRevision
        do {
            let incoming = try await repository.incomingInvitations()
            guard generation == sessionGeneration, revision == invitationRevision, !Task.isCancelled else { return }
            inbox = incoming
        } catch {
            if generation == sessionGeneration, !Task.isCancelled, (error as? ServiceError)?.status == 401 {
                handle(error)
            }
        }
    }

    func openMembers(_ id: String) {
        invitation = nil
        error = nil
        sheet = .members(id)
    }

    /// 回应邀请；返回是否成功（失败时错误文案在 `error` 里）。
    @discardableResult
    func respond(to entry: IncomingInvitation, accept: Bool) async -> Bool {
        var done = false
        await perform(collaboration: true) {
            try await repository.respond(to: entry.id, accept: accept)
            done = true
            invitationRevision += 1
            inbox.removeAll { $0.id == entry.id }
            if accept {
                lastAppliedRefresh = refreshSerial
                filter = .shared
                await refresh()
                sheet = nil
                if todo(entry.todo.id) != nil { path = [entry.todo.id] }
            }
        }
        return done
    }

    func withdraw(_ entry: SentInvitation, from todo: String) async {
        await perform(collaboration: true) {
            try await repository.withdraw(entry.id, from: todo)
            lastAppliedRefresh = refreshSerial
            if let index = todos.firstIndex(where: { $0.id == todo }) {
                todos[index].invites.removeAll { $0.id == entry.id }
                repository.cache(todos)
            }
            await refresh()
        }
    }

    func sendInvitation(to target: String, byUsername: Bool = false, for todo: Todo) async {
        await perform(collaboration: true) {
            guard (self.todo(todo.id)?.members.count ?? 50) < 50 else {
                throw ServiceError(status: 409, message: "成员已满", code: "members_full")
            }
            let sent = try await repository.sendInvitation(to: target, byUsername: byUsername, for: todo.id)
            lastAppliedRefresh = refreshSerial
            if let index = todos.firstIndex(where: { $0.id == todo.id }) {
                let history = todos[index].invites
                todos[index].invites = [sent] + history.filter { $0.id != sent.id && $0.invitee.id != sent.invitee.id }
                repository.cache(todos)
            }
            await refresh()
        }
    }

    func toggleArchive(_ todo: Todo) async {
        await perform(collaboration: true) {
            let archived = !todo.isArchived
            let origin = filter
            let archivedByMe = try await repository.setArchived(archived, todo: todo.id)
            lastAppliedRefresh = refreshSerial
            // The service already holds the new state, so a list that is gone
            // locally must not skip the notice, the filter restore or the refresh.
            if let index = todos.firstIndex(where: { $0.id == todo.id }) {
                todos[index].archivedByMe = archivedByMe
            }
            repository.cache(todos)
            if archivedByMe {
                repository.storeArchiveOrigin(origin.rawValue, for: todo.id)
            } else {
                let previous = repository.archiveOrigin(for: todo.id).flatMap(BoardFilter.init(rawValue:))
                let restored = previous.flatMap { candidate -> BoardFilter? in
                    guard let current = todos.first(where: { $0.id == todo.id }) else { return nil }
                    return candidate.includes(current) ? candidate : nil
                }
                filter = restored ?? .all
                repository.storeArchiveOrigin(nil, for: todo.id)
                if path.last == todo.id { path.removeLast() }
            }
            notice = archivedByMe ? "已归档" : "已取消归档"
            await refresh()
        }
    }

    func avatarData(for member: Member) async throws -> Data? {
        try await repository.avatarData(for: member)
    }

    func generateCode(_ todo: String) async {
        await perform {
            let generation = sessionGeneration
            let code = try await repository.invite(todo)
            guard sheet == .members(todo), generation == sessionGeneration else { return }
            invitation = code
        }
    }

    func remove(_ member: String, from todo: String) async {
        await perform {
            try await repository.remove(member, from: todo)
            // Losing my own membership ends my archive origin for that list.
            if member == account?.id { repository.storeArchiveOrigin(nil, for: todo) }
            await refresh()
        }
    }

    /// 清单是否由当前登录账号创建；创建者缺失时按他人处理。
    func isMine(_ todo: Todo) -> Bool {
        guard let accountId = account?.id, let creator = todo.creatorId else { return false }
        return creator == accountId
    }

    /// 创建者行显示的名字：本人显示「我」，创建者缺失时显示「创建者」。
    func creatorName(_ todo: Todo) -> String {
        isMine(todo) ? "我" : (todo.owner?.readableName ?? "创建者")
    }

    func canDelete(_ creator: String?) -> Bool {
        guard let creator, !creator.isEmpty else { return false }
        return creator == account?.id
    }

    /// 这条操作记录是不是当前登录账号做的。
    func isMine(_ record: CheckRecord) -> Bool {
        record.actorId == account?.id
    }

    func delete(_ todo: Todo, item: TodoItem?) async {
        await perform(collaboration: item == nil) {
            guard let current = self.todo(todo.id), !current.readOnly,
                  canDelete(item == nil ? current.ownerId : item?.creatorId) else { return }
            do { try await repository.delete(todo.id, item: item?.id) }
            catch { if item != nil { await refresh() }; throw error }
            lastAppliedRefresh = refreshSerial
            if let item {
                if let index = todos.firstIndex(where: { $0.id == todo.id }) {
                    todos[index].items.removeAll { $0.id == item.id }
                }
                draftMap.removeValue(forKey: Draft.key(todo.id, item.id))
            } else {
                todos.removeAll { $0.id == todo.id }
                draftMap = draftMap.filter { $0.value.todoId != todo.id }
                repository.storeArchiveOrigin(nil, for: todo.id)
                if path.last == todo.id { path.removeLast() }
            }
            repository.cache(todos)
            repository.store(draftMap)
            await refresh()
        }
    }

    func toggle(_ todo: Todo, _ item: TodoItem) async {
        await perform {
            guard let current = self.todo(todo.id), !current.readOnly,
                  let original = current.items.first(where: { $0.id == item.id }) else { return }
            let generation = sessionGeneration
            pendingCheck = (todo.id, item.id, !original.done)
            do { try await repository.check(todo.id, item: item.id, done: !original.done) }
            catch {
                guard generation == sessionGeneration else { return }
                pendingCheck = nil
                await refresh()
                throw error
            }
            guard generation == sessionGeneration else { return }
            lastAppliedRefresh = refreshSerial
            if let index = todos.firstIndex(where: { $0.id == todo.id }) {
                todos[index] = applyingPendingCheck(todos[index])
                repository.cache(todos)
            }
            pendingCheck = nil
            await refresh()
        }
    }

    func isExpanded(_ item: String) -> Bool { expandedRecords.contains(item) }

    func isLoadingRecords(_ item: String) -> Bool { recordLoading[item] != nil }

    func recordsFailed(_ item: String) -> Bool { recordFailures.contains(item) }

    /// 已加载的全部记录，最新在前；尚未加载时为空。
    func records(for item: String) -> [CheckRecord] { recordHistory[item]?.newestFirst ?? [] }

    func toggleRecords(_ todo: Todo, _ item: TodoItem) async {
        if expandedRecords.contains(item.id) {
            expandedRecords.remove(item.id)
            return
        }
        expandedRecords.insert(item.id)
        // 条数相对上次请求没变就直接复用结果（失败则保留「重试」入口）；变了才重新拉取。
        guard recordAttempted[item.id] != item.recordCount else { return }
        await loadRecords(todo.id, item.id, count: item.recordCount)
    }

    func retryRecords(_ todo: Todo, _ item: TodoItem) async {
        guard expandedRecords.contains(item.id) else { return }
        await loadRecords(todo.id, item.id, count: item.recordCount)
    }

    private func loadRecords(_ todo: String, _ item: String, count: Int) async {
        guard expandedRecords.contains(item), recordLoading[item] == nil else { return }
        let generation = sessionGeneration
        let request = UUID()
        recordLoading[item] = request
        recordAttempted[item] = count
        recordFailures.remove(item)
        defer { if recordLoading[item] == request { recordLoading[item] = nil } }
        do {
            let records = try await repository.records(todo, item: item)
            guard generation == sessionGeneration, recordLoading[item] == request else { return }
            recordHistory[item] = records
        } catch {
            guard generation == sessionGeneration, recordLoading[item] == request else { return }
            if let failure = error as? ServiceError, failure.status == 401 { handle(error); return }
            recordFailures.insert(item)
        }
    }

    /// 轮询后同步已展开事项的历史：条数相对上次请求变了才重新拉取，事项不在了就连同展开状态一起清理。
    /// 拉取在后台进行，不拖慢 2 秒一次的轮询。
    private func syncRecordHistory(previous: [Todo]) {
        // A cached array must not hide the snapshot's latest action while reloading.
        let old = Dictionary(uniqueKeysWithValues: previous.map { ($0.id, $0) })
        for todo in todos {
            let prior = old[todo.id]
            let namesChanged = prior?.members != todo.members
            let before = Dictionary(uniqueKeysWithValues: (prior?.items ?? []).map { ($0.id, $0) })
            for item in todo.items where recordAttempted[item.id] != nil {
                if namesChanged || before[item.id]?.lastRecord != item.lastRecord ||
                    recordAttempted[item.id] != item.recordCount {
                    recordHistory[item.id] = nil
                    recordAttempted[item.id] = nil
                    recordFailures.remove(item.id)
                    recordLoading[item.id] = nil
                }
            }
        }
        var owners: [String: (todo: String, count: Int)] = [:]
        for todo in todos {
            for item in todo.items { owners[item.id] = (todo.id, item.recordCount) }
        }
        expandedRecords.formIntersection(owners.keys)
        recordLoading = recordLoading.filter { owners[$0.key] != nil }
        recordHistory = recordHistory.filter { owners[$0.key] != nil }
        recordAttempted = recordAttempted.filter { owners[$0.key] != nil }
        recordFailures.formIntersection(owners.keys)
        for id in expandedRecords.sorted() {
            guard let owner = owners[id], recordAttempted[id] != owner.count else { continue }
            Task {
                guard let current = self.todo(owner.todo)?.items.first(where: { $0.id == id }),
                      recordAttempted[id] != current.recordCount else { return }
                await loadRecords(owner.todo, id, count: current.recordCount)
            }
        }
    }

    private func store(_ entry: Draft) {
        draftMap[entry.id] = entry
        repository.store(draftMap)
    }

    func changeText(_ text: String) {
        guard var entry = draft, !entry.submitted else { return }
        entry.text = text
        store(entry)
    }

    func open(_ todo: Todo, item: TodoItem?) async {
        await open(todo, key: item?.id)
    }

    func editTitle(_ todo: Todo) async {
        await open(todo, key: Draft.titleKey)
    }

    private func open(_ todo: Todo, key itemId: String?) async {
        await perform {
            conflict = nil
            lease = nil
            let key = Draft.key(todo.id, itemId)
            if let saved = draftMap[key], saved.submitted {
                sheet = .editor(key)
                return
            }
            var entry = draftMap[key] ?? Draft(todoId: todo.id, itemId: itemId, text: "")
            if let itemId {
                if !entry.isTitle && todo.readOnly { sheet = .read(todo.id, itemId); return }
                do { try await acquire(for: &entry, openingCleanItem: draftMap[key] == nil) }
                catch let failure as ServiceError where failure.status == 423 {
                    await refresh()
                    if entry.isTitle { throw failure }
                    if self.todo(todo.id) != nil { sheet = .read(todo.id, itemId) }
                    return
                }
            }
            store(entry)
            sheet = .editor(key)
        }
    }

    private func acquire(for entry: inout Draft, openingCleanItem: Bool = false) async throws {
        let receipt = try await repository.acquire(entry.todoId)
        lastAppliedRefresh = refreshSerial
        let latest: (text: String, version: Int)?
        if entry.isTitle {
            latest = receipt.todo.titleVersion.map { (receipt.todo.title, $0) }
        } else {
            latest = receipt.todo.items.first(where: { $0.id == entry.itemId }).map { ($0.text, $0.version) }
        }
        guard let latest else {
            try? await repository.release(entry.todoId, lease: receipt.lease)
            throw ServiceError(status: 404, message: entry.isTitle ? "当前服务尚不支持编辑标题" : "这条事项已不存在")
        }
        lease = receipt.lease
        renewAt = Date().addingTimeInterval(20)
        if let index = todos.firstIndex(where: { $0.id == entry.todoId }) {
            todos[index] = receipt.todo
        }
        if openingCleanItem {
            entry.text = latest.text
            entry.version = latest.version
        } else if entry.version != latest.version {
            conflict = latest
        }
    }

    func acceptMerge() {
        guard var entry = draft, let current = conflict else { return }
        entry.version = current.version
        entry.requestId = UUID().uuidString
        store(entry)
        conflict = nil
    }

    func save() async {
        await perform {
            guard var entry = draft, conflict == nil, !entry.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            if !entry.submitted {
                if entry.itemId != nil, lease == nil {
                    try await acquire(for: &entry)
                    if conflict != nil { return }
                }
                entry.submitted = true
                entry.submittedLease = lease
                store(entry)
            }
            do { try await repository.submit(entry) }
            catch {
                if let failure = error as? ServiceError, (400..<500).contains(failure.status) {
                    let attemptedLease = entry.submittedLease
                    entry.submitted = false
                    entry.submittedLease = nil
                    if [403, 409, 423].contains(failure.status) {
                        if let held = lease ?? attemptedLease { try? await repository.release(entry.todoId, lease: held) }
                        lease = nil
                    }
                    store(entry)
                }
                await refresh()
                throw error
            }
            draftMap.removeValue(forKey: entry.id)
            repository.store(draftMap)
            closeEditor()
            await refresh()
        }
    }

    func leave(keepingDraft: Bool) async {
        await perform {
            guard let entry = draft else { closeEditor(); return }
            let held = lease ?? entry.submittedLease
            if !keepingDraft && !entry.submitted {
                draftMap.removeValue(forKey: entry.id)
                repository.store(draftMap)
            }
            if let held { try? await repository.release(entry.todoId, lease: held) }
            closeEditor()
            await refresh()
        }
    }

    private func closeEditor() {
        sheet = nil
        lease = nil
        conflict = nil
        error = nil
    }
}
