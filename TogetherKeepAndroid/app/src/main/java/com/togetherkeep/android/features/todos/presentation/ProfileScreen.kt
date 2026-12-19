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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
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
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
        // 设计稿 `.nav`：左 62dp / 中 1fr / 右 72dp 三栏，最小高 46dp；「返回」不带箭头。
        Box(Modifier.fillMaxWidth().bleedHorizontally().heightIn(min = 46.dp).padding(horizontal = 10.dp), contentAlignment = Alignment.Center) {
            NavTextButton("返回", model::backFromMemberProfile, Modifier.align(Alignment.CenterStart), enabled = !model.busy)
            Text("成员资料", Modifier.padding(start = 60.dp, end = 70.dp), textAlign = TextAlign.Center, fontSize = 14.sp,
                lineHeight = 22.4.sp, fontWeight = FontWeight(660), letterSpacing = 0.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        val profile = model.memberProfile
        if (profile != null) {
            // 设计稿 `.profile-head`：上 24dp / 下 16dp，72dp 头像居中。
            Box(Modifier.fillMaxWidth().padding(top = 24.dp, bottom = 16.dp), contentAlignment = Alignment.Center) {
                Box(Modifier.clip(CircleShape).clickable(enabled = !model.busy, onClickLabel = "刷新资料",
                    onClick = model::reloadMemberProfile)) {
                    ProfileAvatar(profile)
                }
            }
            ProfileSummary(profile)
        } else if (model.busy) Text("正在读取资料…", Modifier.padding(top = 24.dp))
        else {
            Text("资料暂不可查看", Modifier.padding(top = 24.dp))
            TextButton(model::reloadMemberProfile) { Text("刷新资料") }
        }
    }
}

/** 设计稿 `.group`：1dp 上边线、12dp 上内边距、行间距 8dp、4dp 下内边距；正文 15px / 1.6。 */
@Composable
private fun ProfileSummary(profile: Profile) {
    Group {
        Text("昵称：" + profile.name, fontSize = 15.sp, lineHeight = 24.sp, letterSpacing = 0.sp, color = MaterialTheme.colorScheme.onSurface)
        Text("性别：" + (profile.gender?.let { genders[it] } ?: "未填写"), fontSize = 15.sp, lineHeight = 24.sp, letterSpacing = 0.sp,
            color = MaterialTheme.colorScheme.onSurface)
    }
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
    // 设计稿 `.nav`：左「取消」、右「保存」都是 13px / 650 的文字按钮，标题 14px / 660 居中。
    Box(Modifier.fillMaxWidth().heightIn(min = 46.dp), contentAlignment = Alignment.Center) {
        NavTextButton("取消", model::backFromProfile, Modifier.align(Alignment.CenterStart).offset(x = (-6).dp), enabled = !model.busy)
        Text("个人资料", Modifier.padding(horizontal = 60.dp), textAlign = TextAlign.Center, fontSize = 14.sp,
            lineHeight = 22.4.sp, fontWeight = FontWeight(660), letterSpacing = 0.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
        NavTextButton("保存", model::saveProfile, Modifier.align(Alignment.CenterEnd).offset(x = 6.dp),
            enabled = !model.busy && !reading && draft.name.isNotBlank())
    }
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
        // 设计稿 `.profile-head`：上 24dp、下 16dp，头像与按钮行之间 8dp。
        Column(Modifier.fillMaxWidth().padding(top = 24.dp, bottom = 16.dp),
            horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
            ProfileAvatar(draft)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                MiniButton("更换头像", { picker.launch("image/*") }, enabled = !model.busy && !reading,
                    contentPadding = PaddingValues(horizontal = 7.dp))
                // 设计稿 `.linkbtn.danger`：无底色，12.5px / 620，手机规则下最小高 44dp。
                if (draft.avatar != null) ExactSize {
                    TextButton({
                        avatarError = false
                        model.changeProfile(draft.copy(avatar = null))
                    }, Modifier.defaultMinSize(minHeight = 44.dp), contentPadding = PaddingValues(0.dp)) {
                        Text("移除头像", fontSize = 12.5.sp, lineHeight = 20.sp, fontWeight = FontWeight(620),
                            letterSpacing = 0.sp, color = MaterialTheme.colorScheme.error)
                    }
                }
            }
        }
        if (reading) Text("正在读取头像…")
        if (avatarError) Text("无法读取或压缩这张图片，请选择其他图片。", color = MaterialTheme.colorScheme.error)
        // 设计稿里表单是一个 `.group`：带 1dp 上边线，昵称字段和「性别」分组标题都在组内。
        Group(title = null) {
            FormField("昵称", draft.name, { model.changeProfile(draft.copy(name = it)) }, enabled = !model.busy)
            GroupTitle("性别")
            // 设计稿 `.phone .segment button { flex: auto }`：按钮宽 = 内容宽（文字 + 左右各 2dp）+ 剩余空间 / 个数。
            BoxWithConstraints(Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.surfaceContainerLow, RoundedCornerShape(12.dp)).padding(3.dp)) {
                val labels = genders.filter { (value, _) -> value != "other" || draft.gender == "other" }
                val measurer = rememberTextMeasurer()
                val density = LocalDensity.current
                val labelStyle = TextStyle(fontSize = 12.sp, fontWeight = FontWeight(620), letterSpacing = 0.sp)
                val textWidths = remember(labels.values.toList(), density) {
                    labels.entries.associate { entry ->
                        entry.key to with(density) { measurer.measure(entry.value, labelStyle).size.width.toDp() }
                    }
                }
                val content = textWidths.values.fold(0.dp) { sum, width -> sum + width + 4.dp }
                val spare = (maxWidth - 2.dp * (labels.size - 1) - content) / labels.size
                Row(horizontalArrangement = Arrangement.spacedBy(2.dp)) {
                    labels.forEach { (value, label) ->
                        Segment(label, draft.gender == value,
                            Modifier.width(maxOf(44.dp, (textWidths[value] ?: 0.dp) + 4.dp + spare)), enabled = !model.busy) {
                            model.changeProfile(draft.copy(gender = value))
                        }
                    }
                }
            }
        }
    }
}

/** 设计稿 avatar(72)：round(72 × 0.48) = 35px、字重 700、白字；没有头像时底色取设计稿 AVATAR 映射，映射里没有的名字用兜底色 #6e685c（深浅色同色）。 */
@Composable
private fun ProfileAvatar(profile: Profile) {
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
            modifier = Modifier.size(72.dp).clip(CircleShape), contentScale = ContentScale.Crop
        )
    } else {
        Surface(Modifier.size(72.dp), shape = CircleShape, color = AVATAR[profile.name] ?: Color(0xff6e685c)) {
            Box(contentAlignment = Alignment.Center) {
                Text(profile.name.take(1), Modifier.semantics { contentDescription = "默认头像" },
                    style = TextStyle(fontSize = 35.sp, lineHeight = 35.sp, fontWeight = FontWeight(700), color = Color.White))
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
