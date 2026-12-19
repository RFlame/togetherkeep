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
import java.util.UUID

enum class Page { LOGIN, BOARD, DETAIL, READ, WRITE, PROFILE, MEMBER_PROFILE }
enum class Filter(val label: String) {
    ALL("全部"), PERSONAL("个人"), SHARED("协作"), ARCHIVED("归档");

    fun includes(todo: Todo): Boolean = when (this) {
        ALL -> !todo.archivedByMe
        PERSONAL -> !todo.archivedByMe && !todo.shared
        SHARED -> !todo.archivedByMe && todo.shared
        ARCHIVED -> todo.archivedByMe
    }
}
data class EditableContent(val text: String, val version: Int)

/** 设计稿 `recentNames()` 只取前 20 位最近协作人（鸿蒙端同样封顶 20）。 */
private const val RECENT_LIMIT = 20

class TodoListViewModel(private val repository: TodoRepository) : ViewModel() {
    var page by mutableStateOf(if (repository.signedIn) Page.BOARD else Page.LOGIN); private set
    var snapshot by mutableStateOf(repository.cached()); private set
    var selected by mutableStateOf(""); private set
    var readItem by mutableStateOf(""); private set
    var editor by mutableStateOf<Draft?>(null); private set
    var compareWith by mutableStateOf<EditableContent?>(null); private set
    var cards by mutableStateOf(repository.cards); private set
    var filter by mutableStateOf(Filter.ALL)
    var message by mutableStateOf(""); private set
    var notice by mutableStateOf(""); private set
    // The create dialog lives in the ViewModel so it survives a configuration change:
    // a stale composition callback must not be able to leave the form open after a
    // successful create (which previously allowed a duplicate Todo).
    var createOpen by mutableStateOf(false); private set
    var offline by mutableStateOf(false); private set
    var busy by mutableStateOf(false); private set
    var invitation by mutableStateOf(""); private set
    var openMembersOnDetail by mutableStateOf(false); private set
    var recentCollaborators by mutableStateOf<List<Member>?>(null); private set
    var invalidInvitees by mutableStateOf<Set<String>>(emptySet()); private set
    var receivedInvites by mutableStateOf<List<ReceivedInvite>>(emptyList()); private set
    // 面板上的浮层："" / "join" / "invites" / "early" / "logout"。放在 ViewModel 里，
    // 「拒绝邀请」后落到「协作邀请」页这类跳转才能被单元测试覆盖。
    var dialog by mutableStateOf(""); private set
    var joinCode by mutableStateOf(""); private set
    var joinPreview by mutableStateOf<InvitePreview?>(null); private set
    var joinBanner by mutableStateOf(""); private set
    private var previewCode = ""
    var profile by mutableStateOf<Profile?>(null); private set
    var profileDraft by mutableStateOf<Profile?>(null); private set
    var memberProfile by mutableStateOf<Profile?>(null); private set
    private var memberProfileId: String? = null
    val service get() = repository.endpoint
    val todo get() = snapshot?.todos?.find { it.id == selected }
    data class History(val count: Int, val rows: List<CheckRecord> = emptyList(),
                       val loading: Boolean = true, val failed: Boolean = false, private val attempt: Any = Any())
    var histories by mutableStateOf<Map<String, History>>(emptyMap())
        private set

    fun toggleHistory(item: TodoItem) {
        val current = histories[item.id]
        if (current == null || current.failed) {
            if (item.recordCount > 1) loadHistory(selected, item)
        } else histories = histories - item.id
    }

    private fun loadHistory(id: String, item: TodoItem) {
        val attempt = History(item.recordCount)
        histories = histories + (item.id to attempt)
        viewModelScope.launch {
            try {
                val rows = repository.records(id, item.id).asReversed()
                if (histories[item.id] === attempt) {
                    histories = histories + (item.id to attempt.copy(rows = rows, loading = false))
                }
            } catch (e: CancellationException) { throw e }
            catch (e: Exception) {
                if (histories[item.id] !== attempt) return@launch
                if (e is ApiFailure && e.status == 401) handle(e)
                else histories = histories + (item.id to attempt.copy(loading = false, failed = true))
            }
        }
    }

