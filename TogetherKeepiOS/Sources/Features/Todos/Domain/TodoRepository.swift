import Foundation

struct Member: Codable, Identifiable, Equatable {
    let id: String
    private let storedName: String?
    let avatar: String?
    let gender: String?
    var joinedAt: Int64? = nil
    var avatarUrl: String? = nil
    var name: String { storedName ?? "" }
    var readableName: String {
        let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return label.isEmpty ? "未命名成员" : label
    }
    enum CodingKeys: String, CodingKey { case id, storedName = "name", avatar, gender, joinedAt, avatarUrl }
    init(id: String, name: String, avatar: String? = nil, gender: String? = nil) {
        self.id = id
        storedName = name
        self.avatar = avatar
        self.gender = gender
    }
}

/// 事项的一次操作记录：谁在什么时候勾选或取消勾选。
struct CheckRecord: Codable, Identifiable, Equatable {
    let id: String
    let actorId: String
    let actorName: String
    /// `check` 或 `uncheck`；服务端若增加新的动作，客户端按未知动作处理。
    let action: String
    let at: Int64

    var checked: Bool { action == "check" }
    var actionLabel: String {
        switch action {
        case "check": return "勾选"
        case "uncheck": return "取消勾选"
        default: return "操作"
        }
    }
}

struct TodoItem: Codable, Identifiable, Equatable {
    let id: String
    let text: String
    var done: Bool
    let version: Int
    let createdAt: Int64?
    let creatorId: String?
    /// 最近一条操作记录；没有记录、或服务尚不支持记录时为空。
    let lastRecord: CheckRecord?
    /// 该事项的操作记录总条数；服务尚不支持记录时为 0。
    let recordCount: Int

    enum CodingKeys: String, CodingKey { case id, text, done, version, createdAt, creatorId, lastRecord, recordCount }

    init(id: String, text: String, done: Bool, version: Int, createdAt: Int64? = nil, creatorId: String? = nil,
         lastRecord: CheckRecord? = nil, recordCount: Int = 0) {
        self.id = id
        self.text = text
        self.done = done
        self.version = version
        self.createdAt = createdAt
        self.creatorId = creatorId
        self.lastRecord = lastRecord
        self.recordCount = recordCount
    }

    /// 旧服务和旧缓存没有记录字段：按「没有记录」处理，而不是让整张面板解码失败。
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        text = try container.decode(String.self, forKey: .text)
        done = try container.decode(Bool.self, forKey: .done)
        version = try container.decode(Int.self, forKey: .version)
        createdAt = try container.decodeIfPresent(Int64.self, forKey: .createdAt)
        creatorId = try container.decodeIfPresent(String.self, forKey: .creatorId)
        lastRecord = try container.decodeIfPresent(CheckRecord.self, forKey: .lastRecord)
        recordCount = try container.decodeIfPresent(Int.self, forKey: .recordCount) ?? 0
    }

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
    var archivedByMe: Bool? = nil
    var archivedAt: Int64? = nil
    var creator: Member? = nil
    var invites: [SentInvitation] = []
    /// 服务给出的归属：`personal` 或 `standalone`；旧服务和旧缓存没有这个字段。
    var scopeKind: String? = nil

    enum CodingKeys: String, CodingKey {
        case id, title, ownerId, members, items, lock, createdAt, titleVersion, archivedByMe, archivedAt, creator, invites
        case scopeKind
    }

    var isArchived: Bool { archivedByMe == true }
    /// 清单创建者的账号 id；`ownerId` 缺失或为空时回落到契约里的 `creator`。
    var creatorId: String? {
        if let ownerId, !ownerId.isEmpty { return ownerId }
        return creator?.id
    }
    var owner: Member? { creator ?? members.first { $0.id == ownerId } }
    var collaborators: [Member] {
        members.filter { $0.id != (ownerId ?? creator?.id) }
    }
    /// 是否归为单独共享：服务给了 `scopeKind` 就以它为准（首次邀请或生成码后永久为
    /// `standalone`，不会转回个人），否则回落到「成员多于一人」。
    var shared: Bool {
        if let scopeKind { return scopeKind == "standalone" }
        return members.count > 1
    }
    var progress: String { "\(items.filter(\.done).count)/\(items.count)" }
    var readOnly: Bool { lock?.mine == false }
}

