package com.togetherkeep.android.features.todos.presentation
import androidx.compose.foundation.background
import androidx.compose.foundation.shape.RoundedCornerShape
import android.content.ContentResolver
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.util.Base64
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.clickable
import androidx.compose.ui.unit.sp
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.core.graphics.scale
import com.togetherkeep.android.features.todos.domain.Profile
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream
import java.io.IOException

private const val AvatarBytes = 256 * 1024
private const val AvatarPixels = 512
private val genders = mapOf(null to "未填写", "female" to "女", "male" to "男", "other" to "其他")

@Composable
internal fun ProfileScreen(model: TodoListViewModel) {
    val draft = model.profileDraft ?: return
    ProfileFields(model, draft)
}

@Composable
internal fun MemberProfileScreen(model: TodoListViewModel) {
    Column(
        Modifier.fillMaxSize().verticalScroll(rememberScrollState()),
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
            TextButton(model::backFromMemberProfile, Modifier.align(Alignment.CenterStart), enabled = !model.busy) { Text("返回") }
            Text("成员资料", style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.Bold)
        }
        val profile = model.memberProfile
        if (profile != null) {
            Box(Modifier.fillMaxWidth().padding(vertical = 8.dp), contentAlignment = Alignment.Center) {
                Box(Modifier.clip(CircleShape).clickable(enabled = !model.busy, onClickLabel = "刷新资料",
                    onClick = model::reloadMemberProfile)) {
                    ProfileAvatar(profile, compact = true)
                }
            }
            ProfileSummary(profile)
        } else if (model.busy) Text("正在读取资料…")
        else {
            Text("资料暂不可查看")
            TextButton(model::reloadMemberProfile) { Text("刷新资料") }
        }
    }
}

@Composable
private fun ProfileSummary(profile: Profile) {
    HorizontalDivider()
    Text("昵称：" + profile.name)
    Text("性别：" + (profile.gender?.let { genders[it] } ?: "未填写"))
}

@Composable
private fun ProfileFields(model: TodoListViewModel, draft: Profile) {
    var reading by remember { mutableStateOf(false) }
    var avatarError by remember { mutableStateOf(false) }
    val resolver = LocalContext.current.contentResolver
    val scope = rememberCoroutineScope()
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.GetContent()) { uri ->
        if (uri != null) scope.launch {
            reading = true
            avatarError = false
            try {
                val avatar = withContext(Dispatchers.IO) { encodeAvatar(resolver, uri) }
                model.profileDraft?.let { model.changeProfile(it.copy(avatar = avatar)) }
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                avatarError = true
            } finally {
                reading = false
            }
        }
    }
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
        TextButton(model::backFromProfile, enabled = !model.busy) { Text("取消") }
        Text("个人资料", style = MaterialTheme.typography.titleMedium)
        TextButton(model::saveProfile, enabled = !model.busy && !reading && draft.name.isNotBlank()) { Text("保存") }
    }
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(vertical = 16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Box(Modifier.align(Alignment.CenterHorizontally)) { ProfileAvatar(draft) }
        Row(Modifier.align(Alignment.CenterHorizontally)) {
            OutlinedButton({ picker.launch("image/*") }, shape = RoundedCornerShape(10.dp), enabled = !model.busy && !reading) { Text("更换头像") }
            if (draft.avatar != null) TextButton({
                avatarError = false
                model.changeProfile(draft.copy(avatar = null))
            }, enabled = draft.avatar != null && !model.busy && !reading) { Text("移除头像") }
        }
        if (reading) Text("正在读取头像…")
        if (avatarError) Text("无法读取或压缩这张图片，请选择其他图片。", color = MaterialTheme.colorScheme.error)
        FormField("昵称", draft.name, { model.changeProfile(draft.copy(name = it)) }, enabled = !model.busy)
        Text("性别", style = MaterialTheme.typography.labelLarge)
        Row(Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.surfaceContainerLow, RoundedCornerShape(10.dp))) {
            genders.forEach { (value, label) ->
                if (value != "other" || draft.gender == "other") {
                    Segment(label, draft.gender == value, Modifier.weight(1f), enabled = !model.busy) {
                        model.changeProfile(draft.copy(gender = value))
                    }
                }
            }
        }
    }
}