    private fun syncHistory(previous: Todo?, current: Todo?) {
        if (histories.isEmpty()) return
        val items = current?.items.orEmpty().associateBy { it.id }
        for ((key, state) in histories) {
            val item = items[key]
            if (item == null || item.recordCount < 2) histories = histories - key
            else if (state.count != item.recordCount || previous?.members != current?.members ||
                previous?.items?.find { it.id == key }?.lastRecord != item.lastRecord) {
                loadHistory(selected, item)
            }
        }
    }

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
                            receivedInvites = repository.receivedInvites()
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
        val previous = todo
        snapshot = latest
        syncHistory(previous, todo)
        if (page in listOf(Page.DETAIL, Page.READ, Page.WRITE) && todo == null) {
            editor = null; compareWith = null; page = Page.BOARD
            message = "此 Todo 已删除或无法访问"
            return
        }
        val draft = editor
        if (draft != null && draft.lease.isNotEmpty() && !draft.pending && todo?.lock?.mine != true) {
            setDraft(draft.copy(lease = ""))
            message = "编辑锁已释放，草稿已保留"
        }
    }
    private fun reset() {
        histories = emptyMap()
        repository.clearSession()
        page = Page.LOGIN; snapshot = null; editor = null; selected = ""; compareWith = null
        invitation = ""; offline = false; filter = Filter.ALL
        notice = ""
        createOpen = false
        openMembersOnDetail = false
        recentCollaborators = null
        invalidInvitees = emptySet()
        receivedInvites = emptyList()
        dialog = ""
        joinCode = ""; joinPreview = null; joinBanner = ""; previewCode = ""
        profile = null; profileDraft = null
        memberProfile = null; memberProfileId = null
    }
    private fun failureText(e: Exception): String = when {
        e is ApiFailure && (e.code == "members_full" || e.status == 409 && e.message?.startsWith("成员已满") == true) -> "成员已满"
        e is java.io.IOException -> "连接失败，请检查服务地址和网络后重试。"
        else -> e.message ?: "操作失败，请重试"
    }
    private fun handle(e: Exception, quiet: Boolean = false) {
        if (e is ApiFailure && e.status == 401 && repository.signedIn) {
            reset()
            message = "请重新登录"
            return
        }
        if (e is java.io.IOException) offline = true
        if (!quiet || e is ApiFailure && e.status == 401) message = failureText(e)
    }
    /** 加入页动作的失败不进通用消息行，而是回到加入页顶部的横幅。 */
    private fun joinFailure(e: Exception) {
        if (e is ApiFailure && e.status == 401 && repository.signedIn) {
            handle(e)
            return
        }
        if (e is java.io.IOException) offline = true
        joinBanner = failureText(e)
    }
    private fun action(refreshAfter: Boolean = true, failureMessage: String? = null, block: suspend () -> Unit) {
        if (busy) {
            message = "正在处理上一个操作，请稍候"
            return
        }
        busy = true; message = ""
        viewModelScope.launch {
            try {
                network.withLock {
                    block()
                    if (refreshAfter && repository.signedIn) refresh()
                }
            } catch (e: CancellationException) { throw e }
            catch (e: Exception) {
                handle(e)
                if (failureMessage != null && page != Page.LOGIN) message = failureMessage
            }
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
    fun dismissNotice() { notice = "" }
    fun openCreate() {
        if (busy) return
        message = ""
        invalidInvitees = emptySet()
        createOpen = true
    }
    fun closeCreate() { if (!busy) createOpen = false }
    fun clearInvalidInvitee(userId: String) { invalidInvitees = invalidInvitees - userId }
    fun switchView(value: Boolean) { cards = value; repository.cards = value }
    fun show(id: String, members: Boolean = false) {
        if (selected != id) histories = emptyMap()
        selected = id; page = Page.DETAIL; message = ""; invitation = ""; openMembersOnDetail = members
        dialog = ""; joinPreview = null; joinBanner = ""
    }
    fun board() {
        histories = emptyMap(); page = Page.BOARD; message = ""; invitation = ""; openMembersOnDetail = false
        dialog = ""; joinPreview = null; joinBanner = ""
    }
    /** 每次打开加入页都从空码开始（设计稿 go-join / cancel-join 都清空邀请码）；失败重试时页面不关，输入保留。 */
    fun openJoin() { message = ""; joinBanner = ""; joinPreview = null; joinCode = ""; dialog = "join" }
    fun openInvites() { message = ""; dialog = "invites" }
    fun openGuidance() { dialog = "early" }
    fun openLogout() { dialog = "logout" }
    fun closeDialog() { dialog = "" }
    fun dismissMembers() { openMembersOnDetail = false }
    fun create(title: String, invitees: List<String>) = action(false) {
        invalidInvitees = emptySet()
        val result = try {
            repository.create(title.trim(), invitees)
        } catch (e: ApiFailure) {
            if (e.code == "invalid_invitee") invalidInvitees = e.invalidUserIds
            throw e
        }
        createOpen = false
        filter = Filter.ALL
        if (invitees.isNotEmpty()) {
            notice = "已发送 ${result.invitationsSent} 个邀请，对方确认后加入"
        }
        refresh()
        if (snapshot?.todos?.any { it.id == result.id } == true) show(result.id)
    }
    /** 设计稿 `recentNames()` 只取前 20 位最近协作人（鸿蒙端同样封顶 20）。 */
    fun loadRecentCollaborators() = action(refreshAfter = false) {
        recentCollaborators = null
        recentCollaborators = repository.recentCollaborators().take(RECENT_LIMIT)
    }
    /** 成员页「定向邀请」的快捷按钮：静默读取最近协作人；读取失败或会话已结束时不做任何提示。 */
    fun loadRecentCollaboratorsQuietly() {
        viewModelScope.launch {
            try {
                val people = repository.recentCollaborators().take(RECENT_LIMIT)
                if (repository.signedIn) recentCollaborators = people
            } catch (e: CancellationException) { throw e }
            catch (_: Exception) { }
        }
    }
    suspend fun avatar(path: String) = repository.avatar(path)
    fun respondToInvite(id: String, accept: Boolean, handled: () -> Unit) = action(false) {
        val invitation = receivedInvites.firstOrNull { it.id == id } ?: return@action
        repository.respondToInvite(id, accept)
        receivedInvites = receivedInvites.filterNot { it.id == id }
        refresh()
        if (accept) {
            filter = Filter.SHARED
            if (snapshot?.todos?.any { it.id == invitation.todoId } == true) show(invitation.todoId)
        } else {
            // 设计稿 decline-invite：回到「协作邀请」页并提示。
            notice = "已拒绝邀请"
        }
        handled()
    }
    fun withdrawInvite(inviteId: String) = action { repository.withdrawInvite(selected, inviteId) }
    fun sendInvite(target: String, byUsername: Boolean = false, sent: () -> Unit = {}) = action {
        repository.sendInvite(selected, target.trim(), byUsername)
        sent()
        notice = "邀请已发送，等待对方确认"
    }
    fun setArchived(todo: Todo) {
        if (busy) {
            message = "正在处理上一个操作，请稍候"
            return
        }
        // Capture the tab the archive started from before the request: the user may
        // switch tabs while it is in flight, and unarchive must return to the origin.
        val origin = filter.name
        action(failureMessage = "操作失败，请重试") {
            val archived = repository.archive(todo.id, !todo.archivedByMe)
            snapshot = snapshot?.let { state ->
                state.copy(todos = state.todos.map { if (it.id == todo.id) it.copy(archivedByMe = archived) else it })
            }
            // The service already holds the new state, so a list that is gone locally
            // must not skip the origin bookkeeping, the filter restore or the notice.
            if (archived) {
                repository.setArchiveOrigin(todo.id, origin)
            } else {
                val recorded = repository.archiveOrigin(todo.id)
                repository.setArchiveOrigin(todo.id, null)
                // Prefer the tab the archive started from; when that tab no longer holds
                // this Todo — or the Todo is gone locally — fall back to 全部.
                val current = todoById(todo.id)
                filter = Filter.entries.firstOrNull { it.name == recorded && current != null && it.includes(current) }
                    ?: Filter.ALL
                if (selected == todo.id) board()
            }
            notice = if (archived) "已归档" else "已取消归档"
        }
    }
    /** 面板动作按清单 id 重新解析：面板只能作用于打开它的那张清单。 */
    fun archiveById(id: String) { todoById(id)?.let { setArchived(it) } }
    fun deleteFromBoard(id: String) { todoById(id)?.let { delete(it, null, fromBoard = true) } }
    fun todoById(id: String): Todo? = snapshot?.todos?.find { it.id == id }
    /** 清单是否由当前登录账号创建；创建者缺失时按他人处理。 */
    fun isMine(todo: Todo): Boolean {
        val accountId = snapshot?.user?.id ?: return false
        val creator = todo.creatorId ?: return false
        return creator == accountId
    }
    /** 创建者行显示的名字：本人显示「我」，创建者缺失时显示「创建者」。 */
    fun creatorName(todo: Todo): String = if (isMine(todo)) "我" else (todo.owner?.displayName ?: "创建者")
    fun openProfile() = action(false) {
        profile = repository.profile()
        profileDraft = profile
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
        if (todo == null) board() else show(selected, members = true)
    }
    fun changeProfile(draft: Profile) {
        if (!busy && profileDraft != null) profileDraft = draft
    }
    fun backFromProfile() {
        if (busy) return
        message = ""
        profileDraft = null
        board()
    }
    fun saveProfile() = action() {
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
        board()
    }
    /** 「查看邀请」：归一化后只读核对邀请码，成功进入确认邀请页，失败留在加入页并显示横幅。 */
    fun previewJoin() {
        val code = joinCode.trim().uppercase()
        if (busy || code.isEmpty()) return
        joinCode = code
        joinBanner = ""
        busy = true; message = ""
        viewModelScope.launch {
            try {
                network.withLock {
                    val preview = repository.previewInvite(code)
                    previewCode = code
                    joinPreview = preview
                }
            } catch (e: CancellationException) { throw e }
            catch (e: Exception) { joinFailure(e) }
            finally { busy = false }
        }
    }
    /** 「仅加入这张清单」：成功进入清单详情，失败回到加入页并显示横幅；加入成功后刷新失败则回到面板并提示。 */
    fun confirmJoin() {
        if (busy || joinPreview == null) return
        busy = true; message = ""
        viewModelScope.launch {
            try {
                network.withLock {
                    val id = repository.join(previewCode)
                    joinPreview = null; joinBanner = ""; joinCode = ""; previewCode = ""
                    show(id)
                    // 加入已经成功：之后刷新失败不能再回加入页横幅（页面已切到详情）。
                    try { refresh() }
                    catch (e: CancellationException) { throw e }
                    catch (e: Exception) {
                        // 刷新失败时详情页没有内容可显示：回到面板并说明，而不是停在空白页上。
                        handle(e, quiet = true)
                        if (repository.signedIn) {
                            board()
                            notice = "已加入清单，正在同步最新内容"
                        }
                    }
                }
            } catch (e: CancellationException) { throw e }
            catch (e: Exception) {
                joinPreview = null
                joinFailure(e)
            }
            finally { busy = false }
        }
    }
    /** 「拒绝邀请」：不发任何请求，邀请码未被使用，落到「协作邀请」页并提示。 */
    fun declineJoinPreview() {
        if (busy) return
        joinPreview = null; joinBanner = ""; joinCode = ""; previewCode = ""
        message = ""
        dialog = "invites"
        notice = "已拒绝邀请"
    }
    /** 确认邀请页的「返回」：回到加入页，输入保留，横幅清空。 */
    fun leaveJoinPreview() {
        if (busy) return
        joinPreview = null; joinBanner = ""
    }
    fun editJoinCode(value: String) { joinCode = value; joinBanner = "" }
    fun showJoinBanner(text: String) { joinBanner = text }
    fun invite() {
        val todoId = selected
        action(false) {
            val code = repository.invite(todoId)
            if (page == Page.DETAIL && selected == todoId) invitation = code
        }
    }
    fun clearInvitation() { invitation = "" }
    fun remove(user: String) = action {
        val todoId = selected
        repository.remove(todoId, user)
        // Losing my own membership ends my archive origin for that list.
        if (user == snapshot?.user?.id) repository.setArchiveOrigin(todoId, null)
    }
    fun canDelete(creator: String?) = !creator.isNullOrBlank() && creator == snapshot?.user?.id
    fun delete(todo: Todo, item: TodoItem?, fromBoard: Boolean = false) = action(
        failureMessage = if (fromBoard) "操作失败，请重试" else null
    ) {
        val current = snapshot?.todos?.find { it.id == todo.id } ?: return@action
        if ((!fromBoard && selected != todo.id) || current.blocked || offline) return@action
        val creator = if (item == null) current.ownerId else current.items.find { it.id == item.id }?.creatorId
        if (current.titleVersion == null || !canDelete(creator)) return@action
        try { repository.delete(todo.id, item?.id) }
        catch (e: ApiFailure) { refresh(); throw e }
        snapshot = snapshot?.let { state ->
            state.copy(todos = state.todos.mapNotNull { entry ->
                when {
                    entry.id != todo.id -> entry
                    item == null -> null
                    else -> entry.copy(items = entry.items.filterNot { it.id == item.id })
                }
            })
        }
        if (item == null) {
            board()
            // A deleted list can never come back, so its local archive origin goes too.
            repository.setArchiveOrigin(todo.id, null)
            repository.discard(todo.id, null)
            repository.discard(todo.id, Draft.TITLE_KEY)
            current.items.forEach { repository.discard(todo.id, it.id) }
        } else {
            histories = histories - item.id
            repository.discard(todo.id, item.id)
        }
    }
    fun check(todo: Todo, item: TodoItem) = action {
        val previous = snapshot ?: return@action
        val current = previous.todos.find { it.id == todo.id } ?: return@action
        if (current.blocked || offline) return@action
        val original = current.items.find { it.id == item.id } ?: return@action
        val checked = original.copy(done = !original.done)
        val updated = current.copy(items = current.items.map { if (it.id == checked.id) checked else it })
        snapshot = previous.copy(todos = previous.todos.map { if (it.id == updated.id) updated else it })
        try {
            repository.check(current.id, checked.id, checked.done)
        } catch (e: Exception) {
            snapshot = previous
            throw e
        }
    }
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
        acquire(item.id, previous)
    }
    fun editTitle() {
        if (busy) return
        val previous = repository.draft(selected, Draft.TITLE_KEY)
        if (previous?.pending == true) {
            compareWith = null
            setDraft(previous); page = Page.WRITE; return
        }
        acquire(Draft.TITLE_KEY, previous)
    }
    private fun Todo.content(key: String): EditableContent? =
        if (key == Draft.TITLE_KEY) titleVersion?.let { EditableContent(title, it) }
        else items.find { it.id == key }?.let { EditableContent(it.text, it.version) }

    private fun acquire(key: String, previous: Draft?) = action {
        val id = selected
        // A restored process may still own an unexpired lease from this device.
        if (previous != null && previous.lease.isNotBlank() && todo?.lock?.mine == true) {
            try {
                repository.renew(id, previous.lease)
                renewed = SystemClock.elapsedRealtime()
                setDraft(previous); page = Page.WRITE
                compareWith = todo?.content(key)?.takeIf { it.version != previous.version }
                return@action
            } catch (e: ApiFailure) { if (e.status !in listOf(409,423)) throw e }
        }
        val locked = try { repository.acquire(id) } catch (e: ApiFailure) {
            if (e.status == 423) {
                if (key != Draft.TITLE_KEY && previous == null) page = Page.READ
                refresh()
            }
            throw e
        }
        val latest = locked.todo.content(key)
        if (latest == null) {
            repository.release(id, locked.token)
            throw ApiFailure(404, if (key == Draft.TITLE_KEY) "当前服务尚不支持编辑标题" else "这条事项已不存在")
        }
        renewed = SystemClock.elapsedRealtime()
        snapshot = snapshot?.let { state -> state.copy(todos = state.todos.map { if (it.id == id) locked.todo else it }) }
        compareWith = latest.takeIf { previous != null && previous.version != latest.version }
        setDraft((previous ?: Draft(id, key, latest.text, latest.version)).copy(lease = locked.token))
        page = Page.WRITE
    }
    fun recover() {
        val draft = editor ?: return
        val key = draft.itemId ?: return
        acquire(key, draft)
    }
    fun compareConfirmed() {
        val latest = compareWith ?: return
        val draft = editor ?: return
        setDraft(draft.copy(version = latest.version, requestId = UUID.randomUUID().toString())); compareWith = null
    }
    fun type(text: String) {
        val draft = editor ?: return
        if (!busy && !draft.pending) setDraft(draft.copy(text = text))
    }
    fun save() = action {
        val draft = editor ?: return@action
        if (compareWith != null || draft.text.isBlank() ||
            (draft.itemId != null && draft.lease.isBlank() && !draft.pending)) return@action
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
        var uncertainRelease = false
        try {
            if (draft.lease.isNotBlank()) repository.release(draft.todoId, draft.lease)
        } catch (e: ApiFailure) {
            if (e.status !in listOf(409,423)) throw e
        } catch (_: java.io.IOException) {
            uncertainRelease = true
            message = "设备离线，服务端会在编辑锁到期后解锁"
        }
        if (keep) repository.store(if (draft.pending || uncertainRelease) draft else draft.copy(lease = ""))
        else repository.discard(draft.todoId, draft.itemId)
        compareWith = null; editor = null; page = Page.DETAIL
        refresh()
    }
}
