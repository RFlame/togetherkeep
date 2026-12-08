import XCTest

final class CollaborationTests: XCTestCase {
    private let endpoint = "http://127.0.0.1:8787"
    private let password = "simulator-test-password"

    @MainActor
    func testTodoCollaboration() async throws {
        continueAfterFailure = false
        let suffix = UUID().uuidString.prefix(8)
        let ownerName = "Owner-\(suffix)"
        let guestName = "Guest-\(suffix)"
        let owner = try await register(ownerName)
        let guest = try await register(guestName)
        let title = "Shared Board"
        let board = try await request("/todos", token: owner, body: ["title": title])
        let id = try XCTUnwrap(board["id"] as? String)
        let path = "/todos/\(id)"
        let invitation = try await request(path + "/invite", token: owner, body: [:])
        let code = try XCTUnwrap(invitation["code"] as? String)
        _ = try await request("/join", token: guest, body: ["code": code])
        _ = try await request(path + "/items", token: owner, body: ["text": "Owner item", "requestId": UUID().uuidString])
        _ = try await request(path + "/items", token: guest, body: ["text": "Guest item", "requestId": UUID().uuidString])
        let ownerLock = try await request(path + "/lock", token: owner, body: [:])
        let ownerLease = try XCTUnwrap(ownerLock["lease"] as? String)

        let app = XCUIApplication()
        app.launch()
        login(app, username: guestName)
        XCTAssertFalse(app.navigationBars["Todo 面板"].exists)
        let card = app.descendants(matching: .any)["todo.card." + title].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["协作人 · " + ownerName].exists || card.label.contains(ownerName))
        screenshot("01-board-collaborators")
        card.tap()
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["todo.deleteItem.Owner item"].exists)
        XCTAssertTrue(app.buttons["todo.deleteItem.Guest item"].exists)
        app.buttons["Todo 操作"].tap()
        XCTAssertFalse(app.buttons["删除 Todo"].exists)
        app.buttons["编辑标题"].tap()
        XCTAssertTrue(app.buttons["Todo 操作"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.textFields["Todo 标题"].exists)
        screenshot("02-competing-title-lock")

        _ = try await request(path + "/unlock", token: owner, body: ["lease": ownerLease])
        editTitle(app)
        app.buttons["取消"].tap()
        XCTAssertTrue(app.buttons["Todo 操作"].waitForExistence(timeout: 8))
        let afterCancel = try await request(path + "/lock", token: owner, body: [:])
        let leaseAfterCancel = try XCTUnwrap(afterCancel["lease"] as? String)
        _ = try await request(path + "/unlock", token: owner, body: ["lease": leaseAfterCancel])

        editTitle(app)
        app.textFields["Todo 标题"].typeText(" updated")
        app.buttons["完成"].tap()
        XCTAssertTrue(app.navigationBars[title + " updated"].waitForExistence(timeout: 10))
        screenshot("03-saved-title")
        let afterSave = try await request(path + "/lock", token: owner, body: [:])
        let leaseAfterSave = try XCTUnwrap(afterSave["lease"] as? String)
        _ = try await request(path + "/unlock", token: owner, body: ["lease": leaseAfterSave])

        editTitle(app)
        app.terminate()
        try await Task.sleep(for: .seconds(65))
        let afterTermination = try await request(path + "/lock", token: owner, body: [:])
        let recoveredLease = try XCTUnwrap(afterTermination["lease"] as? String)
        _ = try await request(path + "/unlock", token: owner, body: ["lease": recoveredLease])
        app.launch()
        let savedCard = app.descendants(matching: .any)["todo.card." + title + " updated"].firstMatch
        XCTAssertTrue(savedCard.waitForExistence(timeout: 10))
        savedCard.tap()
        editTitle(app)
        screenshot("04-editor-after-lease-expiry")
        app.buttons["取消"].tap()
        XCTAssertTrue(app.buttons["todo.deleteItem.Guest item"].waitForExistence(timeout: 8))
        app.buttons["todo.deleteItem.Guest item"].tap()
        app.buttons["删除事项"].tap()
        let removed = app.buttons["todo.deleteItem.Guest item"]
        let removedPredicate = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: removed)
        await fulfillment(of: [removedPredicate], timeout: 8)
        screenshot("05-guest-deleted-own-item")
    }

    @MainActor
    private func editTitle(_ app: XCUIApplication) {
        app.buttons["Todo 操作"].tap()
        app.buttons["编辑标题"].tap()
        XCTAssertTrue(app.textFields["Todo 标题"].waitForExistence(timeout: 8))
    }

    @MainActor
    private func login(_ app: XCUIApplication, username: String) {
        let address = app.textFields["服务地址"]
        XCTAssertTrue(address.waitForExistence(timeout: 8))
        address.tap()
        if let previous = address.value as? String, previous != endpoint {
            address.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: previous.count))
            address.typeText(endpoint)
        }
        app.textFields["用户名"].tap()
        app.textFields["用户名"].typeText(username)
        app.secureTextFields["密码"].tap()
        app.secureTextFields["密码"].typeText(password)
        app.buttons["登录"].tap()
        XCTAssertTrue(app.buttons["board.account"].waitForExistence(timeout: 10))
    }

    @MainActor
    private func screenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func register(_ username: String) async throws -> String {
        let receipt = try await request("/register", body: ["username": username, "password": password])
        return try XCTUnwrap(receipt["token"] as? String)
    }

    private func request(_ path: String, token: String? = nil, body: [String: Any]) async throws -> [String: Any] {
        var request = URLRequest(url: try XCTUnwrap(URL(string: endpoint + path)))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = try XCTUnwrap((response as? HTTPURLResponse)?.statusCode)
        XCTAssertEqual(status, 200, "\(path): \(String(decoding: data, as: UTF8.self))")
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
}
