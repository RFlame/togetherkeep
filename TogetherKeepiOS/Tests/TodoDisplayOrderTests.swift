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
        expectIDs(mixed.previewItems, ["first-open", "second-open", "third-open"],
                  "preview keeps the display order up to three")
        let six = todo("six", [item("a"), item("b"), item("c"), item("d"), item("e"), item("f")])
        expectIDs(six.previewItems, ["a", "b", "c"], "a card previews at most three items")

        model.filter = .personal
        expectIDs(model.visibleTodos, [mixed.id, personalComplete.id], "personal filter")
        model.filter = .shared
        expectIDs(model.visibleTodos, [empty.id, sharedOpen.id, complete.id], "shared filter")

        repository.rejectArchive = true
        await model.toggleArchive(sharedOpen)
        precondition(model.error == "操作失败，请重试" && model.todo(sharedOpen.id)?.isArchived == false)
        repository.rejectArchive = false
        await model.toggleArchive(sharedOpen)
        expectIDs(model.visibleTodos, [empty.id, complete.id], "archive leaves shared")
        model.filter = .archived
        expectIDs(model.visibleTodos, [sharedOpen.id], "archive tab")
        await model.toggleArchive(try unwrap(model.todo(sharedOpen.id)))
        precondition(model.filter == .shared && model.todo(sharedOpen.id)?.isArchived == false)

        await model.toggle(sharedOpen, sharedOpen.items[0])
        expectIDs(model.visibleTodos, [empty.id, complete.id, sharedOpen.id], "checking the final item moves its Todo")
        let checked = try unwrap(model.todo(sharedOpen.id))
        await model.toggle(checked, checked.items[0])
        expectIDs(model.visibleTodos, [empty.id, sharedOpen.id, complete.id], "undoing a check restores grouping")
        precondition(repository.checkValues == [true, false], "check and undo must use the repository")
        repository.onCheck = {
            precondition(model.todo(sharedOpen.id)?.isComplete == true, "show the new state before the write completes")
            precondition(repository.cachedBoard().first { $0.id == sharedOpen.id }?.isComplete == false,
                         "pending writes must never enter the offline cache")
            throw ServiceError(status: 423, message: "清单已锁定")
        }
        await model.toggle(sharedOpen, sharedOpen.items[0])
        precondition(model.todo(sharedOpen.id)?.isComplete == false && model.error == "清单已锁定")
        repository.onCheck = nil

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

        precondition(!model.canDelete(nil) && !model.canDelete(collaborator.id) && model.canDelete(owner.id))
        precondition(complete.collaborators.map(\.id) == [collaborator.id])

        let roster: Todo = decodeFixture([
            "id": "roster", "title": "Roster", "ownerId": owner.id, "items": [],
            "creator": ["id": owner.id, "name": owner.name],
            "members": [
                ["id": owner.id, "name": owner.name],
                ["id": "legacy", "name": "Legacy", "joinedAt": NSNull()],
                ["id": "first", "name": "First", "joinedAt": 1000],
                ["id": "second", "name": "Second", "joinedAt": 2000],
                ["id": "third", "name": "Third", "joinedAt": 3000]
            ],
            "invites": [[
                "id": "pending", "invitee": ["id": "future", "name": "Future"], "status": "pending",
                "expiresAt": Int64(Date().timeIntervalSince1970 * 1000) + 60_000
            ]],
            "archivedByMe": true
        ])
        precondition(roster.owner?.id == owner.id && roster.members.count == 5)
        expectIDs(roster.collaborators, ["legacy", "first", "second", "third"], "authoritative join order")
        precondition(roster.invites.first?.currentStatus == .pending && roster.isArchived)

        // N2: an old backend, or a snapshot cached before the v1 contract, may
        // omit `invites` (and other collaboration-only fields). Decoding must
        // default them instead of failing the whole board.
        let legacyRoster: Todo = decodeFixture([
            "id": "legacy-roster", "title": "Legacy", "ownerId": owner.id,
            "members": [["id": owner.id, "name": owner.name]]
        ])
        precondition(legacyRoster.invites.isEmpty, "a missing invites field must default to an empty array")
        precondition(legacyRoster.items.isEmpty && legacyRoster.creator == nil && legacyRoster.archivedByMe == nil)

        let incoming: IncomingInvitation = decodeFixture([
            "id": "incoming", "todo": ["id": sharedOpen.id, "title": "Invited"],
            "inviter": ["id": collaborator.id, "name": collaborator.name],
            "expiresAt": Int64(Date().timeIntervalSince1970 * 1000) + 60_000
        ])
        repository.invitationError = ServiceError(status: 409, message: "Full", code: "members_full")
        model.sheet = .inbox
        await model.respond(to: incoming, accept: true)
        precondition(model.error == "成员已满" && model.sheet == .inbox && model.filter == .all)
        repository.invitationError = nil
        await model.respond(to: incoming, accept: true)
        precondition(model.error == nil && model.sheet == nil && model.filter == .shared)
        precondition(model.path == [sharedOpen.id])
        precondition(repository.respondedInvitations == [incoming.id, incoming.id], "retry uses the original invite")

        let legacy: Member = decodeFixture(["id": owner.id, "name": owner.name])
        precondition(legacy.avatar == nil && legacy.gender == nil)
        await model.openProfile()
        precondition(model.sheet == .profile && model.account == legacy)
        model.sheet = nil
        precondition(repository.profileWrites == 0, "cancelling profile should send no mutation")
        await model.openProfile()
        repository.rejectProfile = true
        await model.saveProfile(original: legacy, name: "Updated", avatar: nil, gender: "female")
        precondition(model.account == legacy && model.sheet == .profile && model.error != nil)
        repository.rejectProfile = false
        await model.saveProfile(original: legacy, name: " Updated ", avatar: nil, gender: "female")
        precondition(model.account?.name == "Updated" && model.account?.gender == "female" && model.sheet == nil)

        let editable: Todo = decodeFixture([
            "id": "editable", "title": "Original", "titleVersion": 1, "ownerId": owner.id,
            "members": [["id": owner.id, "name": owner.name]], "items": []
        ])
        repository.serverTodos.append(editable)
        await model.refresh()
        repository.rejectLock = true
        await model.editTitle(editable)
        precondition(model.sheet == nil && model.error != nil && model.draftMap.isEmpty)
        repository.rejectLock = false
        await model.editTitle(editable)
        precondition(model.draft?.text == "Original" && model.draft?.version == 1 && model.lease != nil)
        model.changeText("Draft title")
        await model.leave(keepingDraft: true)
        precondition(repository.releasedLeases == ["test-lease"] && model.draft == nil)
        await model.editTitle(editable)
        precondition(model.draft?.text == "Draft title")
        await model.save()
        precondition(repository.submittedDraft?.text == "Draft title" && repository.submittedDraft?.submittedLease == "test-lease")
        precondition(model.draftMap.isEmpty && model.sheet == nil && model.lease == nil)
        // 归档时间来自共享契约；老数据缺失时保持为空。
        let stamped: Todo = decodeFixture([
            "id": "stamped", "title": "Stamped", "ownerId": owner.id,
            "members": [["id": owner.id, "name": owner.name]], "items": [],
            "archivedByMe": true, "archivedAt": 1_700_000_000_000
        ])
        precondition(stamped.isArchived && stamped.archivedAt == 1_700_000_000_000)
        precondition(legacyRoster.archivedAt == nil)

        // 创建者判定与创建者行文案：本人显示「我」，创建者缺失时显示「创建者」。
        let archiveRepository = TestRepository(todos: [mixed, sharedOpen])
        let archiveModel = TodoListModel(repository: archiveRepository)
        precondition(archiveModel.isMine(mixed) && archiveModel.creatorName(mixed) == "我")
        let foreign: Todo = decodeFixture([
            "id": "foreign", "title": "Foreign", "ownerId": collaborator.id,
            "members": [["id": collaborator.id, "name": collaborator.name]], "items": []
        ])
        precondition(!archiveModel.isMine(foreign) && archiveModel.creatorName(foreign) == "Collaborator")
        let orphan: Todo = decodeFixture([
            "id": "orphan", "title": "Orphan", "members": [["id": owner.id, "name": owner.name]], "items": []
        ])
        precondition(!archiveModel.isMine(orphan) && archiveModel.creatorName(orphan) == "创建者")

        // 取消归档回到归档前的来源；来源已不包含该清单时回落到「全部」。
        archiveModel.filter = .personal
        await archiveModel.toggleArchive(sharedOpen)
        precondition(archiveModel.todo(sharedOpen.id)?.isArchived == true)
        await archiveModel.toggleArchive(try unwrap(archiveModel.todo(sharedOpen.id)))
        precondition(archiveModel.filter == .all, "an origin that no longer holds the list falls back to 全部")

        // 取消归档失败时保留来源，重试成功后回到来源。
        archiveModel.filter = .shared
        await archiveModel.toggleArchive(sharedOpen)
        archiveRepository.rejectArchive = true
        await archiveModel.toggleArchive(try unwrap(archiveModel.todo(sharedOpen.id)))
        precondition(archiveModel.error == "操作失败，请重试" && archiveModel.todo(sharedOpen.id)?.isArchived == true
                     && archiveRepository.archiveOrigin(for: sharedOpen.id) == BoardFilter.shared.rawValue,
                     "a failed unarchive must keep the origin for a retry")
        archiveRepository.rejectArchive = false
        await archiveModel.toggleArchive(try unwrap(archiveModel.todo(sharedOpen.id)))
        precondition(archiveModel.filter == .shared && archiveModel.todo(sharedOpen.id)?.isArchived == false)

        // 归档成功但本地已没有这张清单：仍要提示、记录来源并刷新。
        archiveRepository.serverTodos = []
        await archiveModel.refresh()
        precondition(archiveModel.todo(sharedOpen.id) == nil)
        await archiveModel.toggleArchive(sharedOpen)
        precondition(archiveModel.notice == "已归档" && archiveModel.error == nil,
                     "a list that vanished locally must not swallow the notice")

        // 归档请求返回 401 时结束会话。
        archiveRepository.serverTodos = [mixed, sharedOpen]
        await archiveModel.refresh()
        archiveRepository.archiveError = ServiceError(status: 401, message: "请重新登录")
        await archiveModel.toggleArchive(sharedOpen)
        precondition(archiveModel.account == nil && archiveModel.error == "请重新登录", "a 401 must prompt for sign-in")
        archiveRepository.archiveError = nil

        // 删除清单清理本地的归档来源。
        let deleteRepository = TestRepository(todos: [mixed])
        let deleteModel = TodoListModel(repository: deleteRepository)
        deleteRepository.storeArchiveOrigin(BoardFilter.all.rawValue, for: mixed.id)
        await deleteModel.delete(mixed, item: nil)
        precondition(deleteModel.todo(mixed.id) == nil && deleteRepository.archiveOrigin(for: mixed.id) == nil,
                     "deleting a list must clear its archive origin")

        // 移除成员：只有移除本人时清理自己的归档来源。
        let removeRepository = TestRepository(todos: [mixed])
        let removeModel = TodoListModel(repository: removeRepository)
        removeRepository.storeArchiveOrigin(BoardFilter.all.rawValue, for: mixed.id)
        await removeModel.remove(collaborator.id, from: mixed.id)
        precondition(removeRepository.archiveOrigin(for: mixed.id) == BoardFilter.all.rawValue)
        await removeModel.remove(owner.id, from: mixed.id)
        precondition(removeRepository.archiveOrigin(for: mixed.id) == nil,
                     "losing my own membership must clear my archive origin")

        // 操作记录：服务按追加顺序返回，展示时最新在前。
        let history = [record("r1", owner.id, "Owner", "check", 1_700_000_000_000),
                       record("r2", collaborator.id, "Collaborator", "uncheck", 1_700_000_060_000),
                       record("r3", owner.id, "Owner", "check", 1_700_000_120_000)]
        expectIDs(history.newestFirst, ["r3", "r2", "r1"], "records show newest first")
        precondition(model.isMine(history[0]) && !model.isMine(history[1]), "only my own records are mine")

        // 记录时间按本机时区：今天、年内、跨年三种写法。
        let zone = TimeZone(identifier: "Asia/Shanghai")!
        let now = instant("2026-12-13T10:00:00+08:00")
        precondition(RecordTime.label(milliseconds: milliseconds("2026-12-13T09:05:00+08:00"), now: now, timeZone: zone) == "今天 09:05")
        precondition(RecordTime.label(milliseconds: milliseconds("2026-12-13T00:00:00+08:00"), now: now, timeZone: zone) == "今天 00:00")
        precondition(RecordTime.label(milliseconds: milliseconds("2026-12-12T08:00:00+08:00"), now: now, timeZone: zone) == "12-12 08:00")
        precondition(RecordTime.label(milliseconds: milliseconds("2025-12-31T23:59:00+08:00"), now: now, timeZone: zone) == "2025-12-31 23:59")

        // 操作记录历史：展开时按需拉取，收起后保留；失败可重试；条数变化时在后台重新拉取。
        let recorded: Todo = decodeFixture([
            "id": "recorded", "title": "recorded", "ownerId": owner.id,
            "members": [["id": owner.id, "name": owner.name]],
            "items": [
                ["id": "tracked", "text": "tracked", "done": true, "version": 1, "recordCount": 2,
                 "lastRecord": ["id": "h2", "actorId": collaborator.id, "actorName": "Collaborator", "action": "uncheck", "at": Int64(2)]],
                ["id": "other", "text": "other", "done": false, "version": 1, "recordCount": 1,
                 "lastRecord": ["id": "h3", "actorId": owner.id, "actorName": "Owner", "action": "check", "at": Int64(3)]],
                ["id": "flaky", "text": "flaky", "done": false, "version": 1, "recordCount": 1,
                 "lastRecord": ["id": "h5", "actorId": owner.id, "actorName": "Owner", "action": "check", "at": Int64(5)]]
            ]
        ])
        let recordRepository = TestRepository(todos: [recorded])
        let recordModel = TodoListModel(repository: recordRepository)
        await recordModel.refresh()
        let current = try unwrap(recordModel.todo(recorded.id))
        let tracked = current.items[0]
        let other = current.items[1]
        let flaky = current.items[2]
        precondition(!recordModel.isExpanded(tracked.id) && recordModel.records(for: tracked.id).isEmpty)
        recordRepository.histories[tracked.id] = [record("h1", owner.id, "Owner", "check", 1),
                                                  record("h2", collaborator.id, "Collaborator", "uncheck", 2)]
        await recordModel.toggleRecords(recorded, tracked)
        precondition(recordModel.isExpanded(tracked.id) && !recordModel.isLoadingRecords(tracked.id))
        expectIDs(recordModel.records(for: tracked.id), ["h2", "h1"], "expanded history shows newest first")
        precondition(recordRepository.recordRequests == [tracked.id], "expanding fetches the history once")

        await recordModel.toggleRecords(recorded, tracked)
        precondition(!recordModel.isExpanded(tracked.id) && recordModel.records(for: tracked.id).count == 2,
                     "collapsing keeps the loaded history")
        await recordModel.toggleRecords(recorded, tracked)
        precondition(recordRepository.recordRequests == [tracked.id], "re-expanding reuses the loaded history")

        recordRepository.recordError = ServiceError(status: 503, message: "数据服务暂不可用，请重试")
        await recordModel.toggleRecords(recorded, other)
        precondition(recordModel.isExpanded(other.id) && recordModel.recordsFailed(other.id)
                     && recordModel.records(for: other.id).isEmpty && !recordModel.isLoadingRecords(other.id),
                     "a failed load stays expandable and retryable")
        recordRepository.recordError = nil
        recordRepository.histories[other.id] = [record("h3", owner.id, "Owner", "check", 3)]
        await recordModel.retryRecords(recorded, other)
        precondition(!recordModel.recordsFailed(other.id) && recordModel.records(for: other.id).map(\.id) == ["h3"],
                     "a retry replaces the failure with the loaded history")

        // 加载失败后条数没变：轮询不再重试，失败状态保持可见。
        recordRepository.recordError = ServiceError(status: 503, message: "数据服务暂不可用，请重试")
        await recordModel.toggleRecords(recorded, flaky)
        precondition(recordModel.recordsFailed(flaky.id))
        recordRepository.recordError = nil
        let afterFailure = recordRepository.recordRequests.count
        var withExtra = try JSONSerialization.jsonObject(with: JSONEncoder().encode(recorded)) as! [String: Any]
        var withExtraItems = withExtra["items"] as! [[String: Any]]
        withExtraItems.append(["id": "extra", "text": "extra", "done": false, "version": 1])
        withExtra["items"] = withExtraItems
        let sameCounts: Todo = try JSONDecoder().decode(Todo.self, from: JSONSerialization.data(withJSONObject: withExtra))
        recordRepository.serverTodos = [sameCounts]
        await recordModel.refresh()
        try await Task.sleep(for: .milliseconds(50))
        precondition(recordRepository.recordRequests.count == afterFailure, "an unchanged count must not retry a failed load")
        precondition(recordModel.recordsFailed(flaky.id) && !recordModel.isLoadingRecords(flaky.id),
                     "the failure stays visible instead of flickering back to loading")

        // 轮询发现条数变化：已展开的事项在后台重新拉取；条数没变时不重复请求。
        let counted: Todo = decodeFixture([
            "id": recorded.id, "title": recorded.title, "ownerId": owner.id,
            "members": [["id": owner.id, "name": owner.name]],
            "items": [["id": tracked.id, "text": tracked.id, "done": true, "version": 1, "recordCount": 3,
                       "lastRecord": ["id": "h4", "actorId": owner.id, "actorName": "Owner", "action": "check", "at": Int64(4)]]]
        ])
        recordRepository.serverTodos = [counted]
        recordRepository.histories[tracked.id] = [record("h1", owner.id, "Owner", "check", 1),
                                                  record("h2", collaborator.id, "Collaborator", "uncheck", 2),
                                                  record("h4", owner.id, "Owner", "check", 4)]
        await recordModel.refresh()
        try await waitUntil({ recordModel.records(for: tracked.id).count == 3 }, "a changed count reloads the expanded history")
        expectIDs(recordModel.records(for: tracked.id), ["h4", "h2", "h1"], "the reloaded history shows newest first")
        let afterReload = recordRepository.recordRequests.count
        await recordModel.refresh()
        try await Task.sleep(for: .milliseconds(50))
        precondition(recordRepository.recordRequests.count == afterReload, "an unchanged count must not refetch")

        // 慢的记录请求不阻塞轮询：刷新先返回，历史随后到达。
        let gate = AsyncGate()
        recordRepository.beforeRecords = { await gate.wait() }
        let slow: Todo = decodeFixture([
            "id": recorded.id, "title": recorded.title, "ownerId": owner.id,
            "members": [["id": owner.id, "name": owner.name]],
            "items": [["id": tracked.id, "text": tracked.id, "done": true, "version": 1, "recordCount": 4,
                       "lastRecord": ["id": "h6", "actorId": owner.id, "actorName": "Owner", "action": "check", "at": Int64(6)]]]
        ])
        recordRepository.serverTodos = [slow]
        recordRepository.histories[tracked.id] = [record("h1", owner.id, "Owner", "check", 1),
                                                  record("h2", collaborator.id, "Collaborator", "uncheck", 2),
                                                  record("h4", owner.id, "Owner", "check", 4),
                                                  record("h6", owner.id, "Owner", "check", 6)]
        let refreshed = Flag()
        Task { await recordModel.refresh(); refreshed.value = true }
        try await waitUntil({ refreshed.value }, "refresh must not wait for the pending history request")
        await gate.open()
        recordRepository.beforeRecords = nil
        try await waitUntil({ recordModel.records(for: tracked.id).count == 4 }, "the history arrives once the request completes")

        // A rename invalidates the expanded cache even if no new action was appended.
        let renamed: Todo = decodeFixture([
            "id": recorded.id, "title": recorded.title, "ownerId": owner.id,
            "members": [["id": owner.id, "name": "New name"]],
            "items": [["id": tracked.id, "text": tracked.id, "done": true, "version": 1, "recordCount": 4,
                       "lastRecord": ["id": "h6", "actorId": owner.id, "actorName": "New name", "action": "check", "at": Int64(6)]]]
        ])
        recordRepository.recordError = ServiceError(status: 503, message: "unavailable")
        recordRepository.serverTodos = [renamed]
        await recordModel.refresh()
        try await waitUntil({ recordModel.recordsFailed(tracked.id) }, "a rename reloads expanded history")
        precondition(recordModel.records(for: tracked.id).isEmpty)
        precondition(recordModel.todo(recorded.id)?.items.first?.lastRecord?.actorName == "New name")
        recordRepository.recordError = nil

        // 事项从清单里消失后，它的展开状态和历史一并清理。
        recordRepository.serverTodos = []
        await recordModel.refresh()
        precondition(recordModel.expandedRecords.isEmpty && recordModel.recordHistory.isEmpty,
                     "history for items that no longer exist is dropped")
        recordModel.signOut()
        precondition(recordModel.expandedRecords.isEmpty && recordModel.recordHistory.isEmpty)

        // 邀请码加入：先只读预览、本人确认后才加入；失败留在加入页并显示服务端文案。
        let preview: InvitePreview = decodeFixture([
            "kind": "directCode", "todo": ["id": "invited", "title": "受邀清单"],
            "inviter": ["id": collaborator.id, "name": collaborator.name, "avatarUrl": NSNull()],
            "expiresAt": Int64(Date().timeIntervalSince1970 * 1000) + 60_000,
            "scope": "single", "alreadyMember": false
        ])
        precondition(preview.kind == "directCode" && preview.scope == "single" && !preview.alreadyMember
                     && preview.todo.title == "受邀清单" && preview.inviter.readableName == "Collaborator"
                     && preview.inviter.avatarUrl == nil, "the preview decodes the service contract")
        let joinRepository = TestRepository(todos: [mixed])
        let joinModel = TodoListModel(repository: joinRepository)
        joinModel.sheet = .join
        joinRepository.previewResult = preview
        await joinModel.previewInvite("  ab12cd\n")
        precondition(joinRepository.previewedCodes == ["AB12CD"] && joinRepository.joinedCodes.isEmpty,
                     "previewing is read-only and normalises the code")
        precondition(joinModel.invitePreview == preview && joinModel.error == nil && joinModel.sheet == .join)

        // 「返回」：回到加入页，不带错误。
        joinModel.dismissPreview()
        precondition(joinModel.invitePreview == nil && joinModel.error == nil && joinModel.sheet == .join)
        await joinModel.previewInvite("   ")
        precondition(joinRepository.previewedCodes == ["AB12CD"] && joinModel.invitePreview == nil,
                     "a blank code never reaches the service")

        // 「仅加入这张清单」：用预览时的邀请码加入，成功后进入清单详情。
        let invited = todo("invited", [item("one")], shared: true)
        joinRepository.serverTodos = [mixed, invited]
        joinRepository.joinResult = invited.id
        await joinModel.previewInvite("ab12cd")
        await joinModel.joinPreviewed()
        precondition(joinRepository.joinedCodes == ["AB12CD"] && joinModel.invitePreview == nil && joinModel.sheet == nil
                     && joinModel.path == [invited.id] && joinModel.filter == .all && joinModel.error == nil,
                     "confirming joins with the previewed code and opens the list")

        // 「拒绝邀请」：不发任何请求、不消耗邀请码；提示等协作邀请页出现时才显示。
        joinModel.path = []
        joinModel.sheet = .join
        await joinModel.previewInvite("ab12cd")
        let requestsBeforeDecline = joinRepository.previewedCodes.count + joinRepository.joinedCodes.count
        joinModel.declinePreview()
        precondition(joinRepository.previewedCodes.count + joinRepository.joinedCodes.count == requestsBeforeDecline,
                     "declining sends no request")
        precondition(joinModel.invitePreview == nil && joinModel.sheet == nil && joinModel.toast == nil,
                     "declining shows no toast before the inbox page appears")
        let declined = joinModel.consumePendingInbox()
        precondition(declined == "已拒绝邀请" && joinModel.consumePendingInbox() == nil,
                     "the inbox page consumes the decline once")
        joinModel.showToast(declined!)
        joinModel.dismissToast("已拒绝邀请")
        precondition(joinModel.toast == nil)

        // 预览失败：留在加入页并显示服务端文案，不产生预览。
        joinModel.sheet = .join
        joinRepository.previewResult = nil
        await joinModel.previewInvite("zzzz")
        precondition(joinModel.invitePreview == nil && joinModel.sheet == .join && joinModel.error == "邀请码无效或已过期")

        // 加入失败：回到加入页并显示服务端文案，预览被清掉。
        joinRepository.previewResult = preview
        joinRepository.joinError = ServiceError(status: 404, message: "邀请码无效、已使用或已过期")
        await joinModel.previewInvite("ab12cd")
        await joinModel.joinPreviewed()
        precondition(joinModel.invitePreview == nil && joinModel.sheet == .join && joinModel.path.isEmpty
                     && joinModel.error == "邀请码无效、已使用或已过期")
        joinRepository.joinError = nil

        // 预览返回 401：结束会话并提示重新登录。
        joinRepository.previewError = ServiceError(status: 401, message: "请重新登录")
        await joinModel.previewInvite("ab12cd")
        precondition(joinModel.account == nil && joinModel.error == "请重新登录" && joinModel.invitePreview == nil)
        joinRepository.previewError = nil

        // scopeKind 决定是否归为单独共享：服务给了就以它为准，没有才回落到成员数。
        let solo: Todo = decodeFixture([
            "id": "solo", "title": "Solo", "ownerId": owner.id, "scopeKind": "standalone",
            "members": [["id": owner.id, "name": owner.name]], "items": []
        ])
        let two: Todo = decodeFixture([
            "id": "two", "title": "Two", "ownerId": owner.id, "scopeKind": "personal",
            "members": [["id": owner.id, "name": owner.name], ["id": collaborator.id, "name": collaborator.name]], "items": []
        ])
        precondition(solo.scopeKind == "standalone" && solo.shared && two.scopeKind == "personal" && !two.shared,
                     "scopeKind wins over the member count")
        precondition(legacyRoster.scopeKind == nil && !legacyRoster.shared && complete.shared && !mixed.shared,
                     "without scopeKind the member count decides")
        let scopeModel = TodoListModel(repository: TestRepository(todos: [solo, two]))
        scopeModel.filter = .shared
        expectIDs(scopeModel.visibleTodos, [solo.id], "a standalone list with no other member is still shared")
        scopeModel.filter = .personal
        expectIDs(scopeModel.visibleTodos, [two.id], "a personal scope stays personal even with two members")

        print("Todo display order, title lease and profile model tests passed")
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

    static func record(_ id: String, _ actorId: String, _ actorName: String, _ action: String, _ at: Int64) -> CheckRecord {
        decodeFixture(["id": id, "actorId": actorId, "actorName": actorName, "action": action, "at": at])
    }

    static func instant(_ text: String) -> Date {
        guard let date = ISO8601DateFormatter().date(from: text) else { fatalError("Invalid instant: \(text)") }
        return date
    }

    static func milliseconds(_ text: String) -> Int64 {
        Int64(instant(text).timeIntervalSince1970 * 1_000)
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

    /// 轮询到条件成立；超时按失败处理。
    @MainActor
    private static func waitUntil(_ condition: () -> Bool, _ message: String) async throws {
        for _ in 0..<200 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        precondition(condition(), message)
    }

    private enum TestError: Error { case missingTodo }
}

