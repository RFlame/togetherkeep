import Foundation
import Observation

enum BoardFilter: String, CaseIterable {
    case all = "全部", personal = "个人", shared = "协作"
}

enum TodoSheet: Identifiable, Equatable {
    case create, join, members(String), editor(String), read(String, String)
    var id: String {
        switch self {
        case .create: return "create"
        case .join: return "join"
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
    var conflict: TodoItem?
    var filter = BoardFilter.all
    var sheet: TodoSheet?
    var path: [String] = []
    var error: String?
    var syncMessage: String?
    var invitation: String?
    var endpoint: String
    var busy = false

    init(repository: any TodoRepository) {
        self.repository = repository
        endpoint = repository.endpoint
        account = repository.session?.user
        if account != nil { restoreAccount() }
    }

    var visibleTodos: [Todo] {
        todos.filter { filter == .all || (filter == .shared) == $0.shared }
            .withCompletedLast(where: \.isComplete)
    }

    func todo(_ id: String) -> Todo? { todos.first { $0.id == id } }
    var draft: Draft? {
        guard case .editor(let key) = sheet else { return nil }
        return draftMap[key]
    }

    private func restoreAccount() {
        todos = repository.cachedBoard()
        draftMap = repository.drafts()
    }

    func perform(_ work: () async throws -> Void) async {
        guard !busy else { return }
        busy = true
        error = nil
        defer { busy = false }
        do { try await work() }
        catch is CancellationError { }
        catch { handle(error) }
    }

    private func handle(_ failure: Error) {
        if let issue = failure as? ServiceError, issue.status == 401, account != nil { signOut() }
        error = failure.localizedDescription
    }

    func signIn(_ username: String, password: String, register: Bool) async {
        await perform {
            repository.endpoint = endpoint
            try await repository.signIn(username: username.trimmingCharacters(in: .whitespacesAndNewlines), password: password, registering: register)
            sessionGeneration += 1
            restoreAccount()
            account = repository.session?.user
            await refresh()
        }
    }

    func signOut() {
        sessionGeneration += 1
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
    }

    func observe() async {
        while account != nil && !Task.isCancelled {
            await refresh()
            if Task.isCancelled { return }
            if let current = draft, let held = lease, Date() >= renewAt {
                renewAt = Date().addingTimeInterval(20)
                do { try await repository.renew(current.todoId, lease: held) }
                catch {
                    if !Task.isCancelled, lease == held, let server = error as? ServiceError, [403, 409, 423].contains(server.status) {
                        lease = nil
                        self.error = "编辑锁已失效。草稿已保留，点完成重新检查。"
                    }
                }
            }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
        }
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
            if latest.todos != todos {
                todos = latest.todos
                repository.cache(todos)
            }
            if let id = path.last, todo(id) == nil { path = []; sheet = nil; lease = nil; conflict = nil }
        } catch {
            guard !Task.isCancelled, serial == refreshSerial, generation == sessionGeneration else { return }
            if let failure = error as? ServiceError, failure.status == 401 { handle(error) }
            else { syncMessage = "等待同步 · 正在重试" }
        }
    }

    func createOrJoin(_ value: String, joining: Bool) async {
        await perform {
            let input = value.trimmingCharacters(in: .whitespacesAndNewlines)
            let id = try await (joining ? repository.join(input) : repository.create(input))
            await refresh()
            sheet = nil
            filter = .all
            if todo(id) != nil { path = [id] }
        }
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
        await perform { try await repository.remove(member, from: todo); await refresh() }
    }

    func toggle(_ todo: Todo, _ item: TodoItem) async {
        await perform {
            guard !todo.readOnly else { return }
            do { try await repository.check(todo.id, item: item.id, done: !item.done) }
            catch { await refresh(); throw error }
            await refresh()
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
        await perform {
            conflict = nil
            lease = nil
            let key = Draft.key(todo.id, item?.id)
            if let saved = draftMap[key], saved.submitted {
                sheet = .editor(key)
                return
            }
            var entry = draftMap[key] ?? Draft(todoId: todo.id, itemId: item?.id, version: item?.version, text: item?.text ?? "")
            if let item {
                if todo.readOnly { sheet = .read(todo.id, item.id); return }
                do { try await acquire(for: &entry, openingCleanItem: draftMap[key] == nil) }
                catch let failure as ServiceError where failure.status == 423 {
                    await refresh()
                    sheet = .read(todo.id, item.id)
                    return
                }
            }
            store(entry)
            sheet = .editor(key)
        }
    }

    private func acquire(for entry: inout Draft, openingCleanItem: Bool = false) async throws {
        let receipt = try await repository.acquire(entry.todoId)
        guard let latest = receipt.todo.items.first(where: { $0.id == entry.itemId }) else {
            try? await repository.release(entry.todoId, lease: receipt.lease)
            throw ServiceError(status: 404, message: "这条事项已不存在")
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
                    entry.submitted = false
                    entry.submittedLease = nil
                    if [403, 409, 423].contains(failure.status) {
                        if let held = lease { try? await repository.release(entry.todoId, lease: held) }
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
            let held = lease
            if !keepingDraft && !entry.submitted {
                draftMap.removeValue(forKey: entry.id)
                repository.store(draftMap)
            }
            closeEditor()
            if let held { try? await repository.release(entry.todoId, lease: held) }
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
