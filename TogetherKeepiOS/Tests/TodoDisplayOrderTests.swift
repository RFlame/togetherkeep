import Foundation

@main
struct TodoDisplayOrderTests {
    static let owner = Member(id: "owner", name: "Owner")
    static let collaborator = Member(id: "collaborator", name: "Collaborator")

    @MainActor
    static func main() async throws {
        let complete = todo("complete", [item("done", done: true)], shared: true)
        let mixed = todo("mixed", [item("first-done", done: true), item("first-open"),
                                   item("second-done", done: true), item("second-open"), item("third-open")])
        let empty = todo("empty", [], shared: true)
        let personalComplete = todo("personal-complete", [item("personal-done", done: true)])
        let sharedOpen = todo("shared-open", [item("shared-item")], shared: true)
        let original = [complete, mixed, empty, personalComplete, sharedOpen]
        let repository = TestRepository(todos: original)
        let model = TodoListModel(repository: repository)

        expectIDs(model.visibleTodos, [mixed.id, empty.id, sharedOpen.id, complete.id, personalComplete.id], "cached board")
        expectIDs([empty, complete, personalComplete].withCompletedLast(where: \.isComplete),
                  [empty.id, complete.id, personalComplete.id], "an empty Todo belongs with incomplete Todos")
        expectIDs([personalComplete, complete].withCompletedLast(where: \.isComplete),
                  [personalComplete.id, complete.id], "all-completed board keeps its original order")
        expectIDs(complete.displayItems, ["done"], "all-completed detail")
        expectIDs(empty.previewItems, [], "empty preview")
        expectIDs(mixed.displayItems, ["first-open", "second-open", "third-open", "first-done", "second-done"], "detail item order")
        expectIDs(mixed.previewItems, ["first-open", "second-open", "third-open"], "preview groups before taking three")

        model.filter = .personal
        expectIDs(model.visibleTodos, [mixed.id, personalComplete.id], "personal filter")
        model.filter = .shared
        expectIDs(model.visibleTodos, [empty.id, sharedOpen.id, complete.id], "shared filter")

        await model.toggle(sharedOpen, sharedOpen.items[0])
        expectIDs(model.visibleTodos, [empty.id, complete.id, sharedOpen.id], "checking the final item moves its Todo")
        let checked = try unwrap(model.todo(sharedOpen.id))
        await model.toggle(checked, checked.items[0])
        expectIDs(model.visibleTodos, [empty.id, sharedOpen.id, complete.id], "undoing a check restores grouping")
        precondition(repository.checkValues == [true, false], "check and undo must use the repository")

        model.filter = .all
        let remoteMixed = todo(mixed.id, [item("first-done", done: true), item("first-open", done: true),
                                        item("second-done", done: true), item("second-open"), item("third-open")])
        let remoteComplete = todo(complete.id, [item("done")], shared: true)
        let remote = [remoteComplete, remoteMixed, empty, personalComplete, sharedOpen]
        repository.serverTodos = remote
        await model.refresh()
        expectIDs(model.visibleTodos, [complete.id, mixed.id, empty.id, sharedOpen.id, personalComplete.id], "remote board update")
        let updated = try unwrap(model.todo(mixed.id))
        expectIDs(updated.displayItems, ["second-open", "third-open", "first-done", "first-open", "second-done"], "remote detail update")
        expectIDs(updated.previewItems, ["second-open", "third-open", "first-done"], "remote preview update")
        precondition(model.todos == remote && repository.cachedBoard() == remote, "display order must preserve stored snapshots")
        print("Todo display order tests passed")
    }

    static func todo(_ id: String, _ items: [TodoItem], shared: Bool = false) -> Todo {
        let members = shared ? [owner, collaborator] : [owner]
        return decodeFixture([
            "id": id, "title": id, "ownerId": owner.id,
            "members": members.map { ["id": $0.id, "name": $0.name] },
            "items": items.map { itemFields($0.id, done: $0.done) },
        ])
    }

    static func item(_ id: String, done: Bool = false) -> TodoItem {
        decodeFixture(itemFields(id, done: done))
    }

    private static func itemFields(_ id: String, done: Bool) -> [String: Any] {
        ["id": id, "text": id, "done": done, "version": 1]
    }

    private static func decodeFixture<T: Decodable>(_ fields: [String: Any]) -> T {
        do {
            return try JSONDecoder().decode(T.self, from: JSONSerialization.data(withJSONObject: fields))
        } catch {
            fatalError("Invalid \(T.self) fixture: \(error)")
        }
    }

    private static func expectIDs<T: Sequence>(_ values: T, _ expected: [String], _ context: String)
    where T.Element: Identifiable, T.Element.ID == String {
        let actual = values.map(\.id)
        precondition(actual == expected, "\(context): expected \(expected), got \(actual)")
    }

    private static func unwrap<T>(_ value: T?) throws -> T {
        guard let value else { throw TestError.missingTodo }
        return value
    }

    private enum TestError: Error { case missingTodo }
}

@MainActor
private final class TestRepository: TodoRepository {
    var endpoint = "https://example.invalid"
    let session: Session? = Session(token: "test", user: TodoDisplayOrderTests.owner)
    var serverTodos: [Todo]
    var checkValues: [Bool] = []
    private var cachedTodos: [Todo]

    init(todos: [Todo]) {
        serverTodos = todos
        cachedTodos = todos
    }

    func snapshot() async throws -> BoardState {
        BoardState(user: TodoDisplayOrderTests.owner, todos: serverTodos)
    }

    func check(_ todo: String, item: String, done: Bool) async throws {
        checkValues.append(done)
        serverTodos = serverTodos.map { entry in
            guard entry.id == todo else { return entry }
            let items = entry.items.map { $0.id == item ? TodoDisplayOrderTests.item(item, done: done) : $0 }
            return TodoDisplayOrderTests.todo(todo, items, shared: entry.shared)
        }
    }

    func cachedBoard() -> [Todo] { cachedTodos }
    func cache(_ todos: [Todo]) { cachedTodos = todos }
    func drafts() -> [String: Draft] { [:] }
    func store(_ drafts: [String: Draft]) { fatalError("Unexpected draft write") }
    func signIn(username: String, password: String, registering: Bool) async throws { fatalError("Unexpected sign-in") }
    func signOut() { fatalError("Unexpected sign-out") }
    func profile() async throws -> Member { TodoDisplayOrderTests.owner }
    func updateProfile(original: Member, name: String, avatar: String?, gender: String?) async throws -> Member {
        fatalError("Unexpected profile update")
    }
    func create(_ title: String) async throws -> String { fatalError("Unexpected create") }
    func join(_ code: String) async throws -> String { fatalError("Unexpected join") }
    func invite(_ todo: String) async throws -> String { fatalError("Unexpected invite") }
    func remove(_ member: String, from todo: String) async throws { fatalError("Unexpected member removal") }
    func delete(_ todo: String, item: String?) async throws { fatalError("Unexpected deletion") }
    func acquire(_ todo: String) async throws -> Lease { fatalError("Unexpected lock acquisition") }
    func renew(_ todo: String, lease: String) async throws { fatalError("Unexpected lock renewal") }
    func release(_ todo: String, lease: String) async throws { fatalError("Unexpected lock release") }
    func submit(_ draft: Draft) async throws { fatalError("Unexpected draft submission") }
}