@MainActor
private final class TestRepository: TodoRepository {
    var endpoint = "https://example.invalid"
    let session: Session? = Session(token: "test", user: TodoDisplayOrderTests.owner)
    var serverTodos: [Todo]
    var checkValues: [Bool] = []
    var onCheck: (() throws -> Void)?
    var storedProfile = TodoDisplayOrderTests.owner
    var profileWrites = 0
    var rejectProfile = false
    var rejectLock = false
    var rejectArchive = false
    var archiveError: ServiceError?
    var invitationError: ServiceError?
    var respondedInvitations: [String] = []
    var removedMembers: [String] = []
    var signedOut = false
    private var archiveOrigins: [String: String] = [:]
    var releasedLeases: [String] = []
    var submittedDraft: Draft?
    private var cachedTodos: [Todo]
    private var draftValues: [String: Draft] = [:]

    init(todos: [Todo]) {
        serverTodos = todos
        cachedTodos = todos
    }

    func snapshot() async throws -> BoardState {
        BoardState(user: storedProfile, todos: serverTodos)
    }

    func check(_ todo: String, item: String, done: Bool) async throws {
        checkValues.append(done)
        try onCheck?()
        serverTodos = serverTodos.map { entry in
            guard entry.id == todo else { return entry }
            let items = entry.items.map { $0.id == item ? TodoDisplayOrderTests.item(item, done: done) : $0 }
            return TodoDisplayOrderTests.todo(todo, items, shared: entry.shared)
        }
    }

