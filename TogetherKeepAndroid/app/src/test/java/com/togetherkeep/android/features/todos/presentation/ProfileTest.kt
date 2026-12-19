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
class ProfileTest {
    private val original = Profile("旧姓名", null, null)
    private val replacement = Profile("新姓名", "new-avatar", "other")
    private val repository = ProfileRepository(original)
    private lateinit var model: TodoListViewModel

    @Before fun setUp() {
        Dispatchers.setMain(UnconfinedTestDispatcher())
        model = TodoListViewModel(repository)
        model.openProfile()
    }

    @After fun tearDown() = Dispatchers.resetMain()

    @Test fun legacyAccountCanEditAndCancelWithoutSaving() {
        assertEquals(Page.PROFILE, model.page)
        assertEquals(original, model.profile)
        assertEquals(original, model.profileDraft)
        model.changeProfile(replacement)
        model.backFromProfile()
        assertNull(model.profileDraft)
        assertEquals(original, model.profile)
        assertEquals(0, repository.updates)
    }

    @Test fun failedSaveKeepsPublishedProfileAndAllowsRetryOrCancel() {
        model.changeProfile(replacement)
        repository.reject = true
        model.saveProfile()
        assertEquals(original, repository.saved)
        assertEquals(original, model.profile)
        assertEquals(replacement, model.profileDraft)
        assertEquals("资料保存失败", model.message)
        model.backFromProfile()
        assertEquals(original, model.profile)
        assertNull(model.profileDraft)
    }

    @Test fun savedResponseBecomesVisibleAndReloadsAfterSignIn() {
        model.changeProfile(replacement.copy(name = " 新姓名 "))
        model.saveProfile()
        assertEquals(replacement, model.profile)
        assertNull(model.profileDraft)
        model.signOut()
        assertEquals(Page.LOGIN, model.page)
        assertNull(model.profile)
        model.authenticate(repository.endpoint, "account", "password", false)
        model.openProfile()
        assertEquals(replacement, model.profile)
    }

    @Test fun expiredSessionClearsSavedProfileAndDraft() {
        model.changeProfile(replacement)
        repository.expired = true
        model.saveProfile()
        assertEquals(Page.LOGIN, model.page)
        assertNull(model.profile)
        assertNull(model.profileDraft)
    }

    @Test fun memberProfileReloadsAndClearsOldValuesOnDenial() {
        model.backFromProfile()
        model.show("todo")
        model.openMemberProfile("peer")
        assertEquals(Page.MEMBER_PROFILE, model.page)
        assertEquals(original, model.memberProfile)
        assertNull(model.profileDraft)
        assertEquals(0, repository.updates)

        repository.peerProfile = replacement
        model.reloadMemberProfile()
        assertEquals(replacement, model.memberProfile)
        repository.memberError = ApiFailure(404, "资料不可查看")
        model.reloadMemberProfile()
        assertNull(model.memberProfile)
        assertEquals("资料不可查看", model.message)
        assertEquals(3, repository.memberReads)
    }

    @Test fun failedMemberReloadHidesDataAndCanRecover() {
        model.backFromProfile()
        model.show("todo")
        model.openMemberProfile("peer")
        repository.memberError = java.io.IOException("offline")
        model.reloadMemberProfile()
        assertNull(model.memberProfile)
        assertTrue(model.offline)
        repository.memberError = null
        model.reloadMemberProfile()
        assertEquals(original, model.memberProfile)
        assertFalse(model.offline)
        model.backFromMemberProfile()
        assertEquals(Page.DETAIL, model.page)
        assertNull(model.memberProfile)
    }

    private class ProfileRepository(var saved: Profile) : TodoRepository {
        override val endpoint = "http://localhost"
        override var signedIn = true
        override var cards = true
        var updates = 0
        var reject = false
        var expired = false
        var peerProfile = saved
        var memberError: Exception? = null
        var memberReads = 0

        override fun cached(): Snapshot {
            val me = Member("account", saved.name)
            val todo = Todo("todo", "Todo", me.id, listOf(me, Member("peer", peerProfile.name)),
                emptyList(), null, null)
            return Snapshot(me, listOf(todo))
        }
        override suspend fun authenticate(endpoint: String, name: String, password: String, register: Boolean) {
            signedIn = true
        }
        override suspend fun logout() = clearSession()
        override fun clearSession() { signedIn = false }
        override suspend fun refresh() = cached()
        override suspend fun profile() = saved
        override suspend fun memberProfile(userId: String): Profile {
            check(userId == "peer")
            memberReads++
            memberError?.let { throw it }
            return peerProfile
        }
        override suspend fun updateProfile(original: Profile, edited: Profile): Profile {
            updates++
            if (expired) throw ApiFailure(401, "会话已过期")
            if (reject) throw ApiFailure(400, "资料保存失败")
            saved = edited
            return saved
        }
        override suspend fun create(title: String, invitees: List<String>): CreatedTodo = error("Unexpected create")
        override suspend fun recentCollaborators(): List<Member> = error("Unexpected recent collaborators")
        override suspend fun receivedInvites(): List<ReceivedInvite> = error("Unexpected received invites")
        override suspend fun sendInvite(id: String, target: String, byUsername: Boolean): Unit = error("Unexpected send invite")
        override suspend fun withdrawInvite(id: String, inviteId: String): Unit = error("Unexpected withdraw invite")
        override suspend fun respondToInvite(id: String, accept: Boolean): Unit = error("Unexpected invite response")
        override suspend fun archive(id: String, archived: Boolean): Boolean = error("Unexpected archive")
        override fun archiveOrigin(id: String): String? = error("Unexpected archive origin")
        override fun setArchiveOrigin(id: String, origin: String?): Unit = error("Unexpected archive origin")
        override suspend fun avatar(path: String): android.graphics.Bitmap? = error("Unexpected avatar")
        override suspend fun previewInvite(code: String): InvitePreview = error("Unexpected invite preview")
        override suspend fun join(code: String): String = error("Unexpected join")
        override suspend fun invite(id: String): String = error("Unexpected invite")
        override suspend fun remove(id: String, userId: String): Unit = error("Unexpected remove")
        override suspend fun delete(id: String, itemId: String?): Unit = error("Unexpected delete")
        override suspend fun acquire(id: String): Lease = error("Unexpected acquire")
        override suspend fun renew(id: String, lease: String): Unit = error("Unexpected renew")
        override suspend fun release(id: String, lease: String): Unit = error("Unexpected release")
        override suspend fun save(draft: Draft): Unit = error("Unexpected save")
        override suspend fun records(id: String, item: String): List<CheckRecord> = error("Unexpected records")
        override suspend fun check(id: String, item: String, done: Boolean): Unit = error("Unexpected check")
        override fun draft(id: String, item: String?): Draft? = error("Unexpected draft")
        override fun store(draft: Draft): Unit = error("Unexpected store")
        override fun discard(id: String, item: String?): Unit = error("Unexpected discard")
    }
}
