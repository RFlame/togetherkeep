package com.togetherkeep.android.features.todos.presentation

import com.togetherkeep.android.features.todos.domain.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.*
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class CollaborationTest {
    private val me = Member("me", "Alice")
    private val peer = Member("peer", "Ben")
    private val origins = mutableMapOf<String, String?>()

    @Before fun setUp() = Dispatchers.setMain(UnconfinedTestDispatcher())

    @After fun tearDown() = Dispatchers.resetMain()

    private fun todo(
        id: String = "t1",
        archived: Boolean = false,
        shared: Boolean = true,
        invites: List<SentInvite> = emptyList(),
        ownerId: String? = me.id,
        creator: Member? = me,
        members: List<Member> = if (shared) listOf(me, peer) else listOf(me),
        items: List<TodoItem> = emptyList(),
        scopeKind: String? = null
    ) = Todo(id, "Todo", ownerId, members, items, null, null,
        titleVersion = 1, archivedByMe = archived, creator = creator, invites = invites, scopeKind = scopeKind)

    private fun item(id: String, done: Boolean = false) = TodoItem(id, id, done, 1, null)

    @Test fun filterIncludesSplitsArchivedSharedAndPersonal() {
        val personal = todo("personal", shared = false)
        val shared = todo("shared", shared = true)
        val archived = todo("archived", archived = true)
        val all = listOf(personal, shared, archived)
        assertEquals(listOf(personal), all.filter(Filter.PERSONAL::includes))
        assertEquals(listOf(shared), all.filter(Filter.SHARED::includes))
        assertEquals(listOf(archived), all.filter(Filter.ARCHIVED::includes))
        assertEquals(listOf(personal, shared), all.filter(Filter.ALL::includes))
        assertTrue(Filter.ALL.includes(shared))
        assertFalse(Filter.ALL.includes(archived))
    }

    @Test fun cardPreviewsThreeItemsInDisplayOrder() {
        assertEquals(3, Todo.PREVIEW_LIMIT)
        val six = todo("six", items = listOf(item("a"), item("b", done = true), item("c"),
            item("d", done = true), item("e"), item("f")))
        assertEquals(listOf("a", "c", "e", "f", "b", "d"), six.displayItems.map { it.id })
        assertEquals(listOf("a", "c", "e"), six.previewItems.map { it.id })
        // 「查看全部」 appears beyond the limit, so a list of exactly three needs none.
        val exact = todo("exact", items = (1..3).map { item("i$it") })
        assertEquals(3, exact.previewItems.size)
        assertTrue(exact.copy(items = exact.items + item("four")).items.size > Todo.PREVIEW_LIMIT)
        assertFalse(exact.items.size > Todo.PREVIEW_LIMIT)
    }

    @Test fun creatorLineNamesTheSignedInCreatorAndFallsBackToACreatorLabel() {
        val model = TodoListViewModel(Fake(listOf(todo())))
        val mine = model.todoById("t1")!!
        assertEquals(me.id, mine.creatorId)
        assertTrue(model.isMine(mine))
        assertEquals("我", model.creatorName(mine))

        val foreign = todo("foreign", ownerId = peer.id, creator = peer, members = listOf(peer))
        assertFalse(model.isMine(foreign))
        assertEquals("Ben", model.creatorName(foreign))

        // A legacy list without `creator` still resolves the owner from its members.
        val legacy = todo("legacy", ownerId = peer.id, creator = null, members = listOf(peer))
        assertEquals(peer.id, legacy.owner?.id)
        assertFalse(model.isMine(legacy))
        assertEquals("Ben", model.creatorName(legacy))

        // An empty ownerId falls back to the contract's `creator`.
        assertEquals(peer.id, todo("blank", ownerId = "", creator = peer, members = listOf(peer)).creatorId)

        // Both missing: treated as someone else's list with a generic label.
        val orphan = todo("orphan", ownerId = null, creator = null)
        assertNull(orphan.creatorId)
        assertNull(orphan.owner)
        assertFalse(model.isMine(orphan))
        assertEquals("创建者", model.creatorName(orphan))
    }

    @Test fun unarchiveReturnsToTheTabRecordedWhenArchiveStarted() {
        val repository = Fake(listOf(todo()))
        val model = TodoListViewModel(repository)
        model.filter = Filter.SHARED

        model.setArchived(model.snapshot!!.todos.single())
        assertTrue(model.snapshot!!.todos.single().archivedByMe)
        assertEquals("SHARED", origins["t1"])
        assertEquals("已归档", model.notice)
        assertTrue(model.message.isEmpty())

        // The user may switch tabs while the item is archived.
        model.filter = Filter.ARCHIVED
        model.setArchived(model.snapshot!!.todos.single())
        assertFalse(model.snapshot!!.todos.single().archivedByMe)
        assertEquals(Filter.SHARED, model.filter)
        assertEquals(Page.BOARD, model.page)
        assertEquals("已取消归档", model.notice)
        assertNull(origins["t1"])
    }

    @Test fun unarchiveFallsBackToAllWhenTheOriginNoLongerHoldsTheTodo() {
        val repository = Fake(listOf(todo(shared = true)))
        val model = TodoListViewModel(repository)
        model.filter = Filter.SHARED
        model.setArchived(model.todoById("t1")!!)
        assertEquals("SHARED", origins["t1"])

        // The Todo is no longer shared when the user unarchives it.
        repository.todos = repository.todos.map { it.copy(members = listOf(me)) }
        model.foreground()
        model.background()
        model.setArchived(model.todoById("t1")!!)

        assertEquals(Filter.ALL, model.filter)
        assertNull(origins["t1"])
    }

    @Test fun unarchiveFallsBackToAllWhenTheListIsGoneLocally() {
        val repository = Fake(listOf(todo()))
        val model = TodoListViewModel(repository)
        model.filter = Filter.SHARED
        model.setArchived(model.todoById("t1")!!)
        val pressed = model.todoById("t1")!!
        assertEquals("SHARED", origins["t1"])

        repository.todos = emptyList()
        model.foreground()
        model.background()
        assertNull(model.todoById("t1"))

        model.setArchived(pressed)

        assertEquals(Filter.ALL, model.filter)
        assertEquals("已取消归档", model.notice)
        assertNull(origins["t1"])
    }

    @Test fun archiveStillNoticesWhenTheListIsGoneLocally() {
        val repository = Fake(emptyList())
        val model = TodoListViewModel(repository)
        model.filter = Filter.SHARED
        val refreshesBefore = repository.refreshes

        // The service still archives a list the board no longer holds.
        model.setArchived(todo())

        assertEquals("已归档", model.notice)
        assertTrue(model.message.isEmpty())
        assertEquals("SHARED", origins["t1"])
        assertTrue("A list that vanished locally must still be refreshed", repository.refreshes > refreshesBefore)
    }

    @Test fun failedUnarchiveKeepsTheOriginForARetry() {
        val repository = Fake(listOf(todo()))
        val model = TodoListViewModel(repository)
        model.filter = Filter.SHARED
        model.setArchived(model.todoById("t1")!!)
        assertEquals("SHARED", origins["t1"])

        repository.archiveFailure = ApiFailure(503, "Unavailable")
        model.setArchived(model.todoById("t1")!!)
        assertEquals("操作失败，请重试", model.message)
        assertTrue(model.todoById("t1")!!.archivedByMe)
        assertEquals("SHARED", origins["t1"])

        repository.archiveFailure = null
        model.setArchived(model.todoById("t1")!!)
        assertEquals(Filter.SHARED, model.filter)
        assertFalse(model.todoById("t1")!!.archivedByMe)
        assertNull(origins["t1"])
    }

    @Test fun expiredSessionDuringArchiveEndsTheSession() {
        val repository = Fake(listOf(todo()))
        repository.archiveFailure = ApiFailure(401, "请重新登录")
        val model = TodoListViewModel(repository)

        model.setArchived(model.snapshot!!.todos.single())

        assertEquals(Page.LOGIN, model.page)
        assertNull(model.snapshot)
        assertFalse(repository.signedIn)
    }

    @Test fun deletingAListClearsItsArchiveOrigin() {
        val repository = Fake(listOf(todo()))
        val model = TodoListViewModel(repository)
        origins["t1"] = "SHARED"

        model.deleteFromBoard("t1")

        assertNull(model.todoById("t1"))
        assertNull(origins["t1"])
    }

    @Test fun onlyLosingMyOwnMembershipClearsMyArchiveOrigin() {
        val repository = Fake(listOf(todo()))
        val model = TodoListViewModel(repository)
        model.show("t1")
        origins["t1"] = "SHARED"

        model.remove(peer.id)
        assertEquals("SHARED", origins["t1"])

        model.remove(me.id)
        assertNull(origins["t1"])
    }

    @Test fun panelActionsResolveThePressedListById() {
        val repository = Fake(listOf(todo("alpha"), todo("bravo"), todo("charlie")))
        val model = TodoListViewModel(repository)

        // The panel was opened for the third card; a stale Todo object must not
        // let it act on the first one registered on the board.
        model.archiveById("charlie")
        assertTrue(model.todoById("charlie")!!.archivedByMe)
        assertFalse(model.todoById("alpha")!!.archivedByMe)
        assertFalse(model.todoById("bravo")!!.archivedByMe)
        assertEquals("ALL", origins["charlie"])
        assertNull(origins["alpha"])

        model.deleteFromBoard("bravo")
        assertNull(model.todoById("bravo"))
        assertNotNull(model.todoById("alpha"))
        assertNotNull(model.todoById("charlie"))

        // An id the board no longer holds must not touch any other list.
        model.archiveById("gone")
        model.deleteFromBoard("gone")
        assertEquals(listOf("alpha", "charlie"), model.snapshot!!.todos.map { it.id })
    }

    @Test fun invalidInviteeResponseKeepsCreateFormOpen() {
        val repository = Fake(listOf(todo()))
        repository.createFailure = ApiFailure(400, "部分协作人不可用", "invalid_invitee", setOf("gone"))
        val model = TodoListViewModel(repository)
        model.openCreate()

        model.create("Trip", listOf("peer", "gone"))

        assertEquals(setOf("gone"), model.invalidInvitees)
        assertEquals("部分协作人不可用", model.message)
        assertTrue("Create dialog must stay open so the unavailable people can be removed", model.createOpen)
        assertEquals(Page.BOARD, model.page)
    }

    @Test fun removingAnInvalidInviteeClearsItsMark() {
        val repository = Fake(listOf(todo()))
        repository.createFailure = ApiFailure(400, "部分协作人不可用", "invalid_invitee", setOf("gone"))
        val model = TodoListViewModel(repository)
        model.openCreate()
        model.create("Trip", listOf("gone"))
        assertEquals(setOf("gone"), model.invalidInvitees)

        model.clearInvalidInvitee("gone")

        assertTrue(model.invalidInvitees.isEmpty())
    }

    @Test fun successfulCreateClosesTheCreateDialogState() {
        val repository = Fake(listOf(todo()))
        val model = TodoListViewModel(repository)
        model.openCreate()
        assertTrue(model.createOpen)

        model.create("Trip", listOf("peer"))

        assertFalse("A completed create must not leave the form able to submit again", model.createOpen)
        assertTrue(model.notice.startsWith("已发送"))
    }

    @Test fun laterActionsDoNotClearAnExistingNotice() {
        val repository = Fake(listOf(todo()))
        val model = TodoListViewModel(repository)
        model.openCreate()
        model.create("Trip", listOf("peer"))
        val notice = model.notice
        assertTrue(notice.startsWith("已发送"))
        val item = TodoItem("i1", "Task", false, 1, null)

        model.check(model.snapshot!!.todos.single(), item)

        assertEquals(notice, model.notice)
    }

    @Test fun acceptingAnInviteSwitchesToSharedAndDropsItFromPending() {
        val repository = Fake(
            listOf(todo(shared = false, invites = listOf(SentInvite("i1", peer, InviteStatus.PENDING)))),
            pending = listOf(ReceivedInvite("i1", "Todo", me, "t1"))
        )
        val model = TodoListViewModel(repository)
        model.foreground()
        try {
            assertEquals(1, model.receivedInvites.size)
            model.filter = Filter.ALL

            model.respondToInvite("i1", accept = true) {}

            assertEquals(Filter.SHARED, model.filter)
            assertTrue(model.receivedInvites.isEmpty())
            assertEquals(Page.DETAIL, model.page)
            assertEquals("t1", model.selected)
            assertEquals(2, model.snapshot!!.todos.single().members.size)
        } finally {
            model.background()
        }
    }

    @Test fun scopeKindDecidesSharedAndFallsBackToMembersWhenAbsent() {
        // A code was generated but nobody joined: still standalone.
        val standalone = todo("standalone", shared = false, scopeKind = "standalone")
        // Two members on a list the service still calls personal: not shared.
        val personal = todo("personal", shared = true, scopeKind = "personal")
        // Legacy payloads without the field keep the member-count rule.
        val legacyShared = todo("legacyShared", shared = true)
        val legacyPersonal = todo("legacyPersonal", shared = false)

        assertTrue(standalone.shared)
        assertFalse(personal.shared)
        assertTrue(legacyShared.shared)
        assertFalse(legacyPersonal.shared)

        val all = listOf(standalone, personal, legacyShared, legacyPersonal)
        assertEquals(listOf(standalone, legacyShared), all.filter(Filter.SHARED::includes))
        assertEquals(listOf(personal, legacyPersonal), all.filter(Filter.PERSONAL::includes))
    }

    @Test fun viewInvitePreviewsWithoutJoiningAndConfirmOpensTheList() {
        val repository = Fake(emptyList())
        val model = TodoListViewModel(repository)
        model.openJoin()
        model.editJoinCode(" 8a0c2d6e74f190b3 ")

        model.previewJoin()

        assertEquals(listOf("8A0C2D6E74F190B3"), repository.previews)
        assertEquals("8A0C2D6E74F190B3", model.joinCode)
        assertEquals("周末采购", model.joinPreview?.title)
        assertEquals(peer, model.joinPreview?.inviter)
        assertEquals(1_800_000_000_000L, model.joinPreview?.expiresAt)
        assertEquals("join", model.dialog)
        assertTrue("Viewing an invite must not join the list", repository.joins.isEmpty())

        model.confirmJoin()

        assertEquals(listOf("8A0C2D6E74F190B3"), repository.joins)
        assertEquals(Page.DETAIL, model.page)
        assertEquals("t1", model.selected)
        assertEquals("", model.dialog)
        assertNull(model.joinPreview)
        assertTrue(model.joinBanner.isEmpty())
        assertTrue(model.todo!!.shared)
    }

    @Test fun joinedListThatFailedToRefreshLandsOnTheBoardWithAnExplanation() {
        val repository = Fake(emptyList())
        val model = TodoListViewModel(repository)
        model.openJoin()
        model.editJoinCode("8A0C2D6E74F190B3")
        model.previewJoin()
        assertNotNull(model.joinPreview)

        // The join succeeded, but the refresh that follows it fails: the list is not in the local snapshot.
        repository.refreshFailure = java.io.IOException("offline")
        model.confirmJoin()

        assertEquals(listOf("8A0C2D6E74F190B3"), repository.joins)
        assertEquals(Page.BOARD, model.page)
        assertEquals("已加入清单，正在同步最新内容", model.notice)
        assertEquals("", model.dialog)
        assertNull(model.joinPreview)
        assertTrue(model.joinBanner.isEmpty())
        assertTrue(model.message.isEmpty())
        assertTrue(model.offline)
        assertNull(model.todo)
        assertFalse(model.busy)
    }

    @Test fun membersShortcutsLoadRecentCollaboratorsQuietly() {
        val repository = Fake(listOf(todo()))
        val gate = kotlinx.coroutines.CompletableDeferred<List<Member>>()
        repository.recent = { gate.await() }
        val model = TodoListViewModel(repository)

        model.loadRecentCollaboratorsQuietly()
        assertFalse("Reading the shortcuts must not block the members page", model.busy)
        assertNull(model.recentCollaborators)

        gate.complete(listOf(peer))
        assertEquals(listOf(peer), model.recentCollaborators)
        assertFalse(model.busy)
        assertTrue(model.message.isEmpty())

        // A failed read only means there are no shortcuts; it says nothing on the members page.
        repository.recent = { throw java.io.IOException("offline") }
        model.loadRecentCollaboratorsQuietly()
        assertEquals(listOf(peer), model.recentCollaborators)
        assertTrue(model.message.isEmpty())
        assertFalse(model.offline)
        assertFalse(model.busy)

        // A reply that arrives after the session ended must not repopulate anything.
        model.signOut()
        repository.recent = { listOf(peer) }
        model.loadRecentCollaboratorsQuietly()
        assertNull(model.recentCollaborators)
    }

    @Test fun decliningAnInviteSendsNothingAndLandsInTheInbox() {
        val repository = Fake(emptyList())
        val model = TodoListViewModel(repository)
        model.openJoin()
        model.editJoinCode("8A0C2D6E74F190B3")
        model.previewJoin()

        model.declineJoinPreview()

        assertEquals("The code must stay unused", 1, repository.previews.size)
        assertTrue(repository.joins.isEmpty())
        assertEquals(0, repository.responses)
        assertEquals("invites", model.dialog)
        assertEquals("已拒绝邀请", model.notice)
        assertNull(model.joinPreview)
        assertTrue(model.joinBanner.isEmpty())

        // The declined code is gone from the form, and typing it again still previews:
        // declining never consumed it.
        model.openJoin()
        assertTrue(model.joinCode.isEmpty())
        model.editJoinCode("8A0C2D6E74F190B3")
        model.previewJoin()
        assertEquals(2, repository.previews.size)
        assertEquals("周末采购", model.joinPreview?.title)
        assertTrue(repository.joins.isEmpty())
    }

    @Test fun failedPreviewStaysOnTheJoinPageWithABannerAndKeepsTheCode() {
        val repository = Fake(emptyList())
        repository.previewFailure = ApiFailure(404, "邀请码无效或已过期", "invite_invalid")
        val model = TodoListViewModel(repository)
        model.openJoin()
        model.editJoinCode("0000000000000000")

        model.previewJoin()

        assertNull(model.joinPreview)
        assertEquals("join", model.dialog)
        assertEquals("邀请码无效或已过期", model.joinBanner)
        assertEquals("0000000000000000", model.joinCode)
        assertTrue(model.message.isEmpty())
        assertTrue(repository.joins.isEmpty())

        // A network failure keeps the input and the existing wording, and a retry can succeed.
        repository.previewFailure = java.io.IOException("offline")
        model.previewJoin()
        assertEquals("连接失败，请检查服务地址和网络后重试。", model.joinBanner)
        assertEquals("0000000000000000", model.joinCode)
        repository.previewFailure = null
        model.previewJoin()
        assertEquals("周末采购", model.joinPreview?.title)
        assertTrue("A new attempt clears the old banner", model.joinBanner.isEmpty())
    }

    @Test fun blankCodeNeverReachesTheService() {
        val repository = Fake(emptyList())
        val model = TodoListViewModel(repository)
        model.openJoin()
        model.editJoinCode("   ")

        model.previewJoin()

        assertTrue(repository.previews.isEmpty())
        assertEquals("join", model.dialog)
    }

    @Test fun backFromThePreviewKeepsTheCodeAndFailedJoinReturnsWithABanner() {
        val repository = Fake(emptyList())
        val model = TodoListViewModel(repository)
        model.openJoin()
        model.editJoinCode("8A0C2D6E74F190B3")
        model.previewJoin()

        model.leaveJoinPreview()

        assertNull(model.joinPreview)
        assertEquals("join", model.dialog)
        assertEquals("8A0C2D6E74F190B3", model.joinCode)
        assertTrue(model.joinBanner.isEmpty())

        model.previewJoin()
        repository.joinFailure = ApiFailure(409, "邀请码已被使用")
        model.confirmJoin()

        assertNull(model.joinPreview)
        assertEquals("join", model.dialog)
        assertEquals("邀请码已被使用", model.joinBanner)
        assertEquals("8A0C2D6E74F190B3", model.joinCode)
        assertEquals(Page.BOARD, model.page)
    }

    @Test fun historyIsLazyNewestFirstAndClearedWhenTheItemDisappears() {
        val first = CheckRecord("1", me.id, me.name, "check", 1)
        val last = CheckRecord("2", peer.id, peer.name, "uncheck", 2)
        val row = item("x").copy(lastRecord = last, recordCount = 2)
        val repo = Fake(listOf(todo(items = listOf(row))))
        val model = TodoListViewModel(repo)
        model.show("t1")
        repo.fetchHistory = { listOf(first, last) }
        assertEquals(0, repo.historyCalls)
        model.toggleHistory(row)
        assertEquals(listOf(last, first), model.histories["x"]?.rows)
        model.withdrawInvite("demo")
        assertEquals(1, repo.historyCalls)
        repo.todos = listOf(todo(items = listOf(row.copy(recordCount = 3, lastRecord = first.copy(id = "3")))))
        repo.fetchHistory = { throw java.io.IOException() }
        model.withdrawInvite("demo")
        assertTrue(model.histories.getValue("x").failed)
        assertTrue(model.histories.getValue("x").rows.isEmpty())
        assertEquals("3", model.todo?.items?.single()?.lastRecord?.id)
        repo.fetchHistory = { listOf(first, last, first.copy(id = "3")) }
        model.toggleHistory(model.todo!!.items.single())
        assertEquals("3", model.histories.getValue("x").rows.first().id)
        repo.todos = listOf(todo())
        model.withdrawInvite("demo")
        assertTrue(model.histories.isEmpty())
    }

    @Test fun lateHistoryCannotRepopulateAfterSignOut() {
        val row = item("x").copy(recordCount = 2)
        val repo = Fake(listOf(todo(items = listOf(row))))
        val deferred = kotlinx.coroutines.CompletableDeferred<List<CheckRecord>>()
        repo.fetchHistory = { deferred.await() }
        val model = TodoListViewModel(repo)
        model.show("t1")
        model.toggleHistory(row)
        assertTrue(model.histories.getValue("x").loading)
        model.signOut()
        deferred.complete(listOf(CheckRecord("1", "u", "Ada", "check", 1)))
        assertTrue(model.histories.isEmpty())
    }

    @Test fun recordLabelsUseLocalDayAndUnknownActionFallback() {
        val zone = java.time.ZoneId.of("Asia/Shanghai")
        val at = java.time.Instant.parse("2025-12-31T17:02:00Z").toEpochMilli()
        val day = java.time.LocalDate.of(2026, 1, 1)
        assertEquals("今天 01:02", recordTime(at, zone, day))
        assertEquals("01-01 01:02", recordTime(at, zone, day.plusDays(1)))
        assertEquals("2026-01-01 01:02", recordTime(at, zone, day.plusYears(1)))
        assertEquals("操作", CheckRecord("1", "u", "Ada", "unknown", at).actionLabel)
    }

    private inner class Fake(var todos: List<Todo>, var pending: List<ReceivedInvite> = emptyList()) : TodoRepository {
        var createFailure: Exception? = null
        var archiveFailure: Exception? = null
        var refreshFailure: Exception? = null
        var refreshes = 0

        override val endpoint = "http://localhost"
        override var signedIn = true
        override var cards = true
        override fun cached(): Snapshot = Snapshot(me, todos)
        override suspend fun refresh(): Snapshot {
            refreshes++
            refreshFailure?.let { throw it }
            return cached()
        }
        override suspend fun authenticate(endpoint: String, name: String, password: String, register: Boolean) = Unit
        override suspend fun logout() = clearSession()
        override fun clearSession() { signedIn = false }

        override suspend fun create(title: String, invitees: List<String>): CreatedTodo {
            createFailure?.let { throw it }
            return CreatedTodo("new", invitees.size)
        }
        var recent: suspend () -> List<Member> = { listOf(peer) }
        override suspend fun recentCollaborators(): List<Member> = recent()
        override suspend fun receivedInvites(): List<ReceivedInvite> = pending
        override suspend fun sendInvite(id: String, target: String, byUsername: Boolean) = Unit
        override suspend fun withdrawInvite(id: String, inviteId: String) = Unit
        var responses = 0
        val previews = mutableListOf<String>()
        val joins = mutableListOf<String>()
        var previewFailure: Exception? = null
        var joinFailure: Exception? = null
        override suspend fun previewInvite(code: String): InvitePreview {
            previews += code
            previewFailure?.let { throw it }
            return InvitePreview("t1", "周末采购", peer, 1_800_000_000_000L)
        }
        override suspend fun join(code: String): String {
            joins += code
            joinFailure?.let { throw it }
            todos = todos + todo("t1", shared = true, ownerId = peer.id, creator = peer, members = listOf(peer, me))
            return "t1"
        }
        override suspend fun respondToInvite(id: String, accept: Boolean) {
            responses++
            pending = pending.filterNot { it.id == id }
            if (accept) {
                todos = todos.map { entry ->
                    if (entry.id == "t1") entry.copy(members = (entry.members + peer).distinctBy { it.id }) else entry
                }
            }
        }
        // A list the board no longer holds is still archived by the service.
        override suspend fun archive(id: String, archived: Boolean): Boolean {
            archiveFailure?.let { throw it }
            todos = todos.map { if (it.id == id) it.copy(archivedByMe = archived) else it }
            return archived
        }
        override fun archiveOrigin(id: String): String? = origins[id]
        override fun setArchiveOrigin(id: String, origin: String?) { origins[id] = origin }
        override suspend fun avatar(path: String): android.graphics.Bitmap? = null
        override suspend fun profile(): Profile = Profile("Alice", null, null)
        override suspend fun memberProfile(userId: String): Profile = Profile("Ben", null, null)
        override suspend fun updateProfile(original: Profile, edited: Profile): Profile = edited
        override suspend fun invite(id: String): String = error("Unexpected invite")
        override suspend fun remove(id: String, userId: String) = Unit
        override suspend fun delete(id: String, itemId: String?) {
            todos = if (itemId == null) todos.filterNot { it.id == id } else todos.map { entry ->
                if (entry.id != id) entry else entry.copy(items = entry.items.filterNot { it.id == itemId })
            }
        }
        override suspend fun acquire(id: String): Lease = error("Unexpected acquire")
        override suspend fun renew(id: String, lease: String) = Unit
        override suspend fun release(id: String, lease: String) = Unit
        override suspend fun save(draft: Draft) = Unit
        var historyCalls = 0
        var fetchHistory: suspend () -> List<CheckRecord> = { emptyList() }
        override suspend fun records(id: String, item: String): List<CheckRecord> {
            historyCalls++
            return fetchHistory()
        }
        override suspend fun check(id: String, item: String, done: Boolean) = Unit
        override fun draft(id: String, item: String?): Draft? = null
        override fun store(draft: Draft) = Unit
        override fun discard(id: String, item: String?) = Unit
    }
}