extension Todo {
    /// Collaboration fields that older backends and cached snapshots may omit
    /// decode to their "before the v1 contract" defaults instead of failing the
    /// whole board. In particular `invites` defaults to an empty array.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        ownerId = try container.decodeIfPresent(String.self, forKey: .ownerId)
        members = try container.decode([Member].self, forKey: .members)
        items = try container.decodeIfPresent([TodoItem].self, forKey: .items) ?? []
        lock = try container.decodeIfPresent(EditLock.self, forKey: .lock)
        createdAt = try container.decodeIfPresent(Int64.self, forKey: .createdAt)
        titleVersion = try container.decodeIfPresent(Int.self, forKey: .titleVersion)
        archivedByMe = try container.decodeIfPresent(Bool.self, forKey: .archivedByMe)
        archivedAt = try container.decodeIfPresent(Int64.self, forKey: .archivedAt)
        creator = try container.decodeIfPresent(Member.self, forKey: .creator)
        invites = try container.decodeIfPresent([SentInvitation].self, forKey: .invites) ?? []
        scopeKind = try container.decodeIfPresent(String.self, forKey: .scopeKind)
    }
}

enum InvitationStatus: String, Codable, CaseIterable {
    case pending, declined, expired

    var label: String {
        switch self {
        case .pending: return "待接受"
        case .declined: return "已拒绝"
        case .expired: return "已过期"
        }
    }
}

struct SentInvitation: Codable, Identifiable, Equatable {
    let id: String
    let invitee: Member
    let status: InvitationStatus
    let expiresAt: Int64

    var currentStatus: InvitationStatus {
        status == .pending && Double(expiresAt) <= Date().timeIntervalSince1970 * 1_000 ? .expired : status
    }
}

struct IncomingInvitation: Decodable, Identifiable {
    struct Summary: Decodable { let id: String; let title: String }
    let id: String
    let todo: Summary
    let inviter: Member
    let expiresAt: Int64

    var isExpired: Bool { Double(expiresAt) <= Date().timeIntervalSince1970 * 1_000 }
}

/// 「查看邀请」拿到的只读预览；请求本身不消耗邀请码。
struct InvitePreview: Decodable, Equatable {
    struct TodoSummary: Decodable, Equatable {
        let id: String
        let title: String
    }

    struct Inviter: Decodable, Equatable {
        let id: String
        private let storedName: String?
        let avatarUrl: String?
        var name: String { storedName ?? "" }
        var readableName: String {
            let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
            return label.isEmpty ? "未命名成员" : label
        }
        enum CodingKeys: String, CodingKey { case id, storedName = "name", avatarUrl }
    }

    let kind: String
    let todo: TodoSummary
    let inviter: Inviter
    /// 到期时间，毫秒。
    let expiresAt: Int64
    let scope: String
    let alreadyMember: Bool
}

struct TodoCreation: Decodable {
    let id: String
    let invites: [SentInvitation]?
}

struct RecentCollaborator: Decodable {
    let user: Member
    let lastCollaboratedAt: Int64?

    private enum CodingKeys: String, CodingKey { case lastCollaboratedAt }
    init(from decoder: Decoder) throws {
        user = try Member(from: decoder)
        lastCollaboratedAt = try decoder.container(keyedBy: CodingKeys.self).decodeIfPresent(Int64.self, forKey: .lastCollaboratedAt)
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
    var code: String? = nil
    var invalidUserIds: [String] = []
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
    func memberProfile(_ id: String) async throws -> Member
    func updateProfile(original: Member, name: String, avatar: String?, gender: String?) async throws -> Member
    func create(_ title: String, inviting ids: [String]) async throws -> TodoCreation
    func recentCollaborators() async throws -> [RecentCollaborator]
    func incomingInvitations() async throws -> [IncomingInvitation]
    func respond(to invitation: String, accept: Bool) async throws
    func withdraw(_ invitation: String, from todo: String) async throws
    func sendInvitation(to target: String, byUsername: Bool, for todo: String) async throws -> SentInvitation
    func setArchived(_ archived: Bool, todo: String) async throws -> Bool
    func avatarData(for member: Member) async throws -> Data?
    func archiveOrigin(for todo: String) -> String?
    func storeArchiveOrigin(_ origin: String?, for todo: String)
    /// 只读预览邀请码对应的清单；无效、过期或已使用时抛出服务端的错误。
    func previewInvite(_ code: String) async throws -> InvitePreview
    func join(_ code: String) async throws -> String
    func invite(_ todo: String) async throws -> String
    func remove(_ member: String, from todo: String) async throws
    func delete(_ todo: String, item: String?) async throws
    func acquire(_ todo: String) async throws -> Lease
    func renew(_ todo: String, lease: String) async throws
    func release(_ todo: String, lease: String) async throws
    func submit(_ draft: Draft) async throws
    func check(_ todo: String, item: String, done: Bool) async throws
    func records(_ todo: String, item: String) async throws -> [CheckRecord]
    func cachedBoard() -> [Todo]
    func cache(_ todos: [Todo])
    func drafts() -> [String: Draft]
    func store(_ drafts: [String: Draft])
}
