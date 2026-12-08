import Foundation

struct Member: Codable, Identifiable, Equatable {
    let id: String
    private let storedName: String?
    let avatar: String?
    let gender: String?
    var name: String { storedName ?? "" }
    var readableName: String {
        let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return label.isEmpty ? "未命名成员" : label
    }
    enum CodingKeys: String, CodingKey { case id, storedName = "name", avatar, gender }
    init(id: String, name: String, avatar: String? = nil, gender: String? = nil) {
        self.id = id
        storedName = name
        self.avatar = avatar
        self.gender = gender
    }
}

struct TodoItem: Codable, Identifiable, Equatable {
    let id: String
    let text: String
    let done: Bool
    let version: Int
    let createdAt: Int64?
    let creatorId: String?

    var title: String { text.components(separatedBy: .newlines).first ?? text }
    var summary: String { text.components(separatedBy: .newlines).dropFirst().first ?? "" }
}

struct EditLock: Codable, Equatable {
    let userId: String
    let name: String
    let mine: Bool
}

struct Todo: Codable, Identifiable, Equatable {
    let id: String
    let title: String
    let ownerId: String?
    let members: [Member]
    var items: [TodoItem]
    let lock: EditLock?
    let createdAt: Int64?
    let titleVersion: Int?

    var shared: Bool { members.count > 1 }
    var progress: String { "\(items.filter(\.done).count)/\(items.count)" }
    var readOnly: Bool { lock?.mine == false }
    func collaborators(viewer: String?) -> String {
        members.filter { $0.id != viewer }.map(\.readableName).joined(separator: "、")
    }
}

struct BoardState: Codable {
    let user: Member
    let todos: [Todo]
}

struct Session: Codable {
    let token: String
    let user: Member
}

struct Lease: Decodable { let lease: String; let todo: Todo }
struct ItemID: Decodable { let id: String }
struct Invitation: Decodable { let code: String }
struct Acknowledged: Decodable {}
struct ProfileResponse: Decodable { let user: Member }

struct Draft: Codable, Identifiable {
    // Local draft key. Item IDs issued by the service are UUIDs.
    static let titleKey = "title"
    let todoId: String
    let itemId: String?
    var version: Int?
    var text: String
    var requestId = UUID().uuidString
    var submitted = false
    var submittedLease: String?
    var id: String { Self.key(todoId, itemId) }
    var isTitle: Bool { itemId == Self.titleKey }

    static func key(_ todo: String, _ item: String?) -> String { todo + "/" + (item ?? "new") }
}

struct ServiceError: LocalizedError {
    let status: Int
    let message: String
    var errorDescription: String? { message }
}

@MainActor
protocol TodoRepository: AnyObject {
    var endpoint: String { get set }
    var session: Session? { get }
    func signIn(username: String, password: String, registering: Bool) async throws
    func signOut()
    func snapshot() async throws -> BoardState
    func profile() async throws -> Member
    func updateProfile(original: Member, name: String, avatar: String?, gender: String?) async throws -> Member
    func create(_ title: String) async throws -> String
    func join(_ code: String) async throws -> String
    func invite(_ todo: String) async throws -> String
    func remove(_ member: String, from todo: String) async throws
    func delete(_ todo: String, item: String?) async throws
    func acquire(_ todo: String) async throws -> Lease
    func renew(_ todo: String, lease: String) async throws
    func release(_ todo: String, lease: String) async throws
    func submit(_ draft: Draft) async throws
    func check(_ todo: String, item: String, done: Bool) async throws
    func cachedBoard() -> [Todo]
    func cache(_ todos: [Todo])
    func drafts() -> [String: Draft]
    func store(_ drafts: [String: Draft])
}
