import Foundation
import Security

@MainActor
final class ServiceTodoRepository: TodoRepository {
    private let defaults = UserDefaults.standard
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()
    private let network: URLSession
    private var pendingCreation: (title: String, requestId: String)?
    private(set) var session: Session?
    var endpoint: String {
        get { defaults.string(forKey: "service.endpoint") ?? "https://service-dprkqbfy.sealosbja.site" }
        set { defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "service.endpoint") }
    }

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10
        network = URLSession(configuration: config)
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
        if update == errSecItemNotFound {
            query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            query[kSecValueData as String] = data
            guard SecItemAdd(query as CFDictionary, nil) == errSecSuccess else {
                throw ServiceError(status: 0, message: "无法将登录凭证保存到钥匙串")
            }
        } else if update != errSecSuccess {
            throw ServiceError(status: 0, message: "无法更新登录凭证")
        }
        session = receipt
        pendingCreation = nil
    }

    func signOut() {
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
        _ path: String, body: [String: Any]? = nil, authenticated: Bool = true, method: String = "POST"
    ) async throws -> T {
        guard let base = URL(string: endpoint), ["http", "https"].contains(base.scheme?.lowercased()), base.host != nil,
              base.user == nil, base.password == nil, base.query == nil, base.fragment == nil else {
            throw ServiceError(status: 0, message: "请输入有效的 HTTP 或 HTTPS 服务地址")
        }
        let url = base.appendingPathComponent(String(path.dropFirst()))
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
            throw ServiceError(status: status, message: json?["error"] as? String ?? "服务返回错误（\(status)）")
        }
        return try decoder.decode(T.self, from: data)
    }

    func profile() async throws -> Member {
        let response: ProfileResponse = try await request("/me")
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

    func create(_ title: String) async throws -> String {
        let requestId = (pendingCreation?.title == title ? pendingCreation?.requestId : nil) ?? UUID().uuidString
        pendingCreation = (title, requestId)
        let receipt: ItemID = try await request("/todos", body: ["title": title, "requestId": requestId])
        pendingCreation = nil
        return receipt.id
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
