package com.togetherkeep.android.features.todos.domain

import java.util.UUID

data class Member(val id: String, val name: String)
data class Profile(val name: String, val avatar: String?, val gender: String?)
data class EditLock(val userId: String, val name: String, val mine: Boolean)
data class TodoItem(val id: String, val text: String, val done: Boolean, val version: Int, val createdAt: Long?,
                    val creatorId: String? = null) {
    val title get() = text.lineSequence().first()
}
data class Todo(val id: String, val title: String, val ownerId: String?, val members: List<Member>,
                val items: List<TodoItem>, val lock: EditLock?, val createdAt: Long?, val titleVersion: Int? = null) {
    val shared get() = members.size > 1
    val completed get() = items.count { it.done }
    val blocked get() = lock?.mine == false
    val isComplete get() = items.isNotEmpty() && items.all { it.done }
    fun collaborators(viewer: String) = members.filter { it.id != viewer }
        .joinToString("、") { it.name.trim().ifEmpty { "未命名成员" } }
}
data class Snapshot(val user: Member, val todos: List<Todo>)
data class Lease(val token: String, val todo: Todo)
data class Draft(val todoId: String, val itemId: String?, val text: String, val version: Int = 0,
                 val lease: String = "", val requestId: String = UUID.randomUUID().toString(), val pending: Boolean = false) {
    // Local draft key. Item IDs issued by the service are UUIDs.
    val isTitle get() = itemId == TITLE_KEY
    companion object { const val TITLE_KEY = "title" }
}
class ApiFailure(val status: Int, message: String) : Exception(message)

interface TodoRepository {
    val endpoint: String
    val signedIn: Boolean
    var cards: Boolean
    fun cached(): Snapshot?
    suspend fun authenticate(endpoint: String, name: String, password: String, register: Boolean)
    suspend fun logout()
    fun clearSession()
    suspend fun refresh(): Snapshot
    suspend fun profile(): Profile
    suspend fun memberProfile(userId: String): Profile
    suspend fun updateProfile(original: Profile, edited: Profile): Profile
    suspend fun create(title: String): String
    suspend fun join(code: String): String
    suspend fun invite(id: String): String
    suspend fun remove(id: String, userId: String)
    suspend fun delete(id: String, itemId: String?)
    suspend fun acquire(id: String): Lease
    suspend fun renew(id: String, lease: String)
    suspend fun release(id: String, lease: String)
    suspend fun save(draft: Draft)
    suspend fun check(id: String, item: String, done: Boolean)
    fun draft(id: String, item: String?): Draft?
    fun store(draft: Draft)
    fun discard(id: String, item: String?)
}
