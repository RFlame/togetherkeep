import ImageIO
import XCTest

final class CollaborationTests: XCTestCase {
    private let endpoint = "http://127.0.0.1:8787"
    private let password = "simulator-test-password"
    private let ownerAvatar = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAIAAACQkWg2AAAAFklEQVR4nGM4oaFBEmIY1TCqYfhqAAB8MxgQ+Pjr0gAAAABJRU5ErkJggg=="
    private let guestAvatar = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAIAAACQkWg2AAAAFklEQVR4nGPQsDlBEmIY1TCqYfhqAADd5iwQT0c5hQAAAABJRU5ErkJggg=="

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
        for index in 1...3 {
            let collaborator = try await register("Other\(index)-\(suffix)")
            let next = try await request(path + "/invite", token: owner, body: [:])
            let nextCode = try XCTUnwrap(next["code"] as? String)
            _ = try await request("/join", token: collaborator, body: ["code": nextCode])
        }
        _ = try await request(path + "/items", token: owner, body: ["text": "Owner item", "requestId": UUID().uuidString])
        _ = try await request(path + "/items", token: guest, body: ["text": "Guest item", "requestId": UUID().uuidString])
        _ = try await request("/todos", token: guest, body: ["title": "Empty Board"])

        let app = launchApp()
        try login(app, username: guestName)
        try ensureCardMode(app)
        XCTAssertFalse(app.navigationBars["Todo 面板"].exists)
        let card = app.descendants(matching: .any)["todo.card." + title].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Todo 面板"].exists)
        let emptyCard = app.descendants(matching: .any)["todo.card.Empty Board"].firstMatch
        XCTAssertTrue(emptyCard.exists)
        XCTAssertNotEqual(card.frame.minX, emptyCard.frame.minX)
        let countLabel = "共 5 人"
        let accessibleCount = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", countLabel)).firstMatch
        XCTAssertTrue(accessibleCount.exists || card.label.contains(countLabel))
        XCTAssertFalse(app.staticTexts["协作人 · " + ownerName].exists)
        XCTAssertTrue(app.buttons["board.filter.归档"].exists)
        screenshot("01-board-collaborators")
        try tapFilter(app, "归档")
        XCTAssertTrue(app.staticTexts["暂无归档的 Todo"].exists)
        screenshot("01-archive-empty")
        try tapFilter(app, "全部")
        card.tap()
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["todo.deleteItem.Owner item"].exists)
        XCTAssertFalse(app.buttons["todo.deleteItem.Guest item"].exists)
        let ownerLock = try await request(path + "/lock", token: owner, body: [:])
        let ownerLease = try XCTUnwrap(ownerLock["lease"] as? String)
        // The competing lease is reported either by the read-only banner (the
        // app's poll saw the lease first, which also disables the title action)
        // or by the service's refusal (the request wins the race), so accept
        // both visible outcomes instead of depending on the poll order.
        let reported = app.staticTexts.matching(
            NSPredicate(format: "label BEGINSWITH %@", ownerName + "正在编辑")
        ).firstMatch
        try require(reported.waitForExistence(timeout: 10), "The competing lease should be reported")
        XCTAssertFalse(app.textFields["Todo 标题"].exists)
        let lockedTitle = app.buttons[title].firstMatch
        try waitUntil({ lockedTitle.exists && !lockedTitle.isEnabled }, timeout: 10,
                     "The detail should stop offering the title while another session holds the lease")
        screenshot("02-competing-title-lock")

        _ = try await request(path + "/unlock", token: owner, body: ["lease": ownerLease])
        try editTitle(app, assertingNoDeleteAction: true)
        app.buttons["取消"].tap()
        XCTAssertTrue(app.buttons["Todo 操作"].waitForExistence(timeout: 8))
        let afterCancel = try await request(path + "/lock", token: owner, body: [:])
        let leaseAfterCancel = try XCTUnwrap(afterCancel["lease"] as? String)
        _ = try await request(path + "/unlock", token: owner, body: ["lease": leaseAfterCancel])

        try editTitle(app)
        try typeTitle(app, appending: " updated", expecting: title + " updated")
        // Keep the iOS editor in front past the original lease's expiry.
        try await Task.sleep(for: .seconds(65))
        _ = try await request(path + "/lock", token: owner, body: [:], status: 423)
        XCTAssertTrue(app.textFields["Todo 标题"].exists)
        screenshot("03-editor-held-after-initial-expiry")
        let save = app.buttons["完成"]
        try require(save.waitForExistence(timeout: 8), "The editor should offer saving")
        try waitUntil({ save.isEnabled }, timeout: 10, "The editor should accept the save")
        save.tap()
        try require(app.navigationBars[title + " updated"].waitForExistence(timeout: 10), "The saved title should appear")
        screenshot("03-saved-title")
        let afterSave = try await request(path + "/lock", token: owner, body: [:])
        let leaseAfterSave = try XCTUnwrap(afterSave["lease"] as? String)
        _ = try await request(path + "/unlock", token: owner, body: ["lease": leaseAfterSave])

        try editTitle(app)
        try typeTitle(app, appending: " unsaved", expecting: title + " updated unsaved")
        app.terminate()
        try await Task.sleep(for: .seconds(65))
        let afterTermination = try await request(path + "/lock", token: owner, body: [:])
        let recoveredLease = try XCTUnwrap(afterTermination["lease"] as? String)
        _ = try await request(path + "/unlock", token: owner, body: ["lease": recoveredLease])
        app.launch()
        let savedCard = app.descendants(matching: .any)["todo.card." + title + " updated"].firstMatch
        XCTAssertTrue(savedCard.waitForExistence(timeout: 10))
        savedCard.tap()
        try editTitle(app)
        XCTAssertEqual(app.textFields["Todo 标题"].value as? String, title + " updated unsaved")
        screenshot("04-editor-after-lease-expiry")
        app.buttons["取消"].tap()
        app.buttons["放弃修改"].tap()
        let guestItem = app.buttons["todo.item.Guest item"]
        XCTAssertTrue(guestItem.waitForExistence(timeout: 8))
        // The swipe action is offered only while the board is synced and no
        // other session holds the lease; the item's check mark mirrors both.
        let guestCheck = app.buttons["完成 Guest item"]
        try waitUntil({ guestCheck.exists && guestCheck.isEnabled }, timeout: 10,
                     "The item should be actionable before the swipe")
        guestItem.swipeLeft()
        XCTAssertTrue(app.buttons["todo.deleteItem.Guest item"].waitForExistence(timeout: 8))
        app.buttons["todo.deleteItem.Guest item"].tap()
        app.sheets["删除此事项？"].buttons["删除事项"].tap()
        let removed = guestItem
        let removedPredicate = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: removed)
        await fulfillment(of: [removedPredicate], timeout: 8)
        screenshot("05-guest-deleted-own-item")
        let guestTokenState = try await request("/state", token: guest, method: "GET", body: nil)
        let guestTodos = try XCTUnwrap(guestTokenState["todos"] as? [[String: Any]])
        let sharedTodo = try XCTUnwrap(guestTodos.first { $0["id"] as? String == id })
        let guestItems = try XCTUnwrap(sharedTodo["items"] as? [[String: Any]])
        XCTAssertEqual(guestItems.compactMap { $0["text"] as? String }, ["Owner item"])

        app.navigationBars.firstMatch.buttons.firstMatch.tap()
        try logout(app)
        try login(app, username: ownerName)
        XCTAssertTrue(savedCard.waitForExistence(timeout: 10))
        savedCard.tap()
        XCTAssertTrue(app.buttons["todo.item.Owner item"].waitForExistence(timeout: 8))
        try tapToolbarMenu(app, button: app.buttons["Todo 操作"])
        app.buttons["删除 Todo"].tap()
        app.alerts["删除此 Todo？"].buttons["删除 Todo"].tap()
        XCTAssertTrue(app.staticTexts["暂无 Todo"].waitForExistence(timeout: 10))
        screenshot("06-owner-deleted-todo")
        try logout(app)
    }

    @MainActor
    func testDirectedInvitationAndPersonalArchive() async throws {
        continueAfterFailure = false
        let suffix = UUID().uuidString.prefix(8)
        let ownerName = "Sender-\(suffix)"
        let guestName = "Invitee-\(suffix)"
        let owner = try await register(ownerName)
        let guest = try await register(guestName)
        var probe = URLRequest(url: try XCTUnwrap(URL(string: endpoint + "/invites")))
        probe.setValue("Bearer " + guest, forHTTPHeaderField: "Authorization")
        let (_, response) = try await URLSession.shared.data(for: probe)
        let status = try XCTUnwrap((response as? HTTPURLResponse)?.statusCode)
        // The candidate backend ships with the contract; a missing endpoint is a
        // failure, not a skip, so an old backend can never silently pass.
        XCTAssertEqual(status, 200, "GET /invites must be served by the candidate backend, got HTTP \(status)")

        let guestProfile = try await profile(guest)
        let guestId = try XCTUnwrap(guestProfile["id"] as? String)
        // Distinct portraits keep the avatar groups on both ends visually comparable.
        _ = try await request("/me", token: owner, method: "PATCH", body: ["avatar": ownerAvatar])
        _ = try await request("/me", token: guest, method: "PATCH", body: ["avatar": guestAvatar])
        let title = "Directed Board"
        let receipt = try await request("/todos", token: owner, body: ["title": title, "invitees": [guestId]])
        let id = try XCTUnwrap(receipt["id"] as? String)
        _ = try await request("/todos/\(id)/items", token: owner, body: [
            "text": "Available upon acceptance", "requestId": UUID().uuidString
        ])

        let app = launchApp()
        try login(app, username: guestName)
        try ensureCardMode(app)
        let card = app.descendants(matching: .any)["todo.card." + title].firstMatch
        let banner = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "邀请你协作")).firstMatch
        try require(banner.waitForExistence(timeout: 10), "The guest should see the invitation banner")
        XCTAssertFalse(card.exists)
        screenshot("v1-r2-guest-pending-banner")
        banner.tap()
        try require(app.buttons["接受"].waitForExistence(timeout: 5), "The guest should see the invitation decision")
        XCTAssertFalse(app.staticTexts["Available upon acceptance"].exists)
        screenshot("v1-r2-guest-invite-detail")
        app.buttons["拒绝"].tap()
        try require(app.staticTexts["暂无协作邀请"].waitForExistence(timeout: 5), "Declining stays in the inbox")
        app.buttons["完成"].tap()
        let bannerGone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: banner)
        await fulfillment(of: [bannerGone], timeout: 10)
        XCTAssertFalse(card.exists)
        screenshot("v1-r2-guest-declined-banner-gone")
        try logout(app)

        try login(app, username: ownerName)
        try require(card.waitForExistence(timeout: 10), "The owner should see the invited board")
        card.tap()
        let membersButton = app.buttons["成员 · 1"]
        try require(membersButton.waitForExistence(timeout: 5), "The owner should be able to open the member list")
        membersButton.tap()
        try require(app.buttons["再次邀请"].waitForExistence(timeout: 8), "A declined invitation should offer a retry")
        XCTAssertTrue(app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "已拒绝")).firstMatch.exists)
        screenshot("v1-r2-owner-declined-member")
        app.buttons["再次邀请"].tap()
        let pendingAgain = app.buttons["撤回邀请"]
        try require(pendingAgain.waitForExistence(timeout: 8), "The retry should restore a pending invitation")
        XCTAssertFalse(app.buttons["再次邀请"].exists)
        screenshot("v1-r2-owner-reinvited-pending")
        app.buttons["完成"].tap()
        try require(app.navigationBars[title].waitForExistence(timeout: 5), "The member sheet should close")
        app.navigationBars[title].buttons.firstMatch.tap()
        try logout(app)

        try login(app, username: guestName)
        try require(banner.waitForExistence(timeout: 10), "The guest should receive the repeated invitation")
        screenshot("v1-r2-guest-reinvited-banner")
        banner.tap()
        try require(app.buttons["接受"].waitForExistence(timeout: 5), "The guest should be able to accept the retry")
        app.buttons["接受"].tap()
        try require(app.navigationBars[title].waitForExistence(timeout: 10), "Accepting opens the shared Todo")
        app.navigationBars[title].buttons.firstMatch.tap()
        try require(card.waitForExistence(timeout: 10), "The board should appear immediately after accepting")
        let countLabel = "共 2 人"
        let guestCount = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", countLabel)).firstMatch
        try require(guestCount.waitForExistence(timeout: 8), "The accepted board should show both members")
        let guestCreator = app.descendants(matching: .any)["todo.creator." + title].firstMatch
        try require(guestCreator.waitForExistence(timeout: 8), "The accepted board should show a creator line")
        XCTAssertTrue(guestCreator.label.contains("由 " + ownerName), "The creator line should name the owner")
        screenshot("v1-r2-guest-accepted")
        let guestMembers = try await memberSnapshot(id: id, token: guest)
        XCTAssertEqual(guestMembers.count, 2)
        try logout(app)

        try login(app, username: ownerName)
        try require(card.waitForExistence(timeout: 10), "The owner should see the shared board")
        let ownerCount = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", countLabel)).firstMatch
        try require(ownerCount.waitForExistence(timeout: 8), "The owner should see the same member count")
        let ownerCreator = app.descendants(matching: .any)["todo.creator." + title].firstMatch
        try require(ownerCreator.waitForExistence(timeout: 8), "The owner should see the same creator line")
        XCTAssertTrue(ownerCreator.label.contains("由 我"), "The owner should read the creator line as 「我」")
        screenshot("v1-r2-owner-accepted")
        let ownerMembers = try await memberSnapshot(id: id, token: owner)
        XCTAssertEqual(ownerMembers.map { $0["id"] as? String },
                       guestMembers.map { $0["id"] as? String },
                       "Both ends should see the same member order")
        XCTAssertEqual(Set(ownerMembers.compactMap { $0["avatarUrl"] as? String }).count, 2,
                       "Both accepted members should expose their avatar URLs")

        // The list row carries the long-press actions directly; the card's
        // navigation link is a child of the context-menu container.
        app.buttons["列表"].tap()
        let row = app.descendants(matching: .any)["todo.row." + title].firstMatch
        try require(row.waitForExistence(timeout: 8), "The shared board should appear in list mode")
        row.swipeLeft()
        app.buttons["删除"].tap()
        let deleteAlert = app.alerts["删除此 Todo？"]
        try require(deleteAlert.waitForExistence(timeout: 5), "Swiping must ask before deleting the board")
        deleteAlert.buttons["取消"].tap()
        try longPressMenu(app, on: row, menuItem: app.buttons["删除"], title: title)
        XCTAssertTrue(app.buttons["归档"].exists)
        screenshot("v1-r3-owner-context-menu")
        try tapMenuItem(app, "归档")
        let hidden = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: row)
        await fulfillment(of: [hidden], timeout: 8)
        try tapFilter(app, "归档")
        try require(row.waitForExistence(timeout: 8), "The archived board should move to the archive tab")
        screenshot("v1-r3-owner-archived-tab")
        row.tap()
        try require(app.buttons["取消归档"].waitForExistence(timeout: 8), "The archived detail should offer restoration")
        XCTAssertTrue(app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "已归档")).firstMatch.exists)
        screenshot("v1-r3-owner-archived-detail")
        app.navigationBars[title].buttons.firstMatch.tap()
        try logout(app)

        try login(app, username: guestName)
        try require(row.waitForExistence(timeout: 8), "The owner's archive should leave the guest's board visible")
        try tapFilter(app, "归档")
        XCTAssertTrue(app.staticTexts["暂无归档的 Todo"].waitForExistence(timeout: 8))
        screenshot("v1-r3-guest-archive-empty-personal")
        try tapFilter(app, "全部")
        try require(row.waitForExistence(timeout: 8), "The guest should return to the shared board")
        let collaborate = app.buttons["todo.menu.members"].firstMatch
        try longPressMenu(app, on: row, menuItem: collaborate, title: title)
        try require(collaborate.waitForExistence(timeout: 5), "A member should see the collaboration action")
        XCTAssertFalse(app.buttons["删除"].exists, "A non-creator must not see the delete action")
        screenshot("v1-r3-guest-context-menu-no-delete")
        collaborate.tap()
        try require(app.navigationBars["协作成员"].waitForExistence(timeout: 8), "The member list should open")
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", ownerName)).firstMatch.tap()
        try require(app.navigationBars["成员资料"].waitForExistence(timeout: 8), "An accepted member can view a collaborator")
        XCTAssertFalse(app.buttons["保存"].exists)
        app.navigationBars["成员资料"].buttons.firstMatch.tap()
        app.buttons["完成"].tap()
        app.buttons["卡片"].tap()
        try require(card.waitForExistence(timeout: 8), "The guest should return to card mode")
        let check = app.buttons["完成 Available upon acceptance"]
        try require(check.waitForExistence(timeout: 5), "The guest should retain permission to update the board")
        check.tap()
        try require(app.buttons["取消完成 Available upon acceptance"].waitForExistence(timeout: 8),
                    "The guest should be able to complete an item")
        screenshot("v1-r3-guest-checked-after-owner-archive")
        try logout(app)

        try login(app, username: ownerName)
        app.buttons["卡片"].tap()
        try tapFilter(app, "归档")
        try require(card.waitForExistence(timeout: 8), "The owner's archive should still hold the board")
        card.tap()
        try require(app.buttons["取消归档"].waitForExistence(timeout: 8), "The owner should be able to restore the board")
        app.buttons["取消归档"].tap()
        try require(card.waitForExistence(timeout: 10), "The restored board should return to the previous tab")
        XCTAssertTrue(app.buttons["board.filter.全部"].exists)
        screenshot("v1-r3-owner-unarchived")
        try logout(app)
    }

    @MainActor
    func testNewBoardInvitationFlow() async throws {
        continueAfterFailure = false
        let suffix = UUID().uuidString.prefix(8)
        let ownerName = "Creator-\(suffix)"
        let guestName = "NewInvitee-\(suffix)"
        let owner = try await register(ownerName)
        let guest = try await register(guestName)
        let guestProfile = try await profile(guest)
        let guestId = try XCTUnwrap(guestProfile["id"] as? String)

        // Seed an accepted collaboration so the guest is one of the creator's
        // recent collaborators and therefore selectable in the create sheet.
        let warmup = try await request("/todos", token: owner,
                                       body: ["title": "Warmup Board", "invitees": [guestId]])
        let warmupInvites = try XCTUnwrap(warmup["invites"] as? [[String: Any]])
        let warmupInvite = try XCTUnwrap(warmupInvites.first)
        let warmupInviteId = try XCTUnwrap(warmupInvite["id"] as? String)
        _ = try await request("/invites/\(warmupInviteId)/accept", token: guest, body: [:])

        let title = "Board Created With Invite"
        let app = launchApp()
        try login(app, username: ownerName)

        let newButton = app.buttons["新建 Todo"]
        try require(newButton.waitForExistence(timeout: 8), "The board should offer a new Todo action")
        newButton.tap()
        try require(app.navigationBars["新建 Todo"].waitForExistence(timeout: 8), "The create sheet should open")
        let titleField = app.textFields["例如：周末采购"]
        try require(titleField.waitForExistence(timeout: 8), "The create sheet should ask for a title")
        titleField.tap()
        titleField.typeText(title)

        app.buttons["最近协作人"].tap()
        try require(app.navigationBars["最近协作人"].waitForExistence(timeout: 8), "The collaborator picker should open")
        // Scope the row lookup to the picker: the board card behind the sheet
        // also mentions the invitee in its spoken collaboration label.
        let guestRowInCell = app.cells.containing(.staticText, identifier: guestName).firstMatch
        let guestRow: XCUIElement
        if guestRowInCell.waitForExistence(timeout: 5) {
            guestRow = guestRowInCell
        } else {
            let candidates = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", guestName))
            guestRow = candidates.allElementsBoundByIndex.first(where: { $0.isHittable }) ?? candidates.firstMatch
        }
        try require(guestRow.waitForExistence(timeout: 10), "A recent collaborator should be selectable")
        try require(guestRow.isHittable, "The collaborator row should be tappable, not hidden behind the sheet")
        screenshot("v1-b2-invite-picker")
        guestRow.tap()
        let pickerDone = app.buttons["完成 · 1 人"]
        try require(pickerDone.waitForExistence(timeout: 5),
                    "The picker footer should count the selected invitees live")
        screenshot("v1-b2-picker-selected-count")
        pickerDone.tap()

        let chip = app.buttons["移除 " + guestName]
        try require(chip.waitForExistence(timeout: 8), "The selected invitee should appear as a removable chip")
        screenshot("v1-b2-invite-chip")
        app.buttons["创建"].tap()

        let toast = app.staticTexts["已发送 1 个邀请，对方确认后加入"]
        try require(toast.waitForExistence(timeout: 8), "Creating with an invitee should confirm the sent invitation")
        screenshot("v1-b2-invite-sent-toast")

        try require(app.navigationBars[title].waitForExistence(timeout: 8), "The new board detail should open")
        let memberButton = app.buttons["成员 · 1"]
        try require(memberButton.waitForExistence(timeout: 8),
                    "The detail should show 成员 · 1 even while the only invitee is pending")
        screenshot("v1-b2-detail-member-count")
        memberButton.tap()
        try require(app.navigationBars["协作成员"].waitForExistence(timeout: 8), "The member list should open")
        try require(app.staticTexts["待确认"].waitForExistence(timeout: 8),
                    "The member list should show the pending invitation")
        XCTAssertTrue(app.staticTexts[guestName].exists, "The pending invitee should be listed by name")
        screenshot("v1-b2-invite-pending-member")

        // The server snapshot must agree: pending is not a member yet.
        let state = try await request("/state", token: owner, method: "GET", body: nil)
        let todos = try XCTUnwrap(state["todos"] as? [[String: Any]])
        let created = try XCTUnwrap(todos.first { ($0["title"] as? String) == title })
        let members = try XCTUnwrap(created["members"] as? [[String: Any]])
        XCTAssertEqual(members.count, 1, "A pending invitee must not count as a member yet")
        let invites = try XCTUnwrap(created["invites"] as? [[String: Any]])
        XCTAssertEqual(invites.first?["status"] as? String, "pending")
        XCTAssertEqual((invites.first?["invitee"] as? [String: Any])?["id"] as? String, guestId)

        app.buttons["完成"].tap()
        app.navigationBars[title].buttons.firstMatch.tap()
        try logout(app)
    }

    @MainActor
    func testAvatarGroupLayout() async throws {
        continueAfterFailure = false
        let suffix = UUID().uuidString.prefix(8)
        let ownerName = "RosterOwner-\(suffix)"
        let owner = try await register(ownerName)
        let board = try await request("/todos", token: owner, body: ["title": "Roster Board"])
        let id = try XCTUnwrap(board["id"] as? String)
        var collaboratorNames: [String] = []
        for index in 1...7 {
            let name = "Roster\(index)-\(suffix)"
            let collaborator = try await register(name)
            let invitation = try await request("/todos/\(id)/invite", token: owner, body: [:])
            _ = try await request("/join", token: collaborator,
                                  body: ["code": try XCTUnwrap(invitation["code"] as? String)])
            collaboratorNames.append(name)
        }

        let app = launchApp()
        try login(app, username: ownerName)
        try ensureCardMode(app)
        let card = app.descendants(matching: .any)["todo.card.Roster Board"].firstMatch
        try require(card.waitForExistence(timeout: 10), "The roster board should be visible")

        // The collaboration line keeps the join order in its spoken label even
        // when the avatars themselves shrink to fit the card width.
        let count = "共 8 人"
        let spoken = "协作成员：" + collaboratorNames.joined(separator: "、") + "，" + count
        let exact = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", spoken)).firstMatch
        let contained = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", spoken)).firstMatch
        try require(exact.waitForExistence(timeout: 10) || contained.exists,
                    "The avatar group should read every collaborator in join order with the full count")
        XCTAssertFalse(app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "仅自己")).firstMatch.exists,
                       "A shared board must not be announced as a personal one")
        screenshot("v1-b1-avatar-group-multi")
        try logout(app)
    }

    @MainActor
    func testCardLongPressActions() async throws {
        continueAfterFailure = false
        let suffix = UUID().uuidString.prefix(8)
        let ownerName = "PressOwner-\(suffix)"
        let owner = try await register(ownerName)
        let title = "Press Board"
        let board = try await request("/todos", token: owner, body: ["title": title])
        let id = try XCTUnwrap(board["id"] as? String)
        _ = try await request("/todos/\(id)/items", token: owner,
                              body: ["text": "First item", "requestId": UUID().uuidString])

        let app = launchApp()
        try login(app, username: ownerName)
        try ensureCardMode(app)
        let card = app.descendants(matching: .any)["todo.card." + title].firstMatch
        try require(card.waitForExistence(timeout: 10), "The board card should be visible")

        // Long-pressing the card highlights it in place and opens a bottom
        // action panel titled by the Todo, instead of the system context menu.
        card.press(forDuration: 1.2)
        let panel = app.sheets[title]
        try require(panel.waitForExistence(timeout: 5),
                    "Long-pressing the card should open the action panel titled by the Todo")
        XCTAssertTrue(panel.buttons["协作"].exists)
        XCTAssertTrue(panel.buttons["归档"].exists)
        XCTAssertTrue(panel.buttons["删除"].exists)
        XCTAssertFalse(app.navigationBars[title].exists, "The long press must not navigate into the detail")
        screenshot("card-longpress-action-panel")
        // The dialog exposes each action as nested accessibility nodes, and
        // the presentation settles a moment after the sheet itself appears.
        let collaborate = panel.buttons["协作"].firstMatch
        try require(collaborate.waitForExistence(timeout: 5), "The panel should offer the collaboration action")
        collaborate.tap()
        try require(app.navigationBars["协作成员"].waitForExistence(timeout: 8),
                    "The collaboration action should open the member list")
        app.buttons["完成"].tap()
        try require(card.waitForExistence(timeout: 8), "Closing the member list should return to the board")

        // Long-pressing the preview checkbox opens the same panel and must not
        // toggle the item when the finger lifts.
        let check = app.buttons["完成 First item"]
        try require(check.waitForExistence(timeout: 5), "The preview item should offer completion")
        check.press(forDuration: 1.2)
        try require(app.sheets[title].waitForExistence(timeout: 5),
                    "Long-pressing the checkbox should open the card action panel")
        // The anchored panel dismisses by tapping outside it, not via a cancel row.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.92)).tap()
        let panelGone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"),
                                                  object: app.sheets[title])
        await fulfillment(of: [panelGone], timeout: 5)
        XCTAssertTrue(app.buttons["完成 First item"].exists, "Releasing a long press must not toggle the item")

        // A normal tap still opens the detail.
        card.tap()
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5))
        app.navigationBars[title].buttons.firstMatch.tap()

        // List-mode rows carry the same long-press highlight and panel.
        app.buttons["列表"].tap()
        let row = app.descendants(matching: .any)["todo.row." + title].firstMatch
        try require(row.waitForExistence(timeout: 8), "The board should appear in list mode")
        row.press(forDuration: 1.2)
        try require(app.sheets[title].waitForExistence(timeout: 5),
                    "Long-pressing the row should open the action panel")
        XCTAssertTrue(app.sheets[title].buttons["归档"].firstMatch.exists)
        XCTAssertFalse(app.navigationBars[title].exists, "The row long press must not navigate")
        screenshot("row-longpress-action-panel")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.92)).tap()
        let rowPanelGone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"),
                                                     object: app.sheets[title])
        await fulfillment(of: [rowPanelGone], timeout: 5)
        row.tap()
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5),
                      "A normal row tap should still open the detail")
        app.navigationBars[title].buttons.firstMatch.tap()
        try logout(app)
    }

    @MainActor
    func testArchiveTargetsPressedCard() async throws {
        continueAfterFailure = false
        let suffix = UUID().uuidString.prefix(8)
        let ownerName = "TargetOwner-\(suffix)"
        let owner = try await register(ownerName)
        for title in ["Alpha Board", "Bravo Board", "Charlie Board"] {
            _ = try await request("/todos", token: owner, body: ["title": title])
        }

        let app = launchApp()
        try login(app, username: ownerName)
        try ensureCardMode(app)

        // Whichever card is pressed, the panel, the action and the archived list
        // must all be that card — never the first one on the board.
        let target = app.descendants(matching: .any)["todo.card.Charlie Board"].firstMatch
        try require(target.waitForExistence(timeout: 10), "The board should show every card")
        let archiveItem = app.sheets["Charlie Board"].buttons["归档"].firstMatch
        try longPressMenu(app, on: target, menuItem: archiveItem, title: "Charlie Board")
        try tapMenuItem(app, "归档")
        let hidden = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: target)
        await fulfillment(of: [hidden], timeout: 8)
        XCTAssertTrue(app.descendants(matching: .any)["todo.card.Alpha Board"].firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any)["todo.card.Bravo Board"].firstMatch.exists)
        let afterCard = try await archivedTitles(token: owner)
        XCTAssertEqual(afterCard, ["Charlie Board"], "Only the pressed card may be archived")

        // The same must hold for a list row that is not the first one.
        app.buttons["列表"].tap()
        let row = app.descendants(matching: .any)["todo.row.Bravo Board"].firstMatch
        try require(row.waitForExistence(timeout: 8), "The board should appear in list mode")
        let rowArchiveItem = app.sheets["Bravo Board"].buttons["归档"].firstMatch
        try longPressMenu(app, on: row, menuItem: rowArchiveItem, title: "Bravo Board")
        try tapMenuItem(app, "归档")
        let rowHidden = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: row)
        await fulfillment(of: [rowHidden], timeout: 8)
        let afterRow = try await archivedTitles(token: owner)
        XCTAssertEqual(afterRow.sorted(), ["Bravo Board", "Charlie Board"], "The pressed row must archive itself")
        try logout(app)
    }

    @MainActor
    func testCardCompactLayout() async throws {
        continueAfterFailure = false
        let suffix = UUID().uuidString.prefix(8)
        let ownerName = "CompactCard-\(suffix)"
        let owner = try await register(ownerName)
        let title = "Six Item Card"
        let board = try await request("/todos", token: owner, body: ["title": title])
        let id = try XCTUnwrap(board["id"] as? String)
        var itemTitles: [String] = []
        for index in 1...6 {
            let itemTitle = String(format: "Card item %02d", index)
            itemTitles.append(itemTitle)
            _ = try await request("/todos/\(id)/items", token: owner,
                                  body: ["text": itemTitle, "requestId": UUID().uuidString])
        }
        let exactTitle = "Exact Three Card"
        let exact = try await request("/todos", token: owner, body: ["title": exactTitle])
        let exactId = try XCTUnwrap(exact["id"] as? String)
        for index in 1...3 {
            _ = try await request("/todos/\(exactId)/items", token: owner,
                                  body: ["text": "Exact item \(index)", "requestId": UUID().uuidString])
        }

        let app = launchApp()
        try login(app, username: ownerName)
        try ensureCardMode(app)
        let card = app.descendants(matching: .any)["todo.card." + title].firstMatch
        try require(card.waitForExistence(timeout: 10), "The board card should be visible")

        // Three previews, and 「查看全部」 only beyond them.
        for itemTitle in itemTitles.prefix(3) {
            XCTAssertTrue(app.buttons["完成 " + itemTitle].exists, "The card should preview \(itemTitle)")
        }
        for itemTitle in itemTitles.dropFirst(3) {
            XCTAssertFalse(app.buttons["完成 " + itemTitle].exists, "\(itemTitle) belongs to the detail")
        }
        XCTAssertTrue(app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "查看全部 6 项")).firstMatch.exists)
        let exactCard = app.descendants(matching: .any)["todo.card." + exactTitle].firstMatch
        try require(exactCard.waitForExistence(timeout: 8), "The three-item card should be visible")
        XCTAssertFalse(app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "查看全部 3 项")).firstMatch.exists,
                       "A list of exactly three items needs no 「查看全部」")

        // The creator line reads 「由 我 … 创建」 for the signed-in creator.
        let creator = app.descendants(matching: .any)["todo.creator." + title].firstMatch
        try require(creator.waitForExistence(timeout: 5), "The card should show a creator line")
        XCTAssertTrue(creator.label.contains("由 我"),
                      "The creator line should read 「由 我 … 创建」, got \(creator.label)")

        // Preview rows are compact: consecutive checkboxes sit 34pt apart while
        // each keeps its own 44×44 hit area.
        let first = app.buttons["完成 " + itemTitles[0]]
        let second = app.buttons["完成 " + itemTitles[1]]
        try require(first.waitForExistence(timeout: 5) && second.exists, "Two preview rows should be visible")
        let pitch = second.frame.minY - first.frame.minY
        XCTAssertEqual(pitch, 34, accuracy: 3, "Preview rows should be 34pt apart, got \(pitch)")
        XCTAssertEqual(first.frame.height, 44, accuracy: 1, "The checkbox hit area must stay 44pt tall")
        screenshot("card-compact-layout")
        try logout(app)
    }

    @MainActor
    func testDetailCompactRows() async throws {
        continueAfterFailure = false
        let suffix = UUID().uuidString.prefix(8)
        let ownerName = "CompactOwner-\(suffix)"
        let owner = try await register(ownerName)
        let title = "Compact Board"
        let board = try await request("/todos", token: owner, body: ["title": title])
        let id = try XCTUnwrap(board["id"] as? String)
        var itemTitles: [String] = []
        for index in 1...12 {
            let itemTitle = String(format: "Compact item %02d", index)
            itemTitles.append(itemTitle)
            let text = itemTitle + "\n" +
                "A summary line that previously wrapped onto two caption lines and made every row much taller than needed"
            _ = try await request("/todos/\(id)/items", token: owner,
                                  body: ["text": text, "requestId": UUID().uuidString])
        }

        let app = launchApp()
        try login(app, username: ownerName)
        try ensureCardMode(app)
        let card = app.descendants(matching: .any)["todo.card." + title].firstMatch
        try require(card.waitForExistence(timeout: 10), "The board card should be visible")
        card.tap()
        try require(app.navigationBars[title].waitForExistence(timeout: 5), "The detail should open")
        let first = app.buttons["todo.item." + itemTitles[0]]
        try require(first.waitForExistence(timeout: 8), "The first item should be visible")
        screenshot("detail-compact-rows")

        // A single-line title plus a single-line summary keeps the row compact.
        try waitUntil({ first.frame.height > 0 && first.frame.height <= 46 }, timeout: 5,
                      "A compact item row should be at most 46pt tall, got \(first.frame.height)")
        let window = app.windows.firstMatch.frame
        let visible = itemTitles.filter { itemTitle in
            let row = app.buttons["todo.item." + itemTitle]
            return row.exists && row.frame.height > 0 && window.contains(row.frame)
        }
        XCTAssertGreaterThanOrEqual(visible.count, 10,
                                    "At least 10 of 12 compact rows should fit on one screen, got \(visible.count)")
        app.navigationBars[title].buttons.firstMatch.tap()
        try logout(app)
    }

    @MainActor
    func testItemOperationRecords() async throws {
        continueAfterFailure = false
        let suffix = UUID().uuidString.prefix(8)
        let ownerName = "RecordsOwner-\(suffix)"
        let guestName = "RecordsGuest-\(suffix)"
        let owner = try await register(ownerName)
        let guest = try await register(guestName)
        let title = "Records Board"
        let board = try await request("/todos", token: owner, body: ["title": title])
        let id = try XCTUnwrap(board["id"] as? String)
        let path = "/todos/\(id)"
        let invitation = try await request(path + "/invite", token: owner, body: [:])
        _ = try await request("/join", token: guest, body: ["code": try XCTUnwrap(invitation["code"] as? String)])
        let milkItem = try await request(path + "/items", token: owner,
                                         body: ["text": "Milk", "requestId": UUID().uuidString])
        let milk = try XCTUnwrap(milkItem["id"] as? String)
        let eggsItem = try await request(path + "/items", token: guest,
                                         body: ["text": "Eggs", "requestId": UUID().uuidString])
        let eggs = try XCTUnwrap(eggsItem["id"] as? String)
        // 牛奶由创建者勾选一次；鸡蛋由访客勾选后取消，共两条。重复同一状态不产生记录。
        _ = try await request(path + "/check", token: owner, body: ["itemId": milk, "done": true])
        _ = try await request(path + "/check", token: guest, body: ["itemId": eggs, "done": true])
        _ = try await request(path + "/check", token: guest, body: ["itemId": eggs, "done": false])
        _ = try await request(path + "/check", token: guest, body: ["itemId": eggs, "done": false])
        let history = try await request(path + "/records?itemId=" + eggs, token: guest, method: "GET", body: nil)
        let eggRecords = try XCTUnwrap(history["records"] as? [[String: Any]])
        XCTAssertEqual(eggRecords.count, 2, "Repeating a state must not add a record")
        let firstEgg = try XCTUnwrap(eggRecords.first?["id"] as? String)
        let latestEgg = try XCTUnwrap(eggRecords.last?["id"] as? String)

        let app = launchApp()
        try login(app, username: guestName)
        try ensureCardMode(app)
        let card = app.descendants(matching: .any)["todo.card." + title].firstMatch
        try require(card.waitForExistence(timeout: 10), "The board card should be visible")

        // 卡片上，每条有记录的事项下方显示「谁做了什么」。
        func labelled(_ text: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        }
        try require(labelled(ownerName + " 勾选").waitForExistence(timeout: 8), "The card should show who checked Milk")
        XCTAssertTrue(labelled(guestName + " 取消勾选").exists, "The card should show who unchecked Eggs")
        // 带操作记录的事项行高 44：相邻两个勾选热区相距 44pt。
        let eggsPreview = app.buttons["完成 Eggs"]
        let milkPreview = app.buttons["取消完成 Milk"]
        try require(eggsPreview.waitForExistence(timeout: 5) && milkPreview.exists, "Both preview rows should be visible")
        XCTAssertEqual(milkPreview.frame.minY - eggsPreview.frame.minY, 44, accuracy: 2,
                       "A preview row with a record should be 44pt tall")
        screenshot("records-card")

        card.tap()
        try require(app.navigationBars[title].waitForExistence(timeout: 5), "The detail should open")
        let latest = app.descendants(matching: .any)["todo.record.Eggs." + latestEgg].firstMatch
        try require(latest.waitForExistence(timeout: 8), "The detail should show the latest record of Eggs")
        XCTAssertTrue(latest.label.contains(guestName + "（我）") && latest.label.contains("取消勾选"),
                      "My own latest record should read 「…（我） 取消勾选 …」, got \(latest.label)")
        XCTAssertFalse(app.descendants(matching: .any)["todo.record.Eggs." + firstEgg].exists,
                       "Older records stay hidden until expanded")
        XCTAssertFalse(app.descendants(matching: .any)["todo.records.Milk"].exists,
                       "A single record needs no expand control")
        let toggle = app.descendants(matching: .any)["todo.records.Eggs"].firstMatch
        try require(toggle.waitForExistence(timeout: 5), "Two records should offer an expand control")
        XCTAssertTrue(toggle.label.contains("还有 1 条"), "The expand control should count hidden records, got \(toggle.label)")
        XCTAssertGreaterThanOrEqual(toggle.frame.height, 44, "The expand control needs a 44pt touch target")
        toggle.tap()
        let older = app.descendants(matching: .any)["todo.record.Eggs." + firstEgg].firstMatch
        try require(older.waitForExistence(timeout: 8), "Expanding should load the full history")
        XCTAssertTrue(older.label.contains(guestName + "（我）") && older.label.contains("勾选"))
        XCTAssertTrue(app.descendants(matching: .any)["todo.records.Eggs"].firstMatch.label.contains("收起"))
        screenshot("records-expanded")
        app.descendants(matching: .any)["todo.records.Eggs"].firstMatch.tap()
        try waitUntil({ !older.exists }, timeout: 8, "Collapsing should hide the older records")
        XCTAssertTrue(latest.exists, "The latest record stays visible after collapsing")

        // 在界面上取消勾选牛奶：牛奶的记录里出现访客的「取消勾选」，状态回到未完成。
        let milkCheck = app.buttons["取消完成 Milk"]
        try require(milkCheck.waitForExistence(timeout: 8) && milkCheck.isEnabled, "Milk should be actionable")
        milkCheck.tap()
        let milkRecord = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "todo.record.Milk.", guestName + "（我） 取消勾选"
        )).firstMatch
        try require(milkRecord.waitForExistence(timeout: 10), "Checking in the UI should record the actor")
        let state = try await request("/state", token: guest, method: "GET", body: nil)
        let todos = try XCTUnwrap(state["todos"] as? [[String: Any]])
        let items = try XCTUnwrap(todos.first { $0["id"] as? String == id }?["items"] as? [[String: Any]])
        let milkState = try XCTUnwrap(items.first { $0["id"] as? String == milk })
        XCTAssertEqual(milkState["recordCount"] as? Int, 2)
        XCTAssertEqual(milkState["done"] as? Bool, false)
        screenshot("records-after-check")
        app.navigationBars[title].buttons.firstMatch.tap()
        try logout(app)
    }

    private func memberSnapshot(id: String, token: String) async throws -> [[String: Any]] {
        let state = try await request("/state", token: token, method: "GET", body: nil)
        let todos = try XCTUnwrap(state["todos"] as? [[String: Any]])
        let todo = try XCTUnwrap(todos.first { $0["id"] as? String == id })
        return try XCTUnwrap(todo["members"] as? [[String: Any]])
    }

    @MainActor
    func testStaleTitleConflict() async throws {
        continueAfterFailure = false
        let suffix = UUID().uuidString.prefix(8)
        let owner = try await register("ConflictOwner-\(suffix)")
        let guestName = "ConflictGuest-\(suffix)"
        let guest = try await register(guestName)
        let originalTitle = "Conflict Board"
        let board = try await request("/todos", token: owner, body: ["title": originalTitle])
        let id = try XCTUnwrap(board["id"] as? String)
        let path = "/todos/\(id)"
        let invitation = try await request(path + "/invite", token: owner, body: [:])
        _ = try await request("/join", token: guest, body: ["code": try XCTUnwrap(invitation["code"] as? String)])

        let app = launchApp()
        try login(app, username: guestName)
        try ensureCardMode(app)
        let initialCard = app.descendants(matching: .any)["todo.card." + originalTitle].firstMatch
        try require(initialCard.waitForExistence(timeout: 10), "The original card should be visible")
        initialCard.tap()
        try editTitle(app)
        try typeTitle(app, appending: " local draft", expecting: originalTitle + " local draft")
        app.terminate()
        try await Task.sleep(for: .seconds(65))

        let remoteTitle = "Title changed elsewhere"
        let acquired = try await request(path + "/lock", token: owner, body: [:])
        let lease = try XCTUnwrap(acquired["lease"] as? String)
        let acquiredTodo = try XCTUnwrap(acquired["todo"] as? [String: Any])
        let staleVersion = try XCTUnwrap(acquiredTodo["titleVersion"] as? Int)
        _ = try await request(path + "/edit-title", token: owner, body: [
            "title": remoteTitle, "version": staleVersion, "lease": lease, "requestId": UUID().uuidString
        ])

        let newerLease = try await request(path + "/lock", token: guest, body: [:])
        let guestLease = try XCTUnwrap(newerLease["lease"] as? String)
        let staleResponse = try await request(path + "/edit-title", token: guest, body: [
            "title": originalTitle + " local draft", "version": staleVersion,
            "lease": guestLease, "requestId": UUID().uuidString
        ], status: 409)
        XCTAssertEqual(staleResponse["error"] as? String, "标题已更新，请查看最新版并确认草稿")
        _ = try await request(path + "/unlock", token: guest, body: ["lease": guestLease])

        app.launch()
        let remoteCard = app.descendants(matching: .any)["todo.card." + remoteTitle].firstMatch
        try require(remoteCard.waitForExistence(timeout: 10), "The newer server title should be visible")
        remoteCard.tap()
        // A stale draft reopens straight into the conflict form, which replaces
        // the title editor instead of disabling its save button.
        try tapToolbarMenu(app, button: app.buttons["Todo 操作"])
        let titleAction = app.buttons["编辑标题"]
        try require(titleAction.waitForExistence(timeout: 5), "The Todo menu should offer editing the title")
        try waitUntil({ titleAction.isEnabled }, timeout: 10, "The title action should be enabled")
        titleAction.tap()
        try require(app.navigationBars["标题冲突"].waitForExistence(timeout: 8),
                    "The stale draft should show a version conflict")
        XCTAssertTrue(app.staticTexts[remoteTitle].exists)
        XCTAssertTrue(app.staticTexts[originalTitle + " local draft"].exists)
        XCTAssertFalse(app.buttons["完成"].exists)
        screenshot("title-conflict-before-accepting-version")
        let keepDraft = app.buttons["保存我的草稿"]
        try require(keepDraft.waitForExistence(timeout: 8), "The conflict form should offer saving the local draft")
        keepDraft.tap()
        try require(app.navigationBars[originalTitle + " local draft"].waitForExistence(timeout: 10),
                    "Saving after accepting the new version should update the detail title")
        screenshot("title-conflict-resolved")
        app.navigationBars.firstMatch.buttons.firstMatch.tap()
        try logout(app)
    }

    @MainActor
    func testOwnProfile() async throws {
        continueAfterFailure = false
        let username = "Profile-\(UUID().uuidString.prefix(8))"
        let token = try await register(username)
        let legacy = try await profile(token)
        XCTAssertEqual(legacy["name"] as? String, username)
        XCTAssertTrue(legacy["avatar"] is NSNull)
        XCTAssertTrue(legacy["gender"] is NSNull)
        let avatar = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+gLJ0AAAAASUVORK5CYII="
        _ = try await request("/me", token: token, method: "PATCH", body: ["avatar": avatar])

        let app = launchApp()
        try login(app, username: username)
        try openProfile(app)
        app.textFields["昵称"].tap()
        app.textFields["昵称"].typeText(" Cancelled")
        app.buttons["取消"].tap()
        let cancelled = try await profile(token)
        XCTAssertEqual(cancelled["name"] as? String, username)
        XCTAssertTrue(cancelled["avatar"] as? String == avatar, "Cancelling should preserve the saved avatar")

        try openProfile(app)
        app.textFields["昵称"].tap()
        app.textFields["昵称"].typeText(String(repeating: "x", count: 45))
        app.buttons["保存"].tap()
        XCTAssertTrue(app.staticTexts["姓名为空或超过长度限制"].waitForExistence(timeout: 8))
        let rejected = try await profile(token)
        XCTAssertEqual(rejected["name"] as? String, username)
        XCTAssertTrue(rejected["avatar"] as? String == avatar, "A rejected update should preserve the saved avatar")
        app.buttons["取消"].tap()

        try openProfile(app)
        app.buttons["移除头像"].tap()
        let genderPicker = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "性别")).firstMatch
        try require(genderPicker.waitForExistence(timeout: 8), "The gender picker should exist")
        genderPicker.tap()
        let femaleRow = app.cells.containing(.button, identifier: "女").firstMatch
        try require(femaleRow.waitForExistence(timeout: 8), "The female option should appear in the gender menu")
        screenshot("profile-gender-menu")
        try tapCenter(app, element: femaleRow)
        app.textFields["昵称"].tap()
        app.textFields["昵称"].typeText(" Saved")
        app.buttons["保存"].tap()
        let dismissed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"), object: app.textFields["昵称"]
        )
        await fulfillment(of: [dismissed], timeout: 10)
        XCTAssertTrue(boardMenu(in: app).waitForExistence(timeout: 10))
        let saved = try await profile(token)
        XCTAssertEqual(saved["name"] as? String, username + " Saved")
        XCTAssertEqual(saved["gender"] as? String, "female")
        XCTAssertTrue(saved["avatar"] is NSNull)

        let other = try await register("Other-\(UUID().uuidString.prefix(8))")
        let userID = try XCTUnwrap(saved["id"] as? String)
        _ = try await request("/me", token: other, method: "PATCH", body: ["userId": userID, "name": "Changed"], status: 400)
        let protected = try await profile(token)
        XCTAssertEqual(protected["name"] as? String, username + " Saved")
        try logout(app)
        try login(app, username: username)
        try openProfile(app)
        XCTAssertEqual(app.textFields["昵称"].value as? String, username + " Saved")
        XCTAssertTrue(genderPicker.label.contains("女") || (genderPicker.value as? String) == "女")
        XCTAssertFalse(app.buttons["移除头像"].exists)
        screenshot("profile-after-relogin")
        app.buttons["取消"].tap()
        try logout(app)
    }

    @MainActor
    func testAvatarUpload() async throws {
        continueAfterFailure = false
        let username = "Avatar-\(UUID().uuidString.prefix(8))"
        let token = try await register(username)
        let app = launchApp()
        try login(app, username: username)
        try openProfile(app)
        app.buttons["更换头像"].tap()
        try await pickFixturePhoto(in: app)
        let beforeUpload = try await profile(token)
        XCTAssertTrue(beforeUpload["avatar"] is NSNull)
        screenshot("profile-selected-avatar")
        app.buttons["保存"].tap()
        let uploadedDismissal = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"), object: app.textFields["昵称"]
        )
        await fulfillment(of: [uploadedDismissal], timeout: 12)

        let uploaded = try await profile(token)
        let avatarURL = try XCTUnwrap(uploaded["avatar"] as? String)
        let jpegPrefix = "data:image/jpeg;base64,"
        try require(avatarURL.hasPrefix(jpegPrefix), "The client should upload a JPEG data URL")
        let jpeg = try XCTUnwrap(Data(base64Encoded: String(avatarURL.dropFirst(jpegPrefix.count))))
        let image = try XCTUnwrap(CGImageSourceCreateWithData(jpeg as CFData, nil))
        let metadata = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [String: Any])
        let width = try XCTUnwrap(metadata[kCGImagePropertyPixelWidth as String] as? Int)
        let height = try XCTUnwrap(metadata[kCGImagePropertyPixelHeight as String] as? Int)
        XCTAssertTrue([256, 512].contains(width))
        XCTAssertEqual(width * 3, height * 4)
        XCTAssertLessThanOrEqual(jpeg.count, 256 * 1024)
        let decoded = try XCTUnwrap(CGImageSourceCreateImageAtIndex(image, 0, nil))
        XCTAssertTrue(matchesAvatarFixture(decoded), "The uploaded image should contain the orange disk on navy")
        print("Stored avatar: \(width)x\(height) JPEG, \(jpeg.count) bytes")

        try logout(app)
        try login(app, username: username)
        try openProfile(app)
        try require(app.buttons["移除头像"].exists, "The uploaded avatar should be present after login")
        let afterPhotoLogin = try await profile(token)
        XCTAssertTrue(afterPhotoLogin["avatar"] as? String == avatarURL, "The saved avatar should survive login")
        screenshot("profile-uploaded-avatar-after-relogin")
        app.buttons["取消"].tap()
        try logout(app)
    }

    @MainActor
    private func pickFixturePhoto(in app: XCUIApplication) async throws {
        // The system photo picker runs out of process. Match the visible fixture
        // from the screen because its accessibility snapshots can disappear.
        let deadline = ContinuousClock.now + .seconds(150)
        let selected = app.buttons["移除头像"]
        let confirm = app.buttons["Add"]
        let readError = app.staticTexts["无法读取这张照片，请选择另一张"]
        var taps = 0
        while ContinuousClock.now < deadline {
            if selected.exists { return }
            if readError.exists {
                screenshot("profile-photo-read-error")
                try require(false, "The selected image could not be read")
            }
            let shot = XCUIScreen.main.screenshot()
            if let image = shot.image.cgImage, let center = avatarFixtureLocation(in: image) {
                taps += 1
                screenshot("profile-photo-picker-attempt-\(taps)", shot: shot)
                app.coordinate(withNormalizedOffset: center).tap()
                if confirm.exists { confirm.tap() }
                if selected.waitForExistence(timeout: 3) { return }
            }
            try await Task.sleep(for: .seconds(1))
        }
        screenshot("profile-photo-picker-unavailable")
        XCTFail("The orange fixture did not appear in the avatar draft after \(taps) picker taps")
        throw SmokeError.missingUI
    }

    private func avatarFixtureLocation(in image: CGImage) -> CGVector? {
        let width = image.width
        let height = image.height
        let tile = width / 3
        for y in stride(from: height / 5, to: height * 3 / 4, by: tile / 10) {
            for column in 0..<3 {
                let x = column * tile
                let region = CGRect(x: x + 4, y: y + 4, width: tile - 8, height: tile - 8)
                if let thumbnail = image.cropping(to: region), matchesAvatarFixture(thumbnail) {
                    return CGVector(dx: CGFloat(region.midX) / CGFloat(width),
                                    dy: CGFloat(region.midY) / CGFloat(height))
                }
            }
        }
        return nil
    }

    private func matchesAvatarFixture(_ image: CGImage) -> Bool {
        let side = 5
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        return pixels.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(
                data: bytes.baseAddress, width: side, height: side, bitsPerComponent: 8,
                bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(side), height: CGFloat(side)))
            let center = (2 * side + 2) * 4
            return Int(bytes[center]) > Int(bytes[center + 2]) + 50 && Int(bytes[2]) > Int(bytes[0]) + 30
        }
    }

    @MainActor
    private func editTitle(_ app: XCUIApplication, assertingNoDeleteAction: Bool = false) throws {
        // The action stays disabled while the app still reports another
        // session's lease or an unsynced board, so wait for its next poll
        // instead of tapping a control that silently ignores the tap.
        try waitUntil({
            !app.staticTexts.matching(NSPredicate(
                format: "label CONTAINS %@ AND label != %@", "正在编辑", "你正在编辑"
            )).firstMatch.exists
                && !app.staticTexts["等待同步 · 正在重试"].exists
        }, timeout: 12, "The app should stop reporting the competing lease")
        try tapToolbarMenu(app, button: app.buttons["Todo 操作"])
        let action = app.buttons["编辑标题"]
        try require(action.waitForExistence(timeout: 5), "The Todo menu should offer editing the title")
        if assertingNoDeleteAction {
            XCTAssertFalse(app.buttons["删除 Todo"].exists, "A non-creator must not see the delete action")
        }
        try require(action.isEnabled, "The title action should be enabled once the lease is free")
        action.tap()
        try require(app.textFields["Todo 标题"].waitForExistence(timeout: 8), "The title editor should open")
    }

    @MainActor
    private func login(_ app: XCUIApplication, username: String) throws {
        let address = app.textFields["服务地址"]
        let account = boardMenu(in: app)
        if !address.exists, account.waitForExistence(timeout: 8) {
            screenshot("startup-restored-account")
            try logout(app)
        }
        try require(address.waitForExistence(timeout: 15), "A new sign-in must start on the login screen")
        if let previous = address.value as? String, previous != endpoint {
            address.tap()
            address.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: previous.count))
            address.typeText(endpoint)
        }
        app.textFields["用户名"].tap()
        app.textFields["用户名"].typeText(username)
        app.secureTextFields["密码"].tap()
        app.secureTextFields["密码"].typeText(password)
        let submit = app.buttons["login.submit"]
        submit.tap()
        if !account.waitForExistence(timeout: 15), app.staticTexts["The request timed out."].exists {
            print("Simulator sign-in request timed out; retrying once")
            submit.tap()
        }
        guard account.waitForExistence(timeout: 15) else {
            screenshot("login-failure")
            XCTFail("Unable to open the board after login. UI hierarchy:\n\(app.debugDescription)")
            throw SmokeError.loginFailed
        }
        dismissSavePasswordPrompt(app)
    }

    @MainActor
    private func dismissSavePasswordPrompt(_ app: XCUIApplication, timeout: TimeInterval = 15) {
        // The system save-password sheet appears asynchronously after sign-in and
        // blocks board controls. Poll for it and decline, without saving anything.
        let notNow = app.buttons["Not Now"]
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if notNow.exists && notNow.isHittable {
                notNow.tap()
                return
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
    }

    private enum SmokeError: Error { case loginFailed, missingUI }

    @MainActor
    private func launchApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-service.endpoint", endpoint]
        app.launch()
        return app
    }

    @MainActor
    private func openProfile(_ app: XCUIApplication) throws {
        try openAccountMenu(app)
        try tapMenuItem(app, "个人资料")
        if !app.textFields["昵称"].waitForExistence(timeout: 8) {
            if !app.buttons["个人资料"].exists { try openAccountMenu(app) }
            try tapMenuItem(app, "个人资料")
        }
        try require(app.textFields["昵称"].waitForExistence(timeout: 8), "The profile editor should open")
    }

    @MainActor
    private func logout(_ app: XCUIApplication) throws {
        for _ in 0..<3 {
            if !app.buttons["退出登录"].exists {
                try openAccountMenu(app)
            }
            try tapMenuItem(app, "退出登录")
            let confirmation = app.alerts["退出登录？"].buttons["退出登录"]
            if confirmation.waitForExistence(timeout: 3) { confirmation.tap() }
            if app.textFields["用户名"].waitForExistence(timeout: 8) { return }
            // A system sheet can swallow the menu action; decline it and retry.
            dismissSavePasswordPrompt(app, timeout: 2)
        }
        screenshot("logout-failure")
        XCTFail("The login screen should return. UI hierarchy:\n\(app.debugDescription)")
        throw SmokeError.missingUI
    }

    @MainActor
    private func boardMenu(in app: XCUIApplication) -> XCUIElement {
        app.navigationBars.buttons.matching(NSPredicate(
            format: "identifier IN %@", ["board.account", "OverflowBarButtonItem"]
        )).firstMatch
    }

    @MainActor
    private func openAccountMenu(_ app: XCUIApplication) throws {
        let button = boardMenu(in: app)
        let fromOverflow = button.exists && button.identifier == "OverflowBarButtonItem"
        try tapToolbarMenu(app, button: button)
        if fromOverflow {
            screenshot("account-toolbar-overflow")
        }
        if !app.buttons["退出登录"].exists {
            let submenu = app.buttons["账户与加入协作"]
            try require(submenu.waitForExistence(timeout: 5), "More should contain the account actions")
            try tapMenuItem(app, "账户与加入协作")
        }
        try require(app.buttons["退出登录"].waitForExistence(timeout: 5), "The account menu should contain sign out")
        if fromOverflow {
            screenshot("account-actions-from-overflow")
        }
    }

    @MainActor
    private func longPressMenu(_ app: XCUIApplication, on element: XCUIElement,
                               menuItem: XCUIElement, title: String) throws {
        // Let the list transition settle first: a synthesized press delivered
        // while the row is still moving can complete as a tap and push the
        // detail screen instead of opening the context menu.
        for attempt in 0..<2 {
            Thread.sleep(forTimeInterval: 0.6)
            element.press(forDuration: 1.2)
            if menuItem.waitForExistence(timeout: 5) { return }
            if app.navigationBars[title].exists {
                // Known XCUITest race (a long press delivered as a tap): back
                // out and retry once. The menu action still has to appear, so
                // the acceptance assertion is unchanged.
                screenshot("context-menu-navigation-race-\(attempt)")
                app.navigationBars[title].buttons.firstMatch.tap()
                _ = element.waitForExistence(timeout: 8)
                continue
            }
            break
        }
        try require(menuItem.waitForExistence(timeout: 5),
                    "The long-press menu should expose the expected action")
    }

    @MainActor
    private func tapMenuItem(_ app: XCUIApplication, _ label: String) throws {
        // The board's own filter segment lives in the List's collection view,
        // so an anchored action panel must be searched in sheets first.
        let inSheet = app.sheets.buttons[label].firstMatch
        let inMenu = app.collectionViews.buttons[label].firstMatch
        let item: XCUIElement
        if inSheet.waitForExistence(timeout: 2) {
            item = inSheet
        } else if inMenu.exists {
            item = inMenu
        } else {
            let matches = app.buttons.matching(NSPredicate(format: "label == %@", label))
            try require(matches.firstMatch.waitForExistence(timeout: 3), "The menu should contain \(label)")
            // hittable is an element property, not a valid XCUIElementQuery key path.
            item = matches.allElementsBoundByIndex.first(where: { $0.isHittable }) ?? matches.firstMatch
        }
        // SwiftUI menus accept the action tap only after their presentation settles.
        Thread.sleep(forTimeInterval: 0.6)
        try waitUntil({ item.isHittable }, timeout: 5, "The menu item \(label) should be tappable")
        item.tap()
    }

    @MainActor
    private func tapToolbarMenu(_ app: XCUIApplication, button: XCUIElement) throws {
        try require(button.waitForExistence(timeout: 8), "The toolbar menu should exist")
        // SwiftUI toolbar menus may expose bounds even when XCTest cannot resolve a hit point.
        try tapCenter(app, element: button)
    }

    @MainActor
    private func tapCenter(_ app: XCUIApplication, element: XCUIElement) throws {
        let window = app.windows.firstMatch
        let frame = element.frame
        try require(!frame.isEmpty && window.frame.contains(frame), "The control should be on screen")
        let center = CGVector(dx: frame.midX - window.frame.minX, dy: frame.midY - window.frame.minY)
        window.coordinate(withNormalizedOffset: .zero).withOffset(center).tap()
    }

    /// Typing races the app's draft persistence when the test kills or leaves
    /// the editor right away: the last keystrokes may never reach the app, and
    /// the draft comes back truncated. Make sure the editor holds the full text
    /// before the test moves on.
    @MainActor
    private func typeTitle(_ app: XCUIApplication, appending suffix: String, expecting expected: String) throws {
        let field = app.textFields["Todo 标题"]
        try require(field.waitForExistence(timeout: 8), "The title editor should be open")
        field.typeText(suffix)
        try waitUntil({ (field.value as? String) == expected }, timeout: 5,
                     "The title editor should hold \"\(expected)\"")
    }

    /// The board remembers the last display mode on the device through a global
    /// AppStorage key, so it survives accounts, launches and earlier tests.
    /// A test that asserts cards has to ask for them instead of assuming the
    /// default; the switch is idempotent.
    @MainActor
    private func ensureCardMode(_ app: XCUIApplication) throws {
        let cards = app.buttons["卡片"]
        try require(cards.waitForExistence(timeout: 8), "The board should offer the card mode")
        cards.tap()
    }

    /// The filter segments carry their own identifiers so the 「归档」 filter and
    /// the 「归档」 panel action can never be confused.
    @MainActor
    private func tapFilter(_ app: XCUIApplication, _ name: String) throws {
        let filter = app.buttons["board.filter." + name]
        try require(filter.waitForExistence(timeout: 8), "The board should offer the \(name) filter")
        filter.tap()
    }

    private func archivedTitles(token: String) async throws -> [String] {
        let state = try await request("/state", token: token, method: "GET", body: nil)
        let todos = try XCTUnwrap(state["todos"] as? [[String: Any]])
        return todos.filter { ($0["archivedByMe"] as? Bool) == true }.compactMap { $0["title"] as? String }
    }

    @MainActor
    private func waitUntil(_ condition: () -> Bool, timeout: TimeInterval, _ message: String) throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return }
            Thread.sleep(forTimeInterval: 0.5)
        }
        try require(condition(), message)
    }

    private func require(_ condition: @autoclosure () -> Bool, _ message: String) throws {
        guard condition() else {
            XCTFail(message)
            throw SmokeError.missingUI
        }
    }

    @MainActor
    private func screenshot(_ name: String, shot: XCUIScreenshot? = nil) {
        let attachment = XCTAttachment(screenshot: shot ?? XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func register(_ username: String) async throws -> String {
        let receipt = try await request("/register", body: ["username": username, "password": password])
        return try XCTUnwrap(receipt["token"] as? String)
    }

    private func profile(_ token: String) async throws -> [String: Any] {
        let receipt = try await request("/me", token: token, method: "GET", body: nil)
        return try XCTUnwrap(receipt["user"] as? [String: Any])
    }

    private func request(
        _ path: String, token: String? = nil, method: String = "POST", body: [String: Any]?, status expectedStatus: Int = 200
    ) async throws -> [String: Any] {
        var request = URLRequest(url: try XCTUnwrap(URL(string: endpoint + path)))
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        if let body { request.httpBody = try JSONSerialization.data(withJSONObject: body) }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = try XCTUnwrap((response as? HTTPURLResponse)?.statusCode)
        XCTAssertEqual(status, expectedStatus, "\(method) \(path) returned HTTP \(status)")
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
}