    var histories: [String: [CheckRecord]] = [:]
    var recordRequests: [String] = []
    var recordError: ServiceError?
    var beforeRecords: (() async -> Void)?

    func records(_ todo: String, item: String) async throws -> [CheckRecord] {
        recordRequests.append(item)
        if let beforeRecords { await beforeRecords() }
        if let recordError { throw recordError }
        return histories[item] ?? []
    }

    func cachedBoard() -> [Todo] { cachedTodos }
    func cache(_ todos: [Todo]) { cachedTodos = todos }
    func drafts() -> [String: Draft] { draftValues }
    func store(_ drafts: [String: Draft]) { draftValues = drafts }
    func signIn(username: String, password: String, registering: Bool) async throws { fatalError("Unexpected sign-in") }
    func signOut() { signedOut = true }
    func profile() async throws -> Member { storedProfile }
    func memberProfile(_ id: String) async throws -> Member {
        guard let member = serverTodos.flatMap(\.members).first(where: { $0.id == id }) else {
            throw ServiceError(status: 404, message: "资料不存在")
        }
        return member
    }
    func updateProfile(original: Member, name: String, avatar: String?, gender: String?) async throws -> Member {
        profileWrites += 1
        if rejectProfile { throw ServiceError(status: 400, message: "Profile rejected") }
        storedProfile = Member(id: original.id, name: name, avatar: avatar, gender: gender)
        return storedProfile
    }
    func create(_ title: String, inviting ids: [String]) async throws -> TodoCreation { fatalError("Unexpected create") }
    func recentCollaborators() async throws -> [RecentCollaborator] { [] }
    func incomingInvitations() async throws -> [IncomingInvitation] { [] }
    func respond(to invitation: String, accept: Bool) async throws {
        respondedInvitations.append(invitation)
        if let invitationError { throw invitationError }
    }
    func withdraw(_ invitation: String, from todo: String) async throws { fatalError("Unexpected withdrawal") }
    func sendInvitation(to target: String, byUsername: Bool, for todo: String) async throws -> SentInvitation { fatalError("Unexpected send") }
    func avatarData(for member: Member) async throws -> Data? { nil }
    func archiveOrigin(for todo: String) -> String? { archiveOrigins[todo] }
    func storeArchiveOrigin(_ origin: String?, for todo: String) { archiveOrigins[todo] = origin }
    func setArchived(_ archived: Bool, todo: String) async throws -> Bool {
        if rejectArchive { throw ServiceError(status: 503, message: "Unavailable") }
        if let archiveError { throw archiveError }
        // A list the board no longer holds is still archived by the service.
        if let index = serverTodos.firstIndex(where: { $0.id == todo }) {
            serverTodos[index].archivedByMe = archived
        }
        return archived
    }
    var previewedCodes: [String] = []
    var joinedCodes: [String] = []
    var previewResult: InvitePreview?
    var previewError: Error?
    var joinResult: String?
    var joinError: Error?

