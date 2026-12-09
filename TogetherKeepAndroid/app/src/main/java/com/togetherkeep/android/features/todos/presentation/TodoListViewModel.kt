package com.togetherkeep.android.features.todos.presentation

import android.os.SystemClock
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.togetherkeep.android.features.todos.domain.*
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

enum class Page { LOGIN, BOARD, DETAIL, READ, WRITE, PROFILE, MEMBER_PROFILE }
enum class Filter(val label: String) { ALL("全部"), PERSONAL("个人"), SHARED("协作") }

class TodoListViewModel(private val repository: TodoRepository) : ViewModel() {
    var page by mutableStateOf(if (repository.signedIn) Page.BOARD else Page.LOGIN); private set
    var snapshot by mutableStateOf(repository.cached()); private set
    var selected by mutableStateOf(""); private set
    var readItem by mutableStateOf(""); private set
    var editor by mutableStateOf<Draft?>(null); private set
    var compareWith by mutableStateOf<TodoItem?>(null); private set
    var cards by mutableStateOf(repository.cards); private set
    var filter by mutableStateOf(Filter.ALL)
    var message by mutableStateOf(""); private set
    var offline by mutableStateOf(false); private set
    var busy by mutableStateOf(false); private set
    var invitation by mutableStateOf(""); private set
    var profile by mutableStateOf<Profile?>(null); private set
    var profileDraft by mutableStateOf<Profile?>(null); private set
    var memberProfile by mutableStateOf<Profile?>(null); private set
    private var memberProfileId: String? = null
    val service get() = repository.endpoint
    val todo get() = snapshot?.todos?.find { it.id == selected }
    private val network = Mutex()
    private var poll: Job? = null
    private var renewed = 0L