@Composable
private fun ProfileAvatar(profile: Profile, compact: Boolean = false) {
    val diameter = if (compact) 72.dp else 96.dp
    val bitmap by produceState<Bitmap?>(null, profile.avatar) {
        value = null
        value = withContext(Dispatchers.Default) {
            profile.avatar?.let { runCatching { decodeAvatar(it) }.getOrNull() }
        }
    }
    val image = bitmap
    if (image != null) {
        Image(
            image.asImageBitmap(), contentDescription = "头像",
            modifier = Modifier.size(diameter).clip(CircleShape), contentScale = ContentScale.Crop
        )
    } else {
        Surface(Modifier.size(diameter), shape = CircleShape, color = if (compact) MaterialTheme.colorScheme.onSurfaceVariant else MaterialTheme.colorScheme.primaryContainer) {
            Box(contentAlignment = Alignment.Center) {
                Text(profile.name.take(1), Modifier.semantics { contentDescription = "默认头像" },
                    style = if (compact) MaterialTheme.typography.headlineMedium.copy(fontSize = 36.sp, lineHeight = 42.sp, fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.surface) else MaterialTheme.typography.headlineMedium)
            }
        }
    }
}

private fun avatarSample(bounds: BitmapFactory.Options): Int {
    val largest = maxOf(bounds.outWidth, bounds.outHeight)
    if (bounds.outWidth <= 0 || bounds.outHeight <= 0) throw IOException("Invalid image")
    var sample = 1
    while (largest / sample > 2 * AvatarPixels) sample *= 2
    return sample
}

private fun decodeAvatar(avatar: String): Bitmap? {
    if (avatar.length > 4 * ((AvatarBytes + 2) / 3) + 24) return null
    val mime = avatar.substringBefore(',').removePrefix("data:").removeSuffix(";base64")
    if (mime != "image/jpeg" && mime != "image/png") return null
    val bytes = Base64.decode(avatar.substringAfter(','), Base64.NO_WRAP)
    if (bytes.size > AvatarBytes) return null
    val options = avatarOptions(bytes)
    if (options.outMimeType != mime) return null
    return BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
}

private fun encodeAvatar(resolver: ContentResolver, uri: Uri): String {
    val original = resolver.openInputStream(uri)?.use { input ->
        val buffer = ByteArray(AvatarBytes + 1)
        var size = 0
        while (size < buffer.size) {
            val count = input.read(buffer, size, buffer.size - size)
            if (count <= 0) break
            size += count
        }
        buffer.copyOf(size)
    } ?: throw IOException("Unreadable image")
    if (original.size <= AvatarBytes) {
        val options = avatarOptions(original)
        val mime = options.outMimeType
        if (mime == "image/jpeg" || mime == "image/png") {
            val image = BitmapFactory.decodeByteArray(original, 0, original.size, options)
                ?: throw IOException("Unreadable image")
            image.recycle()
            return "data:$mime;base64," + Base64.encodeToString(original, Base64.NO_WRAP)
        }
    }
    return compressAvatar(resolver, uri)
}

private fun compressAvatar(resolver: ContentResolver, uri: Uri): String {
    val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
    resolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, options) }
    options.inSampleSize = avatarSample(options)
    options.inJustDecodeBounds = false
    val bitmap = resolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, options) }
        ?: throw IOException("Unreadable image")
    val scale = AvatarPixels.toFloat() / maxOf(bitmap.width, bitmap.height)
    val scaled = if (scale < 1) {
        bitmap.scale((bitmap.width * scale).toInt().coerceAtLeast(1),
            (bitmap.height * scale).toInt().coerceAtLeast(1), true)
    } else bitmap
    return try {
        ByteArrayOutputStream().use { output ->
            for (quality in listOf(90, 75, 60, 45)) {
                output.reset()
                if (scaled.compress(Bitmap.CompressFormat.JPEG, quality, output) && output.size() <= AvatarBytes) {
                    return "data:image/jpeg;base64," + Base64.encodeToString(output.toByteArray(), Base64.NO_WRAP)
                }
            }
            throw IOException("Image exceeds avatar size")
        }
    } finally {
        if (scaled !== bitmap) scaled.recycle()
        bitmap.recycle()
    }
}

private fun avatarOptions(bytes: ByteArray): BitmapFactory.Options {
    val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
    BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
    options.inSampleSize = avatarSample(options)
    options.inJustDecodeBounds = false
    return options
}