    func previewInvite(_ code: String) async throws -> InvitePreview {
        previewedCodes.append(code)
        if let previewError { throw previewError }
        guard let previewResult else {
            throw ServiceError(status: 404, message: "邀请码无效或已过期", code: "invite_invalid")
        }
        return previewResult
    }
    func join(_ code: String) async throws -> String {
        joinedCodes.append(code)
        if let joinError { throw joinError }
        guard let joinResult else { fatalError("Unexpected join") }
        return joinResult
    }
    func invite(_ todo: String) async throws -> String { fatalError("Unexpected invite") }
    func remove(_ member: String, from todo: String) async throws { removedMembers.append(member) }
    func delete(_ todo: String, item: String?) async throws {
        if item == nil { serverTodos.removeAll { $0.id == todo } }
    }
    func acquire(_ todo: String) async throws -> Lease {
        if rejectLock { throw ServiceError(status: 423, message: "Todo locked") }
        return Lease(lease: "test-lease", todo: serverTodos.first { $0.id == todo }!)
    }
    func renew(_ todo: String, lease: String) async throws { fatalError("Unexpected lock renewal") }
    func release(_ todo: String, lease: String) async throws { releasedLeases.append(lease) }
    func submit(_ draft: Draft) async throws { submittedDraft = draft }
}

/// 测试闸门：wait() 挂起，直到 open()。
private actor AsyncGate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        let pending = waiters
        waiters = []
        for waiter in pending { waiter.resume() }
    }
}

@MainActor
private final class Flag {
    var value = false
}