    fun foreground() {
        if (poll?.isActive == true) return
        poll = viewModelScope.launch {
            while (true) {
                if (repository.signedIn) {
                    network.withLock {
                        try {
                            val draft = editor
                            if (draft != null && !draft.pending && draft.lease.isNotBlank() &&
                                SystemClock.elapsedRealtime() - renewed >= 20_000) {
                                try {
                                    repository.renew(draft.todoId, draft.lease)
                                    renewed = SystemClock.elapsedRealtime()
                                } catch (e: ApiFailure) {
                                    if (e.status !in listOf(403, 409, 423)) throw e
                                    val current = editor
                                    if (current != null && current.lease == draft.lease) setDraft(current.copy(lease = ""))
                                }
                            }
                            refresh()
                        } catch (e: CancellationException) { throw e }
                        catch (e: Exception) { handle(e, quiet = true) }
                    }
                }
                delay(2_000)
            }
        }
    }
    fun background() { poll?.cancel(); poll = null }
    private fun setDraft(d: Draft) { repository.store(d); editor = d }
    private suspend fun refresh() {
        val latest = repository.refresh()
        offline = false
        snapshot = latest
        if (page in listOf(Page.DETAIL, Page.READ, Page.WRITE) && todo == null) {
            editor = null; compareWith = null; page = Page.BOARD
            message = "此 Todo 的访问权限已变更"
            return
        }
        val draft = editor
        if (draft != null && draft.lease.isNotEmpty() && !draft.pending && todo?.lock?.mine != true) {
            setDraft(draft.copy(lease = ""))
            message = "编辑锁已释放，草稿已保留"
        }
    }
    private fun reset() {
        repository.clearSession()
        page = Page.LOGIN; snapshot = null; editor = null; selected = ""; compareWith = null
        invitation = ""; offline = false; filter = Filter.ALL
        profile = null; profileDraft = null
        memberProfile = null; memberProfileId = null
    }
    private fun handle(e: Exception, quiet: Boolean = false) {
        if (e is ApiFailure && e.status == 401 && repository.signedIn) reset()
        if (e is java.io.IOException) offline = true
        if (!quiet || e is ApiFailure && e.status == 401) {
            message = if (e is java.io.IOException) "连接失败，请检查服务地址和网络后重试。" else e.message ?: "操作失败，请重试"
        }
    }
    private fun action(refreshAfter: Boolean = true, block: suspend () -> Unit) {
        if (busy) return
        busy = true; message = ""
        viewModelScope.launch {
            try {
                network.withLock {
                    block()
                    if (refreshAfter && repository.signedIn) refresh()
                }
            } catch (e: CancellationException) { throw e }
            catch (e: Exception) { handle(e) }
            finally { busy = false }
        }
    }
    fun authenticate(url: String, username: String, password: String, register: Boolean) = action {
        repository.authenticate(url, username, password, register)
        snapshot = repository.cached(); cards = repository.cards; page = Page.BOARD
    }
    fun signOut() = action(false) {
        try { repository.logout() }
        catch (_: java.io.IOException) { message = "已在此设备退出，服务端编辑锁将在到期后释放" }
        finally { reset() }
    }
    fun localNetworkDenied() { message = "连接这台局域网服务器需要附近设备权限，可在系统设置中允许。" }
    fun dismissMessage() { message = "" }
    fun switchView(value: Boolean) { cards = value; repository.cards = value }
    fun show(id: String) { selected = id; page = Page.DETAIL; message = ""; invitation = "" }
    fun board() { page = Page.BOARD; message = ""; invitation = "" }
    fun openProfile() = action(false) {
        profile = repository.profile()
        profileDraft = null
        offline = false
        page = Page.PROFILE
    }
    fun openMemberProfile(userId: String) {
        if (busy || page != Page.DETAIL || userId == snapshot?.user?.id ||
            todo?.members?.any { it.id == userId } != true) return
        memberProfileId = userId
        page = Page.MEMBER_PROFILE
        reloadMemberProfile()
    }
    fun reloadMemberProfile() {
        val userId = memberProfileId ?: return
        if (busy || page != Page.MEMBER_PROFILE) return
        memberProfile = null
        action(false) {
            memberProfile = repository.memberProfile(userId)
            offline = false
        }
    }
    fun backFromMemberProfile() {
        if (busy) return
        memberProfile = null
        memberProfileId = null
        if (todo == null) board() else show(selected)
    }
    fun editProfile() {
        if (!busy) profileDraft = profile
    }
    fun changeProfile(draft: Profile) {
        if (!busy && profileDraft != null) profileDraft = draft
    }
    fun backFromProfile() {
        if (busy) return
        message = ""
        if (profileDraft != null) profileDraft = null
        else {
            profile = null
            board()
        }
    }
    fun saveProfile() = action(false) {
        val original = profile ?: return@action
        val draft = profileDraft ?: return@action
        val name = draft.name.trim()
        if (name.isEmpty()) {
            message = "请输入姓名"
            return@action
        }
        val saved = repository.updateProfile(original, draft.copy(name = name))
        profile = saved
        profileDraft = null
        offline = false
        snapshot = snapshot?.let { it.copy(user = it.user.copy(name = saved.name)) }
    }
    fun create(title: String) = action { show(repository.create(title.trim())) }
    fun join(code: String) = action { show(repository.join(code.trim())) }
    fun invite() {
        val todoId = selected
        action(false) {
            val code = repository.invite(todoId)
            if (page == Page.DETAIL && selected == todoId) invitation = code
        }
    }
    fun clearInvitation() { invitation = "" }
    fun remove(user: String) = action { repository.remove(selected, user) }
    fun check(todo: Todo, item: TodoItem) = action { repository.check(todo.id, item.id, !item.done) }
    fun add() {
        if (busy) return
        setDraft(repository.draft(selected, null) ?: Draft(selected, null, ""))
        compareWith = null; page = Page.WRITE
    }
    fun open(item: TodoItem) {
        if (busy) return
        readItem = item.id
        val previous = repository.draft(selected, item.id)
        if (previous?.pending == true) {
            setDraft(previous); page = Page.WRITE; return
        }
        if (todo?.blocked == true || offline) { page = Page.READ; return }
        acquire(item, previous)
    }
    private fun acquire(item: TodoItem, previous: Draft?) = action {
        val id = selected
        // A restored process may still own an unexpired lease from this device.
        if (previous != null && previous.lease.isNotBlank() && todo?.lock?.mine == true) {
            try {
                repository.renew(id, previous.lease)
                renewed = SystemClock.elapsedRealtime()
                setDraft(previous); page = Page.WRITE
                compareWith = item.takeIf { it.version != previous.version }
                return@action
            } catch (e: ApiFailure) { if (e.status !in listOf(409,423)) throw e }
        }
        val locked = try { repository.acquire(id) } catch (e: ApiFailure) {
            if (e.status == 423) {
                if (previous == null) page = Page.READ
                refresh()
            }
            throw e
        }
        val latest = locked.todo.items.first { it.id == item.id }
        renewed = SystemClock.elapsedRealtime()
        snapshot = snapshot?.let { state -> state.copy(todos = state.todos.map { if (it.id == id) locked.todo else it }) }
        compareWith = latest.takeIf { previous != null && previous.version != latest.version }
        setDraft((previous ?: Draft(id, item.id, latest.text, latest.version)).copy(lease = locked.token))
        page = Page.WRITE
    }
    fun recover() {
        val draft = editor ?: return
        val item = todo?.items?.find { it.id == draft.itemId } ?: return
        acquire(item, draft)
    }
    fun compareConfirmed() {
        val latest = compareWith ?: return
        val draft = editor ?: return
        setDraft(draft.copy(version = latest.version)); compareWith = null
    }
    fun type(text: String) {
        val draft = editor ?: return
        if (!busy && !draft.pending) setDraft(draft.copy(text = text))
    }
    fun save() = action {
        val draft = editor ?: return@action
        if (compareWith != null || draft.text.isBlank()) return@action
        val pending = draft.copy(pending = true)
        setDraft(pending)
        try { repository.save(pending) }
        catch (e: ApiFailure) {
            if (e.status in 400..499) {
                val expired = draft.itemId != null && e.status in listOf(409,423)
                setDraft(draft.copy(pending = false, lease = if (expired) "" else draft.lease))
                if (expired && draft.lease.isNotEmpty()) {
                    try { repository.release(draft.todoId, draft.lease) }
                    catch (releaseError: ApiFailure) { if (releaseError.status !in listOf(409,423)) throw releaseError }
                }
            }
            throw e
        }
        repository.discard(draft.todoId, draft.itemId)
        editor = null; compareWith = null; page = Page.DETAIL
    }
    fun closeEditor(keep: Boolean) = action(false) {
        val draft = editor ?: return@action
        try {
            if (draft.lease.isNotBlank()) repository.release(draft.todoId, draft.lease)
        } catch (e: ApiFailure) {
            if (e.status !in listOf(409,423)) throw e
        } catch (_: java.io.IOException) {
            message = "设备离线，服务端会在编辑锁到期后解锁"
        }
        if (keep) repository.store(if (draft.pending) draft else draft.copy(lease = ""))
        else repository.discard(draft.todoId, draft.itemId)
        compareWith = null; editor = null; page = Page.DETAIL
        refresh()
    }
}
