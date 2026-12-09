package com.togetherkeep.android.features.todos.data

import android.content.Context
import android.net.Uri
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import com.togetherkeep.android.features.todos.domain.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.security.KeyStore
import java.util.UUID
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

private fun json(vararg fields: Pair<String, Any?>) = JSONObject().apply {
    fields.forEach { (key, value) -> put(key, value) }
}
private fun <T> JSONArray.mapObjects(transform: (JSONObject) -> T) = List(length()) { transform(getJSONObject(it)) }
private fun JSONObject.stringOrNull(key: String): String? = opt(key) as? String
private fun member(o: JSONObject) = Member(o.getString("id"), o.stringOrNull("name").orEmpty())
private fun JSONObject.createdAt(): Long? = (opt("createdAt") as? Number)?.toLong()
private fun todo(o: JSONObject) = Todo(
    o.getString("id"), o.getString("title"), o.stringOrNull("ownerId"), o.getJSONArray("members").mapObjects(::member),
    o.getJSONArray("items").mapObjects {
        TodoItem(it.getString("id"), it.getString("text"), it.getBoolean("done"), it.getInt("version"),
            it.createdAt(), it.stringOrNull("creatorId"))
    },
    o.optJSONObject("lock")?.let { EditLock(it.getString("userId"), it.getString("name"), it.getBoolean("mine")) },
    o.createdAt(), (o.opt("titleVersion") as? Number)?.toInt()
)
private fun snapshot(o: JSONObject) = Snapshot(member(o.getJSONObject("user")), o.getJSONArray("todos").mapObjects(::todo))

private object TokenCipher {
    private const val ALIAS = "togetherkeep.session"
    private fun key(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        return store.getKey(ALIAS, null) as? SecretKey ?: KeyGenerator.getInstance("AES", "AndroidKeyStore").run {
            init(KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
            generateKey()
        }
    }
    fun encrypt(value: String): String {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key())
        return listOf(cipher.iv, cipher.doFinal(value.toByteArray())).joinToString(".") { Base64.encodeToString(it, Base64.NO_WRAP) }
    }
    fun decrypt(value: String): String {
        val (iv, payload) = value.split('.').map { Base64.decode(it, Base64.NO_WRAP) }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, iv))
        return cipher.doFinal(payload).toString(Charsets.UTF_8)
    }
}

class AndroidTodoRepository(context: Context) : TodoRepository {
    private data class TodoCreation(val title: String, val requestId: String = UUID.randomUUID().toString())

    private val prefs = context.getSharedPreferences("togetherkeep_v1", Context.MODE_PRIVATE)
    private var pendingCreation: TodoCreation? = null
    override val endpoint get() = prefs.getString("endpoint", "https://service-dprkqbfy.sealosbja.site")!!
    private var token = prefs.getString("session", null)?.let { runCatching { TokenCipher.decrypt(it) }.getOrNull() }.orEmpty()
    override val signedIn get() = token.isNotBlank()
    private val scope get() = endpoint + "#" + prefs.getString("user", "") + "/"
    override var cards: Boolean
        get() = prefs.getBoolean(scope + "cards", true)
        set(value) = prefs.edit().putBoolean(scope + "cards", value).apply()

