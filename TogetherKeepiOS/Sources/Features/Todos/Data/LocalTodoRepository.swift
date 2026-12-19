import Foundation
import Security

@MainActor
final class ServiceTodoRepository: TodoRepository {
    private let defaults = UserDefaults.standard
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()
    private let network: URLSession
    private let avatarNetwork: URLSession
    private var pendingCreation: (title: String, invitees: [String], requestId: String)?
    private(set) var session: Session?
    var endpoint: String {
        get { defaults.string(forKey: "service.endpoint") ?? "https://service-dprkqbfy.sealosbja.site" }
        set { defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "service.endpoint") }
    }

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        network = URLSession(configuration: config)
        let images = URLSessionConfiguration.default
        images.timeoutIntervalForRequest = 10
        images.urlCache = URLCache(memoryCapacity: 8 * 1024 * 1024, diskCapacity: 32 * 1024 * 1024,
                                   diskPath: "togetherkeep-avatars")
        images.httpCookieStorage = nil
        avatarNetwork = URLSession(configuration: images)
        session = try? decoder.decode(Session.self, from: credential())
    }

    private var keychainQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.togetherkeep.ios.session", kSecAttrAccount as String: endpoint]
    }

    private func credential() throws -> Data {
        var query = keychainQuery
        query[kSecReturnData as String] = true
        var value: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &value) == errSecSuccess, let data = value as? Data else {
            throw ServiceError(status: 401, message: "请登录")
        }
        return data
    }

    func signIn(username: String, password: String, registering: Bool) async throws {
        let receipt: Session = try await request(registering ? "/register" : "/login", body: ["username": username, "password": password], authenticated: false)
        var query = keychainQuery
        let data = try encoder.encode(receipt)
        let update = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if update != errSecSuccess {
            // 旧条目更新不了（不存在，或由另一份构建写入）时删掉重建，而不是让登录失败。
            SecItemDelete(query as CFDictionary)
            query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            query[kSecValueData as String] = data
            guard SecItemAdd(query as CFDictionary, nil) == errSecSuccess else {
                throw ServiceError(status: 0, message: "无法将登录凭证保存到钥匙串")
            }
        }
        session = receipt
        pendingCreation = nil
    }

    func signOut() {
        avatarNetwork.configuration.urlCache?.removeAllCachedResponses()
        if let token = session?.token, let url = URL(string: endpoint)?.appendingPathComponent("logout") {
            var revoke = URLRequest(url: url)
            revoke.httpMethod = "POST"
            revoke.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
            revoke.setValue("application/json", forHTTPHeaderField: "Content-Type")
            revoke.httpBody = Data("{}".utf8)
            network.dataTask(with: revoke).resume()
        }
        SecItemDelete(keychainQuery as CFDictionary)
        session = nil
        pendingCreation = nil
    }

    private func request<T: Decodable>(
        _ path: String, body: [String: Any]? = nil, authenticated: Bool = true, method: String = "POST",
        query: [URLQueryItem]? = nil
    ) async throws -> T {
        guard let base = URL(string: endpoint), ["http", "https"].contains(base.scheme?.lowercased()), base.host != nil,
              base.user == nil, base.password == nil, base.query == nil, base.fragment == nil else {
            throw ServiceError(status: 0, message: "请输入有效的 HTTP 或 HTTPS 服务地址")
        }
        var url = base.appendingPathComponent(String(path.dropFirst()))
        if let query, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            components.queryItems = query
            url = components.url ?? url
        }
        var request = URLRequest(url: url)
        if authenticated {
            guard let token = session?.token else { throw ServiceError(status: 401, message: "请重新登录") }
            request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.httpMethod = method
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body, options: .withoutEscapingSlashes)
        }
        let (data, response) = try await network.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            throw ServiceError(status: status, message: json?["error"] as? String ?? "服务返回错误（\(status)）",
                               code: json?["code"] as? String,
                               invalidUserIds: json?["invalidUserIds"] as? [String] ?? [])
        }
        return try decoder.decode(T.self, from: data)
    }

    func profile() async throws -> Member {
        let response: ProfileResponse = try await request("/me")
        return response.user
    }

    func memberProfile(_ id: String) async throws -> Member {
        let response: ProfileResponse = try await request("/users/\(id)/profile")
        return response.user
    }

    func updateProfile(original: Member, name: String, avatar: String?, gender: String?) async throws -> Member {
        var changes: [String: Any] = [:]
        if name != original.name { changes["name"] = name }
        if avatar != original.avatar { changes["avatar"] = avatar as Any? ?? NSNull() }
        if gender != original.gender { changes["gender"] = gender as Any? ?? NSNull() }
        guard !changes.isEmpty else { return original }
        let response: ProfileResponse = try await request("/me", body: changes, method: "PATCH")
        return response.user
    }

    func snapshot() async throws -> BoardState { try await request("/state") }

    // Collaboration, invitation and archive contract v1.
    func create(_ title: String, inviting ids: [String]) async throws -> TodoCreation {
        let invitees = ids.sorted()
        let matchingRetry = pendingCreation?.title == title && pendingCreation?.invitees == invitees
        let requestId = (matchingRetry ? pendingCreation?.requestId : nil) ?? UUID().uuidString
        pendingCreation = (title, invitees, requestId)
        var body: [String: Any] = ["title": title, "requestId": requestId]
        if !invitees.isEmpty { body["invitees"] = invitees }
        let receipt: TodoCreation = try await request("/todos", body: body)
        if !invitees.isEmpty && receipt.invites == nil {
            throw ServiceError(status: 0, message: "服务未返回协作邀请")
        }
        pendingCreation = nil
        return receipt
    }

    private struct RecentResponse: Decodable { let collaborators: [RecentCollaborator] }
    private struct InboxResponse: Decodable { let invites: [IncomingInvitation] }
    private struct SentResponse: Decodable { let invite: SentInvitation }
    private struct ArchiveResponse: Decodable { let archivedByMe: Bool }
    private struct RecordsResponse: Decodable { let records: [CheckRecord] }

    func recentCollaborators() async throws -> [RecentCollaborator] {
        let response: RecentResponse = try await request("/collaborators/recent")
        return response.collaborators
    }

    func incomingInvitations() async throws -> [IncomingInvitation] {
        let response: InboxResponse = try await request("/invites")
        return response.invites
    }

    func respond(to invitation: String, accept: Bool) async throws {
        let action = accept ? "accept" : "decline"
        let _: Acknowledged = try await request("/invites/\(invitation)/\(action)", body: [:])
    }

    func withdraw(_ invitation: String, from todo: String) async throws {
        let _: Acknowledged = try await request("/todos/\(todo)/invites/\(invitation)/withdraw", body: [:])
    }

    func sendInvitation(to target: String, byUsername: Bool, for todo: String) async throws -> SentInvitation {
        let key = byUsername ? "username" : "userId"
        let response: SentResponse = try await request("/todos/\(todo)/invites", body: [key: target])
        return response.invite
    }

    func setArchived(_ archived: Bool, todo: String) async throws -> Bool {
        let action = archived ? "archive" : "unarchive"
        let response: ArchiveResponse = try await request("/todos/\(todo)/\(action)", body: [:])
        return response.archivedByMe
    }

    func avatarData(for member: Member) async throws -> Data? {
        guard let path = member.avatarUrl, path == "/users/\(member.id)/avatar",
              let token = session?.token, let base = URL(string: endpoint) else { return nil }
        var request = URLRequest(url: base.appendingPathComponent(String(path.dropFirst())))
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        let (data, response) = try await avatarNetwork.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200, session?.token == token else { return nil }
        return data
    }

    func archiveOrigin(for todo: String) -> String? {
        defaults.string(forKey: storageKey("archive-origin." + todo))
    }

    func storeArchiveOrigin(_ origin: String?, for todo: String) {
        defaults.set(origin, forKey: storageKey("archive-origin." + todo))
    }

    func previewInvite(_ code: String) async throws -> InvitePreview {
        try await request("/invites/preview", body: ["code": code])
    }

    func join(_ code: String) async throws -> String {
        let receipt: ItemID = try await request("/join", body: ["code": code])
        return receipt.id
    }

    func invite(_ todo: String) async throws -> String {
        let receipt: Invitation = try await request("/todos/\(todo)/invite", body: [:])
        return receipt.code
    }

    func remove(_ member: String, from todo: String) async throws {
        let _: Acknowledged = try await request("/todos/\(todo)/remove-member", body: ["userId": member])
    }

    func delete(_ todo: String, item: String?) async throws {
        let action = item == nil ? "delete" : "delete-item"
        var body = ["requestId": "\(action):\(todo):\(item ?? "")"]
        body["itemId"] = item
        let _: Acknowledged = try await request("/todos/\(todo)/\(action)", body: body)
    }

    func acquire(_ todo: String) async throws -> Lease { try await request("/todos/\(todo)/lock", body: [:]) }

    func renew(_ todo: String, lease: String) async throws {
        let _: Acknowledged = try await request("/todos/\(todo)/renew", body: ["lease": lease])
    }

    func release(_ todo: String, lease: String) async throws {
        let _: Acknowledged = try await request("/todos/\(todo)/unlock", body: ["lease": lease])
    }

    func check(_ todo: String, item: String, done: Bool) async throws {
        let _: Acknowledged = try await request("/todos/\(todo)/check", body: ["itemId": item, "done": done])
    }

    func records(_ todo: String, item: String) async throws -> [CheckRecord] {
        let response: RecordsResponse = try await request("/todos/\(todo)/records", query: [URLQueryItem(name: "itemId", value: item)])
        return response.records
    }

    func submit(_ draft: Draft) async throws {
        var body: [String: Any] = [draft.isTitle ? "title" : "text": draft.text, "requestId": draft.requestId]
        if let itemId = draft.itemId {
            guard let lease = draft.submittedLease, let version = draft.version else {
                throw ServiceError(status: 409, message: "请重新获取编辑权限")
            }
            if !draft.isTitle { body["itemId"] = itemId }
            body["lease"] = lease
            body["version"] = version
            let action = draft.isTitle ? "edit-title" : "edit"
            let _: Acknowledged = try await request("/todos/\(draft.todoId)/\(action)", body: body)
        } else {
            let _: ItemID = try await request("/todos/\(draft.todoId)/items", body: body)
        }
    }

    private func storageKey(_ label: String) -> String {
        "tk.\(endpoint).\(session?.user.id ?? "").\(label)"
    }

    func cachedBoard() -> [Todo] {
        defaults.data(forKey: storageKey("board")).flatMap { try? decoder.decode([Todo].self, from: $0) } ?? []
    }
    func cache(_ todos: [Todo]) { defaults.set(try? encoder.encode(todos), forKey: storageKey("board")) }
    func drafts() -> [String: Draft] {
        defaults.data(forKey: storageKey("drafts")).flatMap { try? decoder.decode([String: Draft].self, from: $0) } ?? [:]
    }
    func store(_ drafts: [String: Draft]) { defaults.set(try? encoder.encode(drafts), forKey: storageKey("drafts")) }
}
