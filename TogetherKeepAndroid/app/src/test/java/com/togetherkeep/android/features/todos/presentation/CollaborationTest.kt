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
        invites: List<SentInvite> = emptyList()
    ) = Todo(id, "Todo", me.id, if (shared) listOf(me, peer) else listOf(me), emptyList(), null, null,
        titleVersion = 1, archivedByMe = archived, creator = me, invites = invites)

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

    @Test fun unarchiveReturnsToTheTabRecordedWhenArchiveStarted() {
        val repository = Fake(todo())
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

    @Test fun invalidInviteeResponseMarksChipsAndKeepsCreateForm() {
        val repository = Fake(todo())
        repository.createFailure = ApiFailure(400, "部分协作人不可用", "invalid_invitee", setOf("gone"))
        val model = TodoListViewModel(repository)
        model.openCreate()

        model.create("Trip", listOf("peer", "gone"))

        assertEquals(setOf("gone"), model.invalidInvitees)
        assertEquals("部分协作人不可用", model.message)
        assertTrue("Create dialog must stay open so chips can be removed", model.createOpen)
        assertEquals(Page.BOARD, model.page)
    }

    @Test fun removingAnInvalidInviteeClearsItsMark() {
        val repository = Fake(todo())
        repository.createFailure = ApiFailure(400, "部分协作人不可用", "invalid_invitee", setOf("gone"))
        val model = TodoListViewModel(repository)
        model.openCreate()
        model.create("Trip", listOf("gone"))
        assertEquals(setOf("gone"), model.invalidInvitees)

        model.clearInvalidInvitee("gone")

        assertTrue(model.invalidInvitees.isEmpty())
    }

    @Test fun successfulCreateClosesTheCreateDialogState() {
        val repository = Fake(todo())
        val model = TodoListViewModel(repository)
        model.openCreate()
        assertTrue(model.createOpen)

        model.create("Trip", listOf("peer"))

        assertFalse("A completed create must not leave the form able to submit again", model.createOpen)
        assertTrue(model.notice.startsWith("已发送"))
    }

    @Test fun laterActionsDoNotClearAnExistingNotice() {
        val repository = Fake(todo())
        val model = TodoListViewModel(repository)
        model.openCreate()
        model.create("Trip", listOf("peer"))
        val notice = model.notice
        assertTrue(notice.startsWith("已发送"))
        val item = TodoItem("i1", "Task", false, 1, null)

        model.check(model.snapshot!!.todos.single(), item)

        assertEquals(notice, model.notice)
    }

    @Test fun unarchiveFallsBackToAllWhenOriginNoLongerHoldsTheTodo() {
        val repository = Fake(todo(shared = true))
        val model = TodoListViewModel(repository)
        model.filter = Filter.SHARED
        model.setArchived(model.snapshot!!.todos.single())
        assertEquals("SHARED", origins["t1"])

        // The Todo is no longer shared when the user unarchives it.
        val nowPersonal = model.snapshot!!.todos.single().copy(members = listOf(me), archivedByMe = true)
        model.setArchived(nowPersonal)

        assertEquals(Filter.ALL, model.filter)
        assertNull(origins["t1"])
    }

    @Test fun acceptingAnInviteSwitchesToSharedAndDropsItFromPending() {
        val repository = Fake(
            todo(shared = false, invites = listOf(SentInvite("i1", peer, InviteStatus.PENDING))),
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

    private inner class Fake(var current: Todo, var pending: List<ReceivedInvite> = emptyList()) : TodoRepository {
        var createFailure: Exception? = null

        override val endpoint = "http://localhost"
        override var signedIn = true
        override var cards = true
        override fun cached(): Snapshot = Snapshot(me, listOf(current))
        override suspend fun refresh(): Snapshot = cached()
        override suspend fun authenticate(endpoint: String, name: String, password: String, register: Boolean) = Unit
        override suspend fun logout() = clearSession()
        override fun clearSession() { signedIn = false }

        override suspend fun create(title: String, invitees: List<String>): CreatedTodo {
            createFailure?.let { throw it }
            return CreatedTodo("new", invitees.size)
        }
        override suspend fun recentCollaborators(): List<Member> = listOf(peer)
        override suspend fun receivedInvites(): List<ReceivedInvite> = pending
        override suspend fun sendInvite(id: String, target: String, byUsername: Boolean) = Unit
        override suspend fun withdrawInvite(id: String, inviteId: String) = Unit
        override suspend fun respondToInvite(id: String, accept: Boolean) {
            pending = pending.filterNot { it.id == id }
            if (accept) current = current.copy(members = (current.members + peer).distinctBy { it.id })
        }
        override suspend fun archive(id: String, archived: Boolean): Boolean = archived
        override fun archiveOrigin(id: String): String? = origins[id]
        override fun setArchiveOrigin(id: String, origin: String?) { origins[id] = origin }
        override suspend fun avatar(path: String): android.graphics.Bitmap? = null
        override suspend fun profile(): Profile = Profile("Alice", null, null)
        override suspend fun memberProfile(userId: String): Profile = Profile("Ben", null, null)
        override suspend fun updateProfile(original: Profile, edited: Profile): Profile = edited
        override suspend fun join(code: String): String = error("Unexpected join")
        override suspend fun invite(id: String): String = error("Unexpected invite")
        override suspend fun remove(id: String, userId: String) = Unit
        override suspend fun delete(id: String, itemId: String?) = Unit
        override suspend fun acquire(id: String): Lease = error("Unexpected acquire")
        override suspend fun renew(id: String, lease: String) = Unit
        override suspend fun release(id: String, lease: String) = Unit
        override suspend fun save(draft: Draft) = Unit
        override suspend fun check(id: String, item: String, done: Boolean) = Unit
        override fun draft(id: String, item: String?): Draft? = null
        override fun store(draft: Draft) = Unit
        override fun discard(id: String, item: String?) = Unit
    }
}