    private suspend fun request(
        path: String,
        body: JSONObject? = null,
        base: String = endpoint,
        bearer: String = token,
        method: String = if (body == null) "GET" else "POST"
    ): JSONObject =
        withContext(Dispatchers.IO) {
            val connection = URL(base + path).openConnection() as HttpURLConnection
            try {
                connection.connectTimeout = 5000
                connection.readTimeout = 7000
                connection.instanceFollowRedirects = false
                connection.requestMethod = method
                connection.setRequestProperty("Accept", "application/json")
                if (bearer.isNotEmpty()) connection.setRequestProperty("Authorization", "Bearer " + bearer)
                if (body != null) {
                    connection.doOutput = true
                    connection.setRequestProperty("Content-Type", "application/json; charset=utf-8")
                    // Optional JSON slash escapes can push an otherwise valid Base64 avatar over the request limit.
                    val payload = body.toString().replace("\\/", "/")
                    connection.outputStream.use { it.write(payload.toByteArray(Charsets.UTF_8)) }
                }
                val status = connection.responseCode
                if (status !in 200..299) {
                    val raw = connection.errorStream?.bufferedReader()?.use { it.readText() }.orEmpty()
                    throw ApiFailure(status, runCatching { JSONObject(raw).getString("error") }.getOrDefault("服务返回错误（" + status + "）"))
                }
                JSONObject(connection.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() })
            } finally { connection.disconnect() }
        }
    override suspend fun authenticate(endpoint: String, name: String, password: String, register: Boolean) {
        val base = endpoint.trim().trimEnd('/')
        val url = try { URL(base) } catch (_: Exception) { throw IllegalArgumentException("请输入完整的服务地址") }
        require(url.protocol in setOf("http","https") && url.host.isNotBlank() && url.userInfo == null && url.query == null && url.ref == null) { "服务地址须为 HTTP 或 HTTPS 地址" }
        val result = request(if (register) "/register" else "/login", json("username" to name.trim(), "password" to password), base, "")
        val newToken = result.getString("token")
        prefs.edit().putString("endpoint", base).putString("user", result.getJSONObject("user").getString("id"))
            .putString("session", TokenCipher.encrypt(newToken)).apply()
        token = newToken
        pendingCreation = null
    }
    override suspend fun logout() { request("/logout", json()); clearSession() }
    override fun clearSession() {
        token = ""
        pendingCreation = null
        prefs.edit().remove("session").remove("user").apply()
    }
    override fun cached(): Snapshot? = if (!signedIn) null else prefs.getString(scope + "cache", null)?.let {
        runCatching { snapshot(JSONObject(it)) }.getOrNull()
    }
    override suspend fun refresh(): Snapshot {
        val data = request("/state")
        val result = snapshot(data)
        prefs.edit().putString(scope + "cache", data.toString()).apply()
        return result
    }
    override suspend fun profile(): Profile = profileResponse(request("/me"), prefs.getString("user", null))

    override suspend fun memberProfile(userId: String): Profile =
        profileResponse(request("/users/${Uri.encode(userId)}/profile"), userId)

    override suspend fun updateProfile(original: Profile, edited: Profile): Profile {
        val changes = JSONObject()
        if (original.name != edited.name) changes.put("name", edited.name)
        if (original.avatar != edited.avatar) changes.put("avatar", edited.avatar ?: JSONObject.NULL)
        if (original.gender != edited.gender) changes.put("gender", edited.gender ?: JSONObject.NULL)
        if (changes.length() == 0) return original
        return profileResponse(request("/me", changes, method = "PATCH"), prefs.getString("user", null))
    }

    private fun profileResponse(result: JSONObject, expectedId: String?): Profile {
        val user = result.getJSONObject("user")
        check(user.getString("id") == expectedId) { "返回的资料与请求不匹配" }
        return Profile(user.getString("name"), user.opt("avatar") as? String, user.opt("gender") as? String)
    }
    override suspend fun create(title: String): String {
        val creation = pendingCreation?.takeIf { it.title == title } ?: TodoCreation(title)
        pendingCreation = creation
        val id = request("/todos", json("title" to title, "requestId" to creation.requestId)).getString("id")
        pendingCreation = null
        return id
    }
    override suspend fun join(code: String) = request("/join", json("code" to code)).getString("id")
    override suspend fun invite(id: String) = request("/todos/" + id + "/invite", json()).getString("code")
    override suspend fun remove(id: String, userId: String) { request("/todos/" + id + "/remove-member", json("userId" to userId)) }
    override suspend fun delete(id: String, itemId: String?) {
        val action = if (itemId == null) "delete" else "delete-item"
        request("/todos/$id/$action", json("requestId" to "$action:$id:${itemId.orEmpty()}", "itemId" to itemId))
        val key = scope + "cache"
        prefs.getString(key, null)?.let { raw ->
            val updated = runCatching {
                val board = JSONObject(raw)
                val todos = board.getJSONArray("todos")
                val index = (0 until todos.length()).firstOrNull { todos.getJSONObject(it).getString("id") == id }
                if (index != null) {
                    if (itemId == null) todos.remove(index)
                    else {
                        val items = todos.getJSONObject(index).getJSONArray("items")
                        val itemIndex = (0 until items.length()).firstOrNull { items.getJSONObject(it).getString("id") == itemId }
                        if (itemIndex != null) items.remove(itemIndex)
                    }
                }
                board.toString()
            }.getOrNull()
            prefs.edit().putString(key, updated).apply()
        }
    }
    override suspend fun acquire(id: String): Lease {
        val result = request("/todos/" + id + "/lock", json())
        return Lease(result.getString("lease"), todo(result.getJSONObject("todo")))
    }
    override suspend fun renew(id: String, lease: String) { request("/todos/" + id + "/renew", json("lease" to lease)) }
    override suspend fun release(id: String, lease: String) { request("/todos/" + id + "/unlock", json("lease" to lease)) }
    override suspend fun check(id: String, item: String, done: Boolean) {
        request("/todos/" + id + "/check", json("itemId" to item,"done" to done))
    }
    override suspend fun save(draft: Draft) {
        val body = json((if (draft.isTitle) "title" else "text") to draft.text, "requestId" to draft.requestId)
        if (draft.itemId != null) {
            body.put("lease", draft.lease).put("version", draft.version)
            if (!draft.isTitle) body.put("itemId", draft.itemId)
        }
        val action = when {
            draft.isTitle -> "edit-title"
            draft.itemId != null -> "edit"
            else -> "items"
        }
        request("/todos/${draft.todoId}/$action", body)
    }
    private fun draftKey(id: String, item: String?) = scope + "draft/" + id + "/" + (item ?: "_new")
    override fun draft(id: String, item: String?) = prefs.getString(draftKey(id, item), null)?.let {
        val o = JSONObject(it)
        Draft(id, item, o.getString("text"), o.getInt("version"), o.getString("lease"), o.getString("requestId"), o.optBoolean("pending"))
    }
    override fun store(draft: Draft) {
        val data = json("text" to draft.text, "version" to draft.version, "lease" to draft.lease,
            "requestId" to draft.requestId, "pending" to draft.pending)
        prefs.edit().putString(draftKey(draft.todoId, draft.itemId), data.toString()).apply()
    }
    override fun discard(id: String, item: String?) = prefs.edit().remove(draftKey(id,item)).apply()
}
