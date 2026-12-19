package com.togetherkeep.android.features.todos.domain

import android.graphics.Bitmap
import java.util.UUID

data class Member(val id: String, val name: String, val avatarUrl: String? = null, val joinedAt: Long? = null) {
    val displayName get() = name.trim().ifEmpty { "未命名成员" }
}
enum class InviteStatus { PENDING, DECLINED, EXPIRED }
data class SentInvite(val id: String, val invitee: Member, val status: InviteStatus)
data class ReceivedInvite(val id: String, val title: String, val inviter: Member, val todoId: String, val expiresAt: Long? = null)
/** 「查看邀请」的核对结果：只有清单标题、邀请人和到期时间，不含成员、事项和操作记录。 */
data class InvitePreview(val todoId: String, val title: String, val inviter: Member, val expiresAt: Long? = null)
data class CreatedTodo(val id: String, val invitationsSent: Int)
data class Profile(val name: String, val avatar: String?, val gender: String?)
data class EditLock(val userId: String, val name: String, val mine: Boolean)
data class CheckRecord(val id: String, val actorId: String, val actorName: String, val action: String, val at: Long) {
    val actionLabel get() = when (action) {
        "check" -> "勾选"
        "uncheck" -> "取消勾选"
        else -> "操作"
    }
}
data class TodoItem(val id: String, val text: String, val done: Boolean, val version: Int, val createdAt: Long?,
                    val creatorId: String? = null, val lastRecord: CheckRecord? = null,
                    val recordCount: Int = 0) {
    val title get() = text.lineSequence().first()
}
data class Todo(val id: String, val title: String, val ownerId: String?, val members: List<Member>,
                val items: List<TodoItem>, val lock: EditLock?, val createdAt: Long?, val titleVersion: Int? = null,
                val archivedByMe: Boolean = false, val creator: Member? = null,
                val invites: List<SentInvite> = emptyList(), val archivedAt: Long? = null,
                val scopeKind: String? = null) {
    /**
     * 是否单独共享。服务给出 `scopeKind` 时以它为准（首次发出邀请或生成码后永久为
     * `standalone`，即使没人加入也不转回个人）；旧数据没有该字段时回落到成员数。
     */
    val shared get() = scopeKind?.let { it == "standalone" } ?: (members.size > 1)
    val completed get() = items.count { it.done }
    val blocked get() = lock?.mine == false
    val isComplete get() = items.isNotEmpty() && items.all { it.done }
    /** 清单创建者的账号 id；`ownerId` 缺失或为空时回落到契约里的 `creator`。 */
    val creatorId: String? get() = ownerId?.takeIf { it.isNotEmpty() } ?: creator?.id
    /** 创建者成员；旧数据可能既没有 `creator` 也匹配不到 `ownerId`，此时为空。 */
    val owner: Member? get() = creator ?: members.firstOrNull { it.id == ownerId }
    val collaborators: List<Member> get() = members.filter { it.id != (ownerId ?: creator?.id) }
    /** 已完成事项后置；稳定排序让两组各自保持服务端返回的相对顺序。 */
    val displayItems: List<TodoItem> get() = items.sortedBy { it.done }
    /** 卡片预览：按展示顺序取前 PREVIEW_LIMIT 条。 */
    val previewItems: List<TodoItem> get() = displayItems.take(PREVIEW_LIMIT)

    companion object {
        /** Cards preview at most this many items; 「查看全部」 appears beyond it. */
        const val PREVIEW_LIMIT = 3
    }
}
data class Snapshot(val user: Member, val todos: List<Todo>)
data class Lease(val token: String, val todo: Todo)
data class Draft(val todoId: String, val itemId: String?, val text: String, val version: Int = 0,
                 val lease: String = "", val requestId: String = UUID.randomUUID().toString(), val pending: Boolean = false) {
    // Local draft key. Item IDs issued by the service are UUIDs.
    val isTitle get() = itemId == TITLE_KEY
    companion object { const val TITLE_KEY = "title" }
}
class ApiFailure(val status: Int, message: String, val code: String? = null,
                 val invalidUserIds: Set<String> = emptySet()) : Exception(message)

interface TodoRepository {
    val endpoint: String
    val signedIn: Boolean
    var cards: Boolean
    fun cached(): Snapshot?
    suspend fun authenticate(endpoint: String, name: String, password: String, register: Boolean)
    suspend fun logout()
    fun clearSession()
    suspend fun refresh(): Snapshot
    suspend fun create(title: String, invitees: List<String>): CreatedTodo
    suspend fun recentCollaborators(): List<Member>
    suspend fun receivedInvites(): List<ReceivedInvite>
    suspend fun sendInvite(id: String, target: String, byUsername: Boolean = false)
    suspend fun withdrawInvite(id: String, inviteId: String)
    suspend fun respondToInvite(id: String, accept: Boolean)
    suspend fun archive(id: String, archived: Boolean): Boolean
    fun archiveOrigin(id: String): String?
    fun setArchiveOrigin(id: String, origin: String?)
    suspend fun avatar(path: String): Bitmap?
    suspend fun profile(): Profile
    suspend fun memberProfile(userId: String): Profile
    suspend fun updateProfile(original: Profile, edited: Profile): Profile
    /** 只读核对邀请码，不加入清单。 */
    suspend fun previewInvite(code: String): InvitePreview
    suspend fun join(code: String): String
    suspend fun invite(id: String): String
    suspend fun remove(id: String, userId: String)
    suspend fun delete(id: String, itemId: String?)
    suspend fun acquire(id: String): Lease
    suspend fun renew(id: String, lease: String)
    suspend fun release(id: String, lease: String)
    suspend fun save(draft: Draft)
    suspend fun records(id: String, item: String): List<CheckRecord>
    suspend fun check(id: String, item: String, done: Boolean)
    fun draft(id: String, item: String?): Draft?
    fun store(draft: Draft)
    fun discard(id: String, item: String?)
}
