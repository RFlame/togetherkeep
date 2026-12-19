package com.togetherkeep.android.features.todos.presentation

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.net.Uri
import android.provider.Settings
import java.text.SimpleDateFormat
import java.util.Locale
import androidx.compose.foundation.combinedClickable
import androidx.compose.ui.focus.onFocusChanged
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.horizontalScroll
import androidx.compose.animation.BoundsTransform
import androidx.compose.animation.animateBounds
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.LinearOutSlowInEasing
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.staggeredgrid.LazyVerticalStaggeredGrid
import androidx.compose.foundation.lazy.staggeredgrid.StaggeredGridCells
import androidx.compose.foundation.lazy.staggeredgrid.items
import androidx.compose.foundation.lazy.staggeredgrid.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.LookaheadScope
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.res.painterResource
import com.togetherkeep.android.R
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.togetherkeep.android.features.todos.domain.Todo
import com.togetherkeep.android.features.todos.domain.InviteStatus
import com.togetherkeep.android.features.todos.domain.TodoItem
import kotlinx.coroutines.delay
import kotlin.math.floor
import kotlin.math.roundToInt
import java.util.Date
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import com.togetherkeep.android.features.todos.domain.Member

private val light = lightColorScheme(
    primary = Color(0xff765014), primaryContainer = Color(0xfff6ead0), onPrimaryContainer = Color(0xff765014),
    tertiaryContainer = Color(0xffeed397), onTertiaryContainer = Color(0xff33240a),
    secondary = Color(0xff40604b), secondaryContainer = Color(0xffe6efe6), background = Color(0xfffffdf8),
    surface = Color(0xfffffefa), surfaceContainerLow = Color(0xfff6f2e9), outlineVariant = Color(0xffe9e3d7),
    onSurface = Color(0xff26231d), onSurfaceVariant = Color(0xff6e685c), error = Color(0xffa03a2b)
)
private val dark = darkColorScheme(
    primary = Color(0xfff5cc77), primaryContainer = Color(0xff3d311d), onPrimaryContainer = Color(0xfff5cc77),
    tertiaryContainer = Color(0xffefd397), onTertiaryContainer = Color(0xff33240a),
    secondary = Color(0xffaccfb5), secondaryContainer = Color(0xff293a2e), background = Color(0xff1e1d1a),
    surface = Color(0xff2c2923), surfaceContainerLow = Color(0xff282621), outlineVariant = Color(0xff454037),
    onSurface = Color(0xfff7f2e7), onSurfaceVariant = Color(0xffbdb6a7), error = Color(0xfff0a08f)
)

@Composable
fun TodoListScreen(model: TodoListViewModel) {
    MaterialTheme(colorScheme = if (isSystemInDarkTheme()) dark else light) {
        var confirmExit by rememberSaveable { mutableStateOf(false) }
        val back: () -> Unit = {
            if (!model.busy) when (model.page) {
                Page.WRITE -> confirmExit = true
                Page.READ -> model.show(model.selected)
                Page.DETAIL -> model.board()
                Page.PROFILE -> model.backFromProfile()
                Page.MEMBER_PROFILE -> model.backFromMemberProfile()
                else -> Unit
            }
        }
        BackHandler(enabled = model.page in listOf(Page.READ, Page.DETAIL, Page.WRITE, Page.PROFILE, Page.MEMBER_PROFILE), onBack = back)
        Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background, contentColor = MaterialTheme.colorScheme.onSurface) {
            Column(Modifier.safeDrawingPadding().imePadding().fillMaxSize().padding(horizontal = 16.dp)) {
                if (model.busy) LinearProgressIndicator(Modifier.fillMaxWidth())
                if (model.offline && model.page != Page.LOGIN) {
                    Note("连接中断 · 显示最近同步的内容")
                    val context = LocalContext.current
                    if (Build.VERSION.SDK_INT >= 37 && localService(model.service) &&
                        context.checkSelfPermission(Manifest.permission.ACCESS_LOCAL_NETWORK) != PackageManager.PERMISSION_GRANTED) {
                        TextButton({ context.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            Uri.parse("package:" + context.packageName))) }) { Text("打开局域网权限设置") }
                    }
                }
                if (model.notice.isNotEmpty()) {
                    LaunchedEffect(model.notice) {
                        delay(3000)
                        model.dismissNotice()
                    }
                    Surface(color = MaterialTheme.colorScheme.secondaryContainer, shape = RoundedCornerShape(11.dp)) {
                        // 设计稿 `.toast`：12px / 1.4，行高小于字体自然行高，按「行数 × 16.8dp」上报。
                        var laidOut by remember(model.notice) { mutableIntStateOf(0) }
                        Text(model.notice, Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp)
                            .exactLineHeight(laidOut, 16.8.sp), fontSize = 12.sp, lineHeight = 16.8.sp, letterSpacing = 0.sp,
                            color = MaterialTheme.colorScheme.onSecondaryContainer, onTextLayout = { laidOut = it.lineCount })
                    }
                }
                if (model.page != Page.BOARD) MessageRow(model)
                when (model.page) {
                    Page.LOGIN -> Login(model)
                    Page.BOARD -> Board(model)
                    Page.DETAIL -> model.todo?.let { Detail(model, it) }
                    Page.READ -> model.todo?.let { todo ->
                        // 设计稿 readView 的 `.nav`：左 62dp / 中 1fr / 右 72dp（锁定时空栏）三列，最小高 46dp；导航占满 10..350。
                        // 未锁定时右栏是 `.text`「编辑」（62dp 起、靠右），页面里没有底部按钮。
                        val item = todo.items.find { it.id == model.readItem }
                        val editable = todo.lock == null && !todo.blocked && !model.offline
                        Row(Modifier.fillMaxWidth().navBleed().heightIn(min = 46.dp), verticalAlignment = Alignment.CenterVertically) {
                            Box(Modifier.widthIn(min = 62.dp), contentAlignment = Alignment.CenterStart) {
                                NavTextButton("返回", back, icon = R.drawable.ic_chevron_left)
                            }
                            Spacer(Modifier.width(4.dp))
                            Text("事项详情", Modifier.weight(1f), textAlign = TextAlign.Center, fontSize = 14.sp, lineHeight = 22.4.sp,
                                fontWeight = FontWeight(660), letterSpacing = 0.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            Spacer(Modifier.width(4.dp))
                            if (editable && item != null) {
                                Box(Modifier.widthIn(min = 62.dp), contentAlignment = Alignment.CenterEnd) {
                                    NavTextButton("编辑", { model.open(item) }, enabled = !model.busy)
                                }
                            } else {
                                Box(Modifier.width(72.dp))
                            }
                        }
                        if (todo.lock != null) Spacer(Modifier.height(4.dp))
                        LockNote(todo, reading = true)
                        if (item != null) {
                            // 设计稿 `.read-text`：上下 14dp，标题 20px / 1.4 粗体，正文 16px / 1.65。
                            Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(vertical = 14.dp),
                                verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                var laidOut by remember(item.text) { mutableIntStateOf(0) }
                                Text(item.text.substringBefore('\n'), Modifier.exactLineHeight(laidOut, 28.sp), fontSize = 20.sp,
                                    lineHeight = 28.sp, fontWeight = FontWeight.Bold, letterSpacing = 0.sp,
                                    onTextLayout = { laidOut = it.lineCount })
                                if ('\n' in item.text) Text(item.text.substringAfter('\n'), fontSize = 16.sp, lineHeight = 26.4.sp,
                                    letterSpacing = 0.sp)
                            }
                        }
                    }
                    Page.WRITE -> Editor(model, back)
                    Page.PROFILE -> ProfileScreen(model)
                    Page.MEMBER_PROFILE -> MemberProfileScreen(model)
                }
            }
        }
        if (confirmExit && model.page == Page.WRITE) AlertDialog(
            onDismissRequest = { confirmExit = false }, title = { Text("离开编辑？") },
            text = { Text("保留草稿后，可从原入口继续。") },
            confirmButton = { TextButton({ confirmExit = false; model.closeEditor(true) }) { Text("保留草稿并退出") } },
            dismissButton = { TextButton({ confirmExit = false; model.closeEditor(false) }) { Text("放弃修改") } }
        )
    }
}

private fun localService(url: String): Boolean {
    val host = Uri.parse(url.trim()).host?.lowercase()?.removeSurrounding("[", "]") ?: return false
    if (host.contains(':')) return host == "::1" || host.startsWith("fe80:") || host.startsWith("fd") || host.startsWith("fc")
    val parts = host.split('.')
    if (parts.size == 4 && parts.all { (it.toIntOrNull() ?: -1) in 0..255 }) {
        return parts[0] in listOf("10", "127") || parts.take(2) in listOf(listOf("192", "168"), listOf("169", "254")) ||
            parts[0] == "172" && parts[1].toInt() in 16..31
    }
    return !host.contains('.') || host.endsWith(".local") || host.endsWith(".lan")
}

@Composable
private fun Login(model: TodoListViewModel) {
    var url by rememberSaveable { mutableStateOf(model.service) }
    var name by rememberSaveable { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var register by rememberSaveable { mutableStateOf(false) }
    var submitted by remember(register) { mutableStateOf(false) }
    val validation = when {
        name.isBlank() || password.isEmpty() || url.isBlank() -> "请填写用户名、密码和服务地址"
        register && password.length !in 6..128 -> "密码应为 6 至 128 个字符"
        else -> null
    }
    val context = LocalContext.current
    val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        if (granted) model.authenticate(url, name, password, register) else model.localNetworkDenied()
    }
    // 设计稿 `.phone [data-form="auth"]`：标题行盒 31.05dp、分段条、两个 `.group`、金色 `.banner`、44dp 主按钮。
    val colors = MaterialTheme.colorScheme
    Column(Modifier.verticalScroll(rememberScrollState()).padding(top = 16.dp)) {
        Text("相互记", Modifier.padding(top = 8.dp, bottom = 12.dp).exactLineHeight(1, 31.05.sp), fontSize = 27.sp,
            lineHeight = 31.05.sp, fontWeight = FontWeight(770), letterSpacing = (-0.03).em)
        Row(Modifier.fillMaxWidth().background(colors.surfaceContainerLow, RoundedCornerShape(12.dp)).padding(3.dp),
            horizontalArrangement = Arrangement.spacedBy(2.dp)) {
            Segment("登录", !register, Modifier.weight(1f), enabled = !model.busy) { register = false; model.dismissMessage() }
            Segment("注册", register, Modifier.weight(1f), enabled = !model.busy) { register = true; model.dismissMessage() }
        }
        Group("账户", bordered = false) {
            FormField("用户名", name, { name = it })
            FormField(if (register) "密码（至少 6 个字符）" else "密码", password, { password = it }, password = true)
        }
        Group("同步服务") {
            FormField("服务地址", url, { url = it })
        }
        if (submitted && validation != null) Banner(validation, Modifier.padding(top = 8.dp))
        ExactSize {
            Button({
                submitted = true
                if (validation != null) return@Button
                if (Build.VERSION.SDK_INT >= 37 && localService(url) &&
                    context.checkSelfPermission(Manifest.permission.ACCESS_LOCAL_NETWORK) != PackageManager.PERMISSION_GRANTED) {
                    permission.launch(Manifest.permission.ACCESS_LOCAL_NETWORK)
                } else model.authenticate(url, name, password, register)
            }, Modifier.fillMaxWidth().padding(top = 8.dp).defaultMinSize(minHeight = 44.dp), shape = RoundedCornerShape(10.dp),
                // 设计稿 `.phone button:disabled { opacity: .55 }`：连接中时整组 55% 叠在纸色上，文字仍是纸色。
                colors = ButtonDefaults.buttonColors(containerColor = colors.primary, contentColor = colors.background,
                    disabledContainerColor = colors.primary.copy(alpha = 0.55f), disabledContentColor = colors.background),
                contentPadding = PaddingValues(horizontal = 16.dp), enabled = !model.busy) {
                Text(if (model.busy) "正在连接…" else if (register) "注册并进入面板" else "登录",
                    fontSize = 13.sp, lineHeight = 20.8.sp, fontWeight = FontWeight(680), letterSpacing = 0.sp)
            }
        }
    }
}

/** 设计稿 `.field` + `.input`：标签 12px / 680 弱化色，输入框最小高 42dp、1dp rim 描边、圆角 10、14.5px，聚焦时 2dp 金色内描边。 */
@Composable
internal fun FormField(label: String, value: String, change: (String) -> Unit,
                      password: Boolean = false, hint: String = "", enabled: Boolean = true,
                      readOnly: Boolean = false, focusRequester: FocusRequester? = null) {
    val colors = MaterialTheme.colorScheme
    val rim = if (isSystemInDarkTheme()) Color(0xff504a3e) else Color(0xffdcd5c6)
    var focused by remember { mutableStateOf(false) }
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(label, fontSize = 12.sp, lineHeight = 19.2.sp, fontWeight = FontWeight(680), letterSpacing = 0.sp,
            color = colors.onSurfaceVariant)
        BasicTextField(value, change, singleLine = true, enabled = enabled, readOnly = readOnly,
            visualTransformation = if (password) PasswordVisualTransformation() else androidx.compose.ui.text.input.VisualTransformation.None,
            textStyle = MaterialTheme.typography.bodyMedium.copy(fontSize = 14.5.sp, lineHeight = 23.2.sp,
                letterSpacing = 0.sp, color = colors.onSurface),
            cursorBrush = SolidColor(colors.primary),
            modifier = Modifier.fillMaxWidth()
                .then(if (focusRequester != null) Modifier.focusRequester(focusRequester) else Modifier)
                .onFocusChanged { focused = it.isFocused }
                .semantics { contentDescription = label },
            decorationBox = { inner ->
                Box(Modifier.fillMaxWidth().heightIn(min = 42.dp).background(colors.background, RoundedCornerShape(10.dp))
                    .border(if (focused) 2.dp else 1.dp, if (focused) colors.primary else rim, RoundedCornerShape(10.dp))
                    .padding(horizontal = 12.dp, vertical = 8.dp), contentAlignment = Alignment.CenterStart) {
                    if (value.isEmpty() && hint.isNotEmpty()) Text(hint, fontSize = 14.5.sp, lineHeight = 23.2.sp,
                        letterSpacing = 0.sp, color = Color(0xff757575))
                    inner()
                }
            })
    }
}

@Composable
private fun Heading(title: String) = Text(title, fontSize = 27.sp, fontWeight = FontWeight.Bold, lineHeight = 34.sp)

@Composable
internal fun Note(text: String) {
    Surface(color = MaterialTheme.colorScheme.primaryContainer, shape = RoundedCornerShape(12.dp)) {
        Text(text, Modifier.fillMaxWidth().padding(12.dp), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onPrimaryContainer)
    }
}

/** 设计稿 `.notice`：金底金字，13px / 1.65，上下各留 6dp。 */
@Composable
internal fun Notice(text: String) {
    Surface(color = MaterialTheme.colorScheme.primaryContainer, shape = RoundedCornerShape(12.dp),
        modifier = Modifier.padding(vertical = 6.dp)) {
        Text(text, Modifier.fillMaxWidth().padding(12.dp), fontSize = 13.sp, lineHeight = 21.45.sp, letterSpacing = 0.sp,
            color = MaterialTheme.colorScheme.onPrimaryContainer)
    }
}

/** 设计稿 `.hint`：11.5px / 1.55，弱化色；手机规则下 `.set .hint` 是 12px。 */
@Composable
internal fun Hint(text: String, modifier: Modifier = Modifier, fontSize: TextUnit = 11.5.sp) = Text(text, modifier,
    fontSize = fontSize, lineHeight = fontSize * 1.55, letterSpacing = 0.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)

/**
 * 设计稿的行高（标题 1.3 倍）小于 Noto Sans CJK 的自然行高（约 1.45 倍），Compose 的 lineHeight 不会把行盒压到自然行高以下。
 * 这里按「行数 × 设计行高」上报高度，文本在块内垂直居中，字形不会被裁切。
 */
internal fun Modifier.exactLineHeight(lines: Int, leading: TextUnit): Modifier = layout { measurable, constraints ->
    val placeable = measurable.measure(constraints)
    val target = if (lines > 0) (lines * leading.toPx()).roundToInt() else placeable.height
    layout(placeable.width, target) { placeable.place(0, ((target - placeable.height) / 2f).roundToInt()) }
}

/** 设计稿 `.banner`：导航栏下方、滚动内容顶部的提示条；手机规则下圆角 10dp。 */
@Composable
internal fun Banner(text: String, modifier: Modifier = Modifier) {
    val color = MaterialTheme.colorScheme.onPrimaryContainer
    Row(modifier.fillMaxWidth().background(MaterialTheme.colorScheme.primaryContainer, RoundedCornerShape(10.dp))
        .padding(horizontal = 10.dp, vertical = 9.dp).semantics { liveRegion = LiveRegionMode.Polite },
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(9.dp)) {
        Icon(painterResource(R.drawable.ic_info), null, Modifier.size(18.dp), color)
        Text(text, Modifier.weight(1f), fontSize = 15.sp, lineHeight = 24.sp, letterSpacing = 0.sp, color = color)
    }
}

/**
 * 设计稿 `.nav .text`：无底色，13px / 650，左右内边距 6dp，图标与文字间距 3dp，圆角 9dp；
 * 手机规则下最小 44dp 见方，禁用时整体 55% 不透明。
 * 不用 Material 的 TextButton：它的 58dp 最小宽度会把短标签居中推离左边线。
 */
@Composable
internal fun NavTextButton(text: String, onClick: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true,
                           icon: Int? = null, minHeight: Dp = 44.dp) {
    val color = if (enabled) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant
    Row(modifier.defaultMinSize(minWidth = 44.dp, minHeight = minHeight)
        .graphicsLayer { alpha = if (enabled) 1f else 0.55f }
        .clip(RoundedCornerShape(9.dp))
        .clickable(enabled = enabled, role = Role.Button, onClick = onClick)
        .padding(horizontal = 6.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(3.dp)) {
        // 设计稿 `.ic` 默认 18×18，`.nav .text` 没有再缩小。
        if (icon != null) Icon(painterResource(icon), null, Modifier.size(18.dp), color)
        Text(text, fontSize = 13.sp, lineHeight = 20.8.sp, fontWeight = FontWeight(650), letterSpacing = 0.sp,
            color = color, maxLines = 1)
    }
}

/** 设计稿 `.group`：上边线 + 12dp 上内边距，标题 11.5px / 720（[title] 为空时不画标题）。 */
@Composable
internal fun Group(title: String? = null, bordered: Boolean = true, content: @Composable ColumnScope.() -> Unit) {
    val line = MaterialTheme.colorScheme.outlineVariant
    Column(Modifier.fillMaxWidth()
        .then(if (bordered) Modifier.drawBehind { drawRect(line, size = Size(size.width, 1.dp.toPx())) } else Modifier)
        .padding(top = if (bordered) 13.dp else 12.dp, bottom = 4.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        if (title != null) GroupTitle(title)
        content()
    }
}

/** 设计稿 `.group-title`：11.5px / 720 / 字距 .06em，弱化色。 */
@Composable
internal fun GroupTitle(text: String) = Text(text, fontSize = 11.5.sp, lineHeight = 18.4.sp, fontWeight = FontWeight(720),
    letterSpacing = 0.06.em, color = MaterialTheme.colorScheme.onSurfaceVariant)

/** 设计稿 `.mini`：44 高、1dp line 描边、圆角 10、paper 底、12.5px / 620 ink、左右内边距 12dp（边框不占布局，按 13dp 还原）；图标 14dp、间距 5dp。 */
@Composable
internal fun MiniButton(label: String, onClick: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true,
                        contentPadding: PaddingValues = PaddingValues(horizontal = 13.dp), icon: Int? = null) {
    val colors = MaterialTheme.colorScheme
    ExactSize {
        OutlinedButton(onClick, modifier.height(44.dp).graphicsLayer { alpha = if (enabled) 1f else 0.55f }, enabled = enabled,
            shape = RoundedCornerShape(10.dp), border = BorderStroke(1.dp, colors.outlineVariant),
            // 设计稿 `.phone button:disabled { opacity: .55 }`：禁用时整组 55%，所以禁用色沿用自己的颜色，不叠 Material 自带的淡化。
            colors = ButtonDefaults.outlinedButtonColors(containerColor = colors.background, contentColor = colors.onSurface,
                disabledContainerColor = colors.background, disabledContentColor = colors.onSurface),
            contentPadding = contentPadding) {
            if (icon != null) {
                Icon(painterResource(icon), null, Modifier.size(14.dp))
                Spacer(Modifier.width(5.dp))
            }
            Text(label, fontSize = 12.5.sp, lineHeight = 20.sp, fontWeight = FontWeight(620), letterSpacing = 0.sp, maxLines = 1)
        }
    }
}

/** 设计稿的手机规则下按钮高 44dp：关掉 Material 的 48dp 最小触控扩展，让按钮按自身尺寸排版。 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun ExactSize(content: @Composable () -> Unit) =
    CompositionLocalProvider(LocalMinimumInteractiveComponentSize provides 0.dp, content = content)

@Composable
private fun GuidancePage(title: String, close: () -> Unit, showBack: Boolean = true, body: @Composable ColumnScope.() -> Unit) {
    androidx.compose.ui.window.Dialog(close, androidx.compose.ui.window.DialogProperties(usePlatformDefaultWidth = false)) {
        Surface(Modifier.fillMaxSize()) {
            Column(Modifier.fillMaxSize().safeDrawingPadding()) {
                // 设计稿 `.nav`：左上角是「‹ 返回」，标题 14px / 660 在左 60dp 与右 70dp 两栏之间居中。
                Box(Modifier.fillMaxWidth().heightIn(min = 46.dp), contentAlignment = Alignment.Center) {
                    if (showBack) NavTextButton("返回", close, Modifier.align(Alignment.CenterStart).padding(start = 10.dp),
                        icon = R.drawable.ic_chevron_left)
                    Text(title, Modifier.padding(start = 60.dp, end = 70.dp), textAlign = TextAlign.Center, fontSize = 14.sp,
                        lineHeight = 22.4.sp, fontWeight = FontWeight(660), letterSpacing = 0.sp, maxLines = 1,
                        overflow = TextOverflow.Ellipsis)
                }
                // 设计稿 `.scroll.sheet`：左右 16dp、顶部 6dp、底部 12dp。
                Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState())
                    .padding(start = 16.dp, end = 16.dp, top = 6.dp, bottom = 12.dp), content = body)
            }
        }
    }
}

/** 设计稿 `.scroll.sheet` 里的 `.group`：可选 1dp 上边线、12dp 上内边距、8dp 间距，标题 13px / 720。 */
@Composable
private fun SheetGroup(title: String, bordered: Boolean, content: @Composable ColumnScope.() -> Unit) {
    val line = MaterialTheme.colorScheme.outlineVariant
    Column(Modifier.fillMaxWidth()
        .then(if (bordered) Modifier.drawBehind { drawRect(line, size = Size(size.width, 1.dp.toPx())) } else Modifier)
        .padding(top = if (bordered) 13.dp else 12.dp, bottom = 4.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        SheetGroupTitle(title)
        content()
    }
}

/** 设计稿 `.sheet` 里的说明文字：12px / 1.7，弱化色。 */
@Composable
private fun SheetHint(text: String) = Text(text, fontSize = 12.sp, lineHeight = 20.4.sp, letterSpacing = 0.sp,
    color = MaterialTheme.colorScheme.onSurfaceVariant)

/** 设计稿 `.menu` 的投影 `0 16px 40px #1a150c33`：下移 16px、模糊半径 40px（σ 20px），画在面板自己身后。 */
internal fun Modifier.menuShadow(): Modifier = drawBehind {
    val radius = 18.dp.toPx()
    val drop = 16.dp.toPx()
    val paint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
        color = 0x331A150C.toInt()
        // BlurMaskFilter 的 radius 不是 σ：Skia 按 σ = radius × 0.57735 + 0.5px 换算，
        // 想要设计的 σ = 20dp，半径要取 (20dp − 0.5px) / 0.57735 ≈ 34.4dp。
        maskFilter = android.graphics.BlurMaskFilter(34.4.dp.toPx(), android.graphics.BlurMaskFilter.Blur.NORMAL)
    }
    drawContext.canvas.nativeCanvas.drawRoundRect(
        android.graphics.RectF(0f, drop, size.width, size.height + drop), radius, radius, paint)
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ActionSheet(title: String, close: () -> Unit, body: @Composable ColumnScope.() -> Unit) {
    val colors = MaterialTheme.colorScheme
    // 设计稿 `.overlay`：#14120e @ 26% 的遮罩。
    // 跳过「半屏」锚点：面板上方留了 40dp 透明区后，账户菜单的内容会超过半屏，默认会停在半屏锚点并把底部裁掉。
    ModalBottomSheet(onDismissRequest = close, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        dragHandle = null, containerColor = Color.Transparent, scrimColor = Color(0x4214120E)) {
        // 设计稿 `.menu`：1dp 描边、圆角 18；Compose 的 border 不占尺寸，内边距按 17dp 还原。
        // 面板上方留 40dp 透明区：底部面板会裁掉自身范围之外的内容，投影要画在面板外面才看得见。
        // 投影要挂在滚动容器外面：挂在 verticalScroll 之后时，上下方向的溢出被滚动容器裁掉，只剩左右两侧。
        // 设计稿 `.phone .menu`：最高 85%（内容区 652dp 约 554dp），超出时在面板里滚动；标题不限行数。
        Column(Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 40.dp, bottom = 18.dp)) {
            Box(Modifier.fillMaxWidth().menuShadow()) {
                Column(Modifier.fillMaxWidth().heightIn(max = 554.dp).verticalScroll(rememberScrollState())
                    .background(colors.surface, RoundedCornerShape(18.dp))
                    .border(1.dp, colors.outlineVariant, RoundedCornerShape(18.dp))) {
                    // 实测：端上把相邻的全角标点都压成半宽（系统排版默认开启的 chws / halt），主稿只压「」。」、不压「」？」。
                    // 标题里关掉这两个特性，「永久删除「…」？」的问号才和主稿一样与 」 隔开半个字宽。
                    // Text 没有单独的 fontFeatureSettings 参数，要并进 style 里传下去。
                    Text(title, Modifier.padding(start = 17.dp, end = 17.dp, top = 12.dp, bottom = 8.dp), fontSize = 11.5.sp,
                        lineHeight = 18.4.sp, fontWeight = FontWeight(720), letterSpacing = 0.04.em, color = colors.onSurfaceVariant,
                        style = LocalTextStyle.current.copy(fontFeatureSettings = "\"chws\" 0, \"halt\" 0"))
                    body()
                    PanelAction("取消", action = close)
                }
            }
        }
    }
}

/** 设计稿 `.menu-message`：12.5px / 1.55，弱化色，上下 4 / 12dp。 */
@Composable
private fun SheetMessage(text: String) = Text(text, Modifier.padding(start = 17.dp, end = 17.dp, top = 4.dp, bottom = 12.dp),
    fontSize = 12.5.sp, lineHeight = 19.375.sp, letterSpacing = 0.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)

@Composable
private fun DeleteSheet(title: String, item: Boolean, enabled: Boolean, close: () -> Unit, confirm: () -> Unit) {
    ActionSheet("永久删除「$title」？", close) {
        SheetMessage((if (item) "这条事项及其操作记录" else "整张清单、全部事项及操作记录") + "将对所有成员永久删除，归档中也会消失，无法恢复。")
        PanelAction("确认永久删除", R.drawable.ic_trash, danger = true, enabled = enabled, action = confirm)
    }
}

@Composable
private fun ScopeMembers(model: TodoListViewModel, todo: Todo, modifier: Modifier = Modifier) {
    if (todo.shared) Text(todo.members.joinToString("、") { if (it.id == model.snapshot?.user?.id) "我" else it.displayName },
        modifier, fontSize = 11.5.sp, lineHeight = 18.4.sp, letterSpacing = 0.sp,
        color = MaterialTheme.colorScheme.onSurfaceVariant)
}

@Composable
private fun MessageRow(model: TodoListViewModel) {
    if (model.message.isNotEmpty()) Row(verticalAlignment = Alignment.CenterVertically) {
        Text(model.message, Modifier.weight(1f), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.error)
        TextButton(model::dismissMessage) { Text("关闭") }
    }
}

@Composable
private fun Board(model: TodoListViewModel) {
    val dialog = model.dialog
    var menu by remember { mutableStateOf(false) }
    var accountMenu by remember { mutableStateOf(false) }
    var hiddenInvite by rememberSaveable { mutableStateOf<String?>(null) }
    // One panel node for the whole board: the title and every action are read back
    // from the pressed list's id, so no card can act on another card's Todo.
    var actionRequest by remember { mutableStateOf<BoardActionRequest?>(null) }
    var deletingId by remember { mutableStateOf<String?>(null) }
    val closePanel = { actionRequest?.press?.clear(); actionRequest = null }
    var startShared by rememberSaveable { mutableStateOf(false) }
    if (dialog != "join") MessageRow(model)
    if (model.createOpen) {
        CreateTodoScreen(model, startShared, close = { startShared = false; model.closeCreate() })
        return
    }
    if (dialog == "invites") {
        InvitationsScreen(model, join = { model.openJoin() }) { model.closeDialog() }
        return
    }
    if (dialog == "join") {
        JoinScreen(model) { model.closeDialog() }
        return
    }
    if (accountMenu) ActionSheet("账户与加入协作", { accountMenu = false }) {
        val colors = MaterialTheme.colorScheme
        val line = colors.outlineVariant
        PanelAction("个人资料", R.drawable.ic_members, enabled = !model.busy) { accountMenu = false; model.openProfile() }
        PanelAction("用邀请码加入", R.drawable.ic_user_plus) { accountMenu = false; model.openJoin() }
        // 设计稿里「服务地址」也是一条菜单项：1dp 上边线、12px 上下 / 16px 左右内边距、图标 17dp、说明 11px 靠右。
        Row(Modifier.fillMaxWidth().drawBehind { drawRect(line, size = Size(size.width, 1.dp.toPx())) }
            .padding(start = 17.dp, end = 17.dp, top = 13.dp, bottom = 12.dp), verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Icon(painterResource(R.drawable.ic_info), null, Modifier.size(17.dp), colors.onSurfaceVariant)
            Text("服务地址", fontSize = 14.5.sp, lineHeight = 23.2.sp, letterSpacing = 0.sp, color = colors.onSurface)
            Text(model.service, Modifier.weight(1f), fontSize = 11.sp, lineHeight = 17.6.sp, letterSpacing = 0.sp,
                color = colors.onSurfaceVariant, textAlign = TextAlign.End)
        }
        PanelAction("退出登录", R.drawable.ic_close, danger = true) { accountMenu = false; model.openLogout() }
    }
    if (menu) ActionSheet("更多", { menu = false }) {
        PanelAction(if (model.receivedInvites.isEmpty()) "协作邀请" else "协作邀请 · ${model.receivedInvites.size}",
            R.drawable.ic_members) { menu = false; model.openInvites() }
    }
    if (dialog == "early") GuidancePage("统一切换前", { model.closeDialog() }, showBack = false) {
        SheetGroup("当前版本", bordered = false) {
            Notice("关系协作将在统一切换后开放。")
            SheetHint("仍可按原规则使用个人与协作清单。旧邀请码仍按原期限有效，暂不更改分类或权限。")
        }
        Spacer(Modifier.height(8.dp))
        SheetGroup("提前安装的设备", bordered = true) {
            SheetHint("请留意原安装渠道的切换时间。切换后旧页面上的确认失效，请联网核对后重新操作。")
        }
    }
    val firstUse = model.snapshot?.todos?.isEmpty() == true && model.filter == Filter.ALL
    // 设计稿 `.phone .nav`：通栏三列（62dp / 1fr / 90dp）、高 46dp、左右内边距 10dp。
    Row(Modifier.fillMaxWidth().bleedHorizontally().height(46.dp).padding(horizontal = 10.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        Box(Modifier.width(62.dp), contentAlignment = Alignment.CenterStart) {
            Box(Modifier.size(44.dp).clip(RoundedCornerShape(10.dp)).clickable(role = Role.Button) { accountMenu = true }
                .semantics { contentDescription = "账户" }, contentAlignment = Alignment.Center) {
                model.snapshot?.user?.let { MemberAvatar(model, it, 30.dp) }
            }
        }
        Box(Modifier.weight(1f), contentAlignment = Alignment.Center) {
            Text("相互记", fontSize = 14.sp, lineHeight = 22.4.sp, fontWeight = FontWeight(660), letterSpacing = 0.sp,
                maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        Row(Modifier.width(90.dp), horizontalArrangement = Arrangement.spacedBy(2.dp), verticalAlignment = Alignment.CenterVertically) {
            NavIconButton(R.drawable.ic_user_plus, "建立关系", onClick = { model.openGuidance() })
            Box {
                NavIconButton(R.drawable.ic_more, "更多", onClick = { menu = true })
                if (model.receivedInvites.isNotEmpty()) {
                    // 设计稿 `.nav .iconbtn .badge`：15dp 高、圆点、数字 10px / 720，纸色字。
                    Box(Modifier.align(Alignment.TopEnd).padding(top = 5.dp, end = 4.dp)
                        .defaultMinSize(minWidth = 15.dp, minHeight = 15.dp)
                        .background(MaterialTheme.colorScheme.primary, CircleShape).padding(horizontal = 4.dp),
                        contentAlignment = Alignment.Center) {
                        Text(model.receivedInvites.size.toString(), fontSize = 10.sp, lineHeight = 10.sp,
                            fontWeight = FontWeight(720), color = MaterialTheme.colorScheme.background)
                    }
                }
            }
        }
    }
    Row(Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.surfaceContainerLow, RoundedCornerShape(12.dp)).padding(3.dp),
        horizontalArrangement = Arrangement.spacedBy(2.dp)) {
        Filter.entries.forEach { choice ->
            if (choice == Filter.SHARED) Segment("关系", false, Modifier.weight(1f)) { model.openGuidance() }
            val label = if (choice == Filter.SHARED) "单独共享" else choice.label
            Segment(label, model.filter == choice, Modifier.weight(if (choice == Filter.SHARED) 1.4f else 1f),
                enabled = !model.busy, spoken = "筛选 $label") { model.filter = choice }
        }
    }
    // 设计稿 `.phone .tools`：上下各 6dp，左侧「建立关系」入口，右侧是无轨道、无图标的视图切换。
    if (!firstUse) Row(Modifier.fillMaxWidth().padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        Row(Modifier.height(44.dp).clip(RoundedCornerShape(9.dp)).clickable(role = Role.Button) { model.openGuidance() },
            verticalAlignment = Alignment.CenterVertically) {
            Icon(painterResource(R.drawable.ic_plus), null, Modifier.size(18.dp), MaterialTheme.colorScheme.primary)
            Spacer(Modifier.width(4.dp))
            Text("建立关系", fontSize = 12.5.sp, lineHeight = 20.sp, fontWeight = FontWeight(620), letterSpacing = 0.sp,
                color = MaterialTheme.colorScheme.primary, maxLines = 1)
        }
        Spacer(Modifier.weight(1f))
        Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
            LayoutSwitch("瀑布流", model.cards) { model.switchView(true) }
            LayoutSwitch("列表", !model.cards) { model.switchView(false) }
        }
    }
    model.receivedInvites.firstOrNull()?.takeUnless { it.id == hiddenInvite }?.let { first ->
        val count = model.receivedInvites.size
        // 设计稿 `.banner.invite-hint`：上下 4dp / 左右 10dp、圆角 10、整行可点，右侧是 44dp 的收起按钮。
        Column(Modifier.padding(bottom = 8.dp)) {
            Row(Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.primaryContainer, RoundedCornerShape(10.dp))
                .padding(horizontal = 10.dp, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                Row(Modifier.weight(1f).height(44.dp).clip(RoundedCornerShape(9.dp)).clickable(role = Role.Button) { model.openInvites() },
                    verticalAlignment = Alignment.CenterVertically) {
                    Icon(painterResource(R.drawable.ic_members), null, Modifier.size(18.dp), MaterialTheme.colorScheme.primary)
                    Spacer(Modifier.width(4.dp))
                    Text(" $count 份邀请待确认", fontSize = 12.5.sp, lineHeight = 20.sp, fontWeight = FontWeight(620),
                        letterSpacing = 0.sp, color = MaterialTheme.colorScheme.primary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                ExactSize {
                    IconButton({ hiddenInvite = first.id }, Modifier.size(44.dp).semantics { contentDescription = "收起邀请提示" }) {
                        // 设计稿 `.linkbtn .ic { margin-right: 4px }`：18dp 图标加 4dp 外边距，整体在 44dp 按钮里居中。
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Icon(painterResource(R.drawable.ic_close), null, Modifier.size(18.dp),
                                MaterialTheme.colorScheme.primary)
                            Spacer(Modifier.width(4.dp))
                        }
                    }
                }
            }
        }
    }

    val lists = model.snapshot?.todos.orEmpty()
        .filter(model.filter::includes)
        .sortedBy { it.isComplete }
    val groups = listOf(false, true).filter { shared ->
        !firstUse && lists.isNotEmpty() && (model.filter == Filter.ALL || lists.any { it.shared == shared })
    }.sortedBy { shared -> lists.none { it.shared == shared } }
    val span = androidx.compose.foundation.lazy.staggeredgrid.StaggeredGridItemSpan.FullLine
    val line = MaterialTheme.colorScheme.outlineVariant
    Column(Modifier.fillMaxSize()) {
        BoxWithConstraints(Modifier.weight(1f)) {
            val columns = if (!model.cards) 1 else if (maxWidth >= 600.dp) 3 else 2
            // 设计稿 `.phone .cards` 是 row-gap: 0：卡片之间那 8dp 来自每张卡片自己的行跨度（ceil(高度 + 8)），
            // 分组标题、分隔线和空状态提示后面都没有间距，所以网格间距一律为 0，间距由各 item 自己给。
            LazyVerticalStaggeredGrid(columns = StaggeredGridCells.Fixed(columns), verticalItemSpacing = 0.dp,
                horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                if (firstUse) item(span = span) {
                    // 设计稿 `.empty`：56dp 上留白、30dp 弱化色图标、15px 标题、`.commit` 主按钮与 `.linkbtn` 链接。
                    Column(Modifier.fillMaxWidth().padding(top = 56.dp, start = 16.dp, end = 16.dp, bottom = 20.dp),
                        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        Icon(painterResource(R.drawable.ic_checklist), null, Modifier.size(30.dp),
                            MaterialTheme.colorScheme.onSurfaceVariant)
                        // 设计稿 `.empty strong`：15px 粗体、正文墨色。
                        Text("先记一件自己的事", fontSize = 15.sp, lineHeight = 24.sp, fontWeight = FontWeight.Bold,
                            letterSpacing = 0.sp, color = MaterialTheme.colorScheme.onSurface)
                        ExactSize {
                            Button({ startShared = false; model.openCreate() }, Modifier.fillMaxWidth().defaultMinSize(minHeight = 44.dp),
                                shape = RoundedCornerShape(13.dp), colors = actionColors(), contentPadding = PaddingValues(10.dp)) {
                                Text("新建个人清单", fontSize = 14.sp, lineHeight = 22.4.sp, fontWeight = FontWeight(680), letterSpacing = 0.sp)
                            }
                        }
                        ExactSize {
                            TextButton({ model.openGuidance() }, Modifier.defaultMinSize(minHeight = 44.dp),
                                contentPadding = PaddingValues(0.dp)) {
                                Text("建立关系", fontSize = 12.5.sp, lineHeight = 20.sp, fontWeight = FontWeight(620),
                                    letterSpacing = 0.sp, color = MaterialTheme.colorScheme.primary)
                            }
                        }
                    }
                } else if (lists.isEmpty()) item(span = span) {
                    Hint(if (model.snapshot == null) "正在读取清单…" else if (model.filter == Filter.ARCHIVED) "暂无归档清单" else "暂无清单")
                }
                groups.forEachIndexed { index, shared ->
                    val entries = lists.filter { it.shared == shared }
                    if (index > 0) item(span = span) {
                        // 设计稿 `.set { margin-bottom: 12px }` + `.set + .set { border-top; padding-top: 6px }`：
                        // 卡片模式里卡片自带 8dp 行跨度，线在卡片下沿之后 26dp；列表模式是 12dp。
                        Column(Modifier.fillMaxWidth().padding(top = if (model.cards) 18.dp else 12.dp, bottom = 6.dp)) {
                            HorizontalDivider(color = line)
                        }
                    }
                    item(span = span) {
                        GroupHead(shared, showAdd = model.filter != Filter.ARCHIVED, top = 10.dp, bottom = 10.dp) {
                            startShared = shared
                            model.openCreate()
                        }
                    }
                    if (entries.isEmpty()) item(span = span) { Hint("暂无未归档清单", Modifier.padding(start = 40.dp), fontSize = 12.sp) }
                    itemsIndexed(entries, key = { _, it -> it.id }) { i, todo ->
                        Box(Modifier.animateItem(placementSpec = tween(200)).then(
                            if (i > 0 && !model.cards) Modifier.drawBehind { drawRect(line, size = Size(size.width, 1.dp.toPx())) }
                            else Modifier
                        ).then(if (model.cards) Modifier.padding(bottom = 8.dp) else Modifier)) {
                            if (model.cards) TodoCard(model, todo, { actionRequest = it }, { deletingId = it })
                            else ListRow(model, todo, { actionRequest = it }, { deletingId = it })
                        }
                    }
                }
            }
        }
        // 设计稿 `.foot`：通栏 1dp 上边线 + 8dp 上内边距，提交按钮 44dp 高、圆角 13。
        if (!firstUse) Column(Modifier.fillMaxWidth()) {
            HorizontalDivider(Modifier.bleedHorizontally(), color = line)
            ExactSize {
                Button({ startShared = false; model.openCreate() }, Modifier.fillMaxWidth().padding(top = 8.dp).heightIn(min = 44.dp),
                    enabled = !model.busy, shape = RoundedCornerShape(13.dp), contentPadding = PaddingValues(10.dp),
                    colors = actionColors()) {
                    Text("＋ 新建清单 · 默认个人", fontSize = 14.sp, lineHeight = 22.4.sp, fontWeight = FontWeight(680), letterSpacing = 0.sp)
                }
            }
        }
    }
    BoardActionPanel(model, actionRequest, closePanel) { id -> closePanel(); deletingId = id }
    deletingId?.let { id ->
        model.todoById(id)?.let { todo ->
            DeleteSheet(todo.title, false, !model.busy && !todo.blocked && !model.offline, { deletingId = null }) {
                deletingId = null
                model.deleteFromBoard(id)
            }
        }
    }
    if (dialog == "logout") ActionSheet("退出登录？", { model.closeDialog() }) {
        SheetMessage("重新登录后可以继续查看你的清单。")
        PanelAction("退出登录", R.drawable.ic_close, danger = true) { model.closeDialog(); model.signOut() }
    }
}

/** 设计稿 `.segment button`：12px / 620、圆角 9、44dp 见方；选中态是 raised 底 + 1px 投影。 */
@Composable
internal fun Segment(label: String, active: Boolean, modifier: Modifier = Modifier, enabled: Boolean = true,
                    spoken: String? = null, select: () -> Unit) {
    val colors = MaterialTheme.colorScheme
    val shade = if (isSystemInDarkTheme()) Color(0x4d000000) else Color(0x17322500)
    ExactSize {
        TextButton(select, enabled = enabled, colors = ButtonDefaults.textButtonColors(
            containerColor = if (active) colors.surface else Color.Transparent,
            contentColor = if (active) colors.onSurface else colors.onSurfaceVariant,
            // 设计稿 `.phone button:disabled { opacity: .55 }`：禁用时整组 55%，所以禁用色沿用自己的颜色，不叠 Material 自带的淡化。
            disabledContainerColor = if (active) colors.surface else Color.Transparent,
            disabledContentColor = if (active) colors.onSurface else colors.onSurfaceVariant
        ), shape = RoundedCornerShape(9.dp), contentPadding = PaddingValues(horizontal = 2.dp),
            modifier = modifier.defaultMinSize(minWidth = 44.dp, minHeight = 44.dp)
                .then(if (active) Modifier.shadow(1.dp, RoundedCornerShape(9.dp), ambientColor = shade, spotColor = shade) else Modifier)
                .graphicsLayer { alpha = if (enabled) 1f else 0.55f }
                .semantics {
                    selected = active
                    role = Role.Tab
                    // The 「归档」 filter and the 「归档」 panel action must not share a label.
                    if (spoken != null) contentDescription = spoken
                }) {
            Text(label, fontSize = 12.sp, lineHeight = 19.2.sp, fontWeight = FontWeight(620), letterSpacing = 0.sp, maxLines = 1)
        }
    }
}

/** 设计稿 `.nav .iconbtn`：44dp 见方、圆角 10、18dp 金色图标。 */
@Composable
private fun NavIconButton(icon: Int, description: String, onClick: () -> Unit, modifier: Modifier = Modifier) =
    Box(modifier.size(44.dp).clip(RoundedCornerShape(10.dp)).clickable(role = Role.Button, onClick = onClick),
        contentAlignment = Alignment.Center) {
        Icon(painterResource(icon), description, Modifier.size(18.dp), MaterialTheme.colorScheme.primary)
    }

/** 设计稿 `.phone .layout button`：无轨道、无图标，选中态是金底金字。 */
@Composable
private fun LayoutSwitch(label: String, active: Boolean, select: () -> Unit) {
    val colors = MaterialTheme.colorScheme
    ExactSize {
        TextButton(select, shape = RoundedCornerShape(9.dp), contentPadding = PaddingValues(horizontal = 7.dp),
            modifier = Modifier.defaultMinSize(minWidth = 44.dp, minHeight = 44.dp).semantics { selected = active; role = Role.Tab },
            colors = ButtonDefaults.textButtonColors(containerColor = if (active) colors.primaryContainer else Color.Transparent,
                contentColor = if (active) colors.primary else colors.onSurfaceVariant)) {
            Text(label, fontSize = 12.sp, lineHeight = 19.2.sp, fontWeight = FontWeight(620), letterSpacing = 0.sp, maxLines = 1)
        }
    }
}

/** 设计稿 `.scope-head`：30×30 subtle 方块 + 17dp 图标，标题 16px 粗体、副标题 12px，右侧是 44dp 金底加号。 */
@Composable
private fun GroupHead(shared: Boolean, showAdd: Boolean, top: Dp, bottom: Dp, onAdd: () -> Unit) {
    val colors = MaterialTheme.colorScheme
    Row(Modifier.fillMaxWidth().padding(top = top, bottom = bottom), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(30.dp).background(colors.surfaceContainerLow, RoundedCornerShape(9.dp)), contentAlignment = Alignment.Center) {
            Icon(painterResource(if (shared) R.drawable.ic_user_plus else R.drawable.ic_lock), null, Modifier.size(17.dp),
                colors.onSurfaceVariant)
        }
        Column(Modifier.weight(1f).padding(start = 10.dp)) {
            Text(if (shared) "单独共享" else "个人", fontSize = 16.sp, lineHeight = 23.2.sp, fontWeight = FontWeight.Bold,
                letterSpacing = 0.sp, color = colors.onSurface)
            // 设计稿 `small` 自带 1.55 倍行高（手机版只把字号改成 12px），不是 `.scope-copy` 的 1.45。
            Text(if (shared) "逐张邀请，接受后仅共享该张" else "仅自己可见", Modifier.padding(top = 3.dp), fontSize = 12.sp,
                lineHeight = 18.6.sp, letterSpacing = 0.sp, color = colors.onSurfaceVariant)
        }
        if (showAdd) Box(Modifier.size(44.dp).clip(RoundedCornerShape(13.dp)).background(colors.primaryContainer)
            .clickable(role = Role.Button, onClick = onAdd), contentAlignment = Alignment.Center) {
            Icon(painterResource(R.drawable.ic_plus), if (shared) "新建单独共享清单" else "新建个人清单", Modifier.size(18.dp),
                colors.primary)
        }
    }
}

// Row padding, the 30dp tile and the two 10dp gaps come out of the row before the avatar stack.
private val ROW_CHROME = 59.dp
private fun progress(todo: Todo) = if (todo.items.isEmpty()) "暂无事项" else "" + todo.completed + "/" + todo.items.size

/** 详情页的创建时间：到分钟；缺失时显示「创建时间未知」。 */
@Composable
private fun CreationTime(createdAt: Long?) {
    val text = if (createdAt == null) "创建时间未知" else
        SimpleDateFormat("M月d日 HH:mm", Locale.CHINA).format(Date(createdAt))
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        Icon(painterResource(R.drawable.ic_clock), null, Modifier.size(12.dp), MaterialTheme.colorScheme.onSurfaceVariant)
        Text(text, fontSize = 11.5.sp, lineHeight = 18.4.sp, letterSpacing = 0.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
private fun TodoCard(model: TodoListViewModel, todo: Todo, onRequest: (BoardActionRequest) -> Unit,
                     onDelete: (String) -> Unit) =
    TodoActions(model, todo, onRequest = onRequest, onDelete = onDelete) { target, press, _ ->
        val shape = RoundedCornerShape(14.dp)
        val highlighted = press.highlighted
        // 本人创建的清单用强调色描边区分；颜色之外还有创建者行的「我」。
        val mine = model.isMine(todo)
        Column(target.clip(shape)
            .background(if (highlighted) MaterialTheme.colorScheme.surfaceContainerLow else MaterialTheme.colorScheme.surface)
            .border(if (highlighted) 2.dp else 1.dp,
                if (highlighted || mine) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outlineVariant, shape)
            .padding(if (highlighted) 12.dp else 11.dp)) {
            // 设计稿卡片头部各行自带自己的上间距（.creator-line 4、.who 3、.lockline 4、.card-progress 4），不是统一的 4dp。
            Column(Modifier.fillMaxWidth()) {
                BoxWithConstraints(Modifier.fillMaxWidth()) {
                    val stackWidth = maxWidth - TITLE_RESERVE
                    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.Top,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        var laidOut by remember { mutableIntStateOf(0) }
                        Text(todo.title, Modifier.weight(1f).exactLineHeight(laidOut, 21.12.sp), fontWeight = FontWeight.Bold,
                            fontSize = 16.sp, lineHeight = 21.12.sp, letterSpacing = 0.sp, maxLines = 2, overflow = TextOverflow.Ellipsis,
                            onTextLayout = { laidOut = it.lineCount })
                        CollaboratorStack(model, todo, avatarSize = 18.dp, ring = MaterialTheme.colorScheme.surface,
                            available = stackWidth)
                    }
                }
                CreatorLine(model, todo, modifier = Modifier.padding(top = 4.dp))
                ScopeMembers(model, todo, Modifier.padding(top = 3.dp))
                if (todo.blocked) {
                    // 设计稿 `.lockline`：上距 4，12dp 金色锁图标 + 4dp 间距 + 12px / 650 金色「{成员}正在编辑」。
                    Row(Modifier.padding(top = 4.dp), verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                        Icon(painterResource(R.drawable.ic_lock), null, Modifier.size(12.dp), MaterialTheme.colorScheme.primary)
                        Text(todo.lock!!.name + "正在编辑", fontSize = 12.sp, lineHeight = 19.2.sp, fontWeight = FontWeight(650),
                            letterSpacing = 0.sp, color = MaterialTheme.colorScheme.primary)
                    }
                }
                Text("${todo.completed}/${todo.items.size}", Modifier.align(Alignment.End).padding(top = 4.dp, bottom = 2.dp),
                    fontWeight = FontWeight(650), fontSize = 11.25.sp, lineHeight = 18.sp, letterSpacing = 0.sp,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            HorizontalDivider(Modifier.padding(bottom = 2.dp), color = MaterialTheme.colorScheme.outlineVariant)
            if (todo.items.isEmpty()) Text("暂无事项", Modifier.padding(top = 8.dp, bottom = 2.dp), fontSize = 12.sp,
                lineHeight = 19.2.sp, letterSpacing = 0.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
            // iOS animates the preview rows when checking an item reorders them.
            // Compose reads the system animation scale, so "remove animations"
            // updates in place without extra code.
            LookaheadScope {
                todo.previewItems.forEach { item ->
                    key(item.id) {
                        // The row itself carries no pointer input, so its 44dp checkbox may
                        // overflow the 34dp row and the lower row wins the overlapping strip.
                        Row(Modifier.fillMaxWidth().height(if (item.lastRecord == null) 34.dp else 44.dp)
                            .animateBounds(this@LookaheadScope,
                                boundsTransform = BoundsTransform { _, _ -> tween(200, easing = FastOutSlowInEasing) }),
                            verticalAlignment = Alignment.CenterVertically) {
                            ItemCheck(model, todo, item, press)
                            Column(Modifier.weight(1f).padding(start = 2.dp)) {
                                // 设计稿 `.task` 15px / 1.3、`.phone .peek` 11.5px / 1.35（上间距 1dp）：都比字体自然行高小，按设计行高上报。
                                ItemLabel(item, 15f, lines = 2, Modifier.fillMaxWidth(), leading = 19.5.sp)
                                item.lastRecord?.let {
                                    Text((if (it.actorId == model.snapshot?.user?.id) "我" else it.actorName) + " " + it.actionLabel,
                                        Modifier.padding(top = 1.dp).exactLineHeight(1, 15.525.sp),
                                        fontSize = 11.5.sp, lineHeight = 15.525.sp, letterSpacing = 0.sp,
                                        color = MaterialTheme.colorScheme.secondary, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                }
                            }
                        }
                    }
                }
            }
            if (todo.items.size > Todo.PREVIEW_LIMIT) {
                // 设计稿 `.more`：上 2dp、34dp 高、12.5px / 650；ExactSize 关掉 Material 的 48dp 最小触控扩展。
                ExactSize {
                    TextButton({ press.tap { if (!model.busy) model.show(todo.id) } }, enabled = !model.busy,
                        contentPadding = PaddingValues(2.dp), modifier = Modifier.padding(top = 2.dp).height(34.dp)) {
                        Text("查看全部 " + todo.items.size + " 项", fontSize = 12.5.sp, lineHeight = 20.sp,
                            fontWeight = FontWeight(650), letterSpacing = 0.sp)
                    }
                }
            }
        }
    }

@Composable
private fun TodoTile(shared: Boolean) {
    Box(Modifier.size(30.dp).background(
        if (shared) MaterialTheme.colorScheme.primaryContainer else MaterialTheme.colorScheme.surfaceContainerLow,
        RoundedCornerShape(9.dp)), contentAlignment = Alignment.Center) {
        Icon(painterResource(if (shared) R.drawable.ic_members else R.drawable.ic_checklist),
            if (shared) "协作清单" else "个人清单", Modifier.size(17.dp),
            if (shared) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
private fun CircleCheck(done: Boolean, size: Dp = 19.dp) {
    val shade = if (done) MaterialTheme.colorScheme.secondary else MaterialTheme.colorScheme.onSurfaceVariant
    val fill = if (done) MaterialTheme.colorScheme.secondaryContainer else Color.Transparent
    Box(Modifier
        // 设计稿 `.check .mark` 在 44px 的勾选按钮里居中，偏移 12.5px；浏览器把盒子对齐到整像素后落在 13px。
        .offset(x = 0.5.dp)
        .size(size)
        .drawBehind {
            // 设计稿 `.check .mark` 的 1.4px 描边：浏览器把边框宽度向下取整到整 CSS 像素（4× 屏上正好 4 个物理像素 = 1dp），
            // Compose 的 border 会向上取整成 6px，所以这里直接按 1dp 画。
            val stroke = floor(1.dp.toPx() + 0.001f).coerceAtLeast(1f)
            val radius = (this.size.minDimension - stroke) / 2
            if (done) drawCircle(fill, radius + stroke / 2)
            drawCircle(shade, radius, style = Stroke(stroke))
            if (done) {
                // 设计稿 `.check .mark .ic`：11×11 的 i-check（viewBox 24，描边 1.7 → 0.78dp，圆头圆角），在圆里居中。
                val unit = 11.dp.toPx() / 24f
                val left = (this.size.width - 11.dp.toPx()) / 2f
                val top = (this.size.height - 11.dp.toPx()) / 2f
                val check = Path().apply {
                    moveTo(left + 5f * unit, top + 12.5f * unit)
                    lineTo(left + 9.5f * unit, top + 17f * unit)
                    lineTo(left + 19f * unit, top + 7f * unit)
                }
                drawPath(check, shade, style = Stroke(width = 1.7f * unit, cap = StrokeCap.Round, join = StrokeJoin.Round))
            }
        })
}

@Composable
private fun ItemLabel(item: TodoItem, size: Float, lines: Int = 2, modifier: Modifier = Modifier,
                      weight: FontWeight? = null, spacing: TextUnit = 0.sp,
                      leading: TextUnit = TextUnit.Unspecified) {
    var laidOut by remember { mutableIntStateOf(0) }
    Text(item.title,
        modifier = if (leading == TextUnit.Unspecified) modifier else modifier.exactLineHeight(laidOut, leading),
        fontSize = size.sp, lineHeight = if (leading == TextUnit.Unspecified) (size + 4).sp else leading,
        fontWeight = weight, letterSpacing = spacing, onTextLayout = { laidOut = it.lineCount },
        maxLines = lines, overflow = TextOverflow.Ellipsis, textDecoration = if (item.done) TextDecoration.LineThrough else null,
        color = if (item.done) MaterialTheme.colorScheme.onSurfaceVariant else MaterialTheme.colorScheme.onSurface)
}

@Composable
private fun ItemCheck(model: TodoListViewModel, todo: Todo, item: TodoItem, press: BoardPressState? = null,
                      hit: Dp = 44.dp, visual: Dp = 19.dp) {
    val enabled = !todo.blocked && !model.busy && !model.offline
    // requiredSize keeps the hit area at its full size even inside a shorter row.
    // 设计稿 `.phone button:disabled { opacity: .55 }`：只读、忙碌或离线时勾选圈整组 55%。
    Box(Modifier.requiredSize(hit).graphicsLayer { alpha = if (enabled) 1f else 0.55f }
        .semantics { contentDescription = (if (item.done) "取消完成：" else "完成：") + item.title }
        .toggleable(item.done, enabled = enabled, role = Role.Checkbox,
            onValueChange = { press?.tap { model.check(todo, item) } ?: model.check(todo, item) }),
        contentAlignment = Alignment.Center) { CircleCheck(item.done, visual) }
}

/**
 * A drag only reveals the action. Both tapping it and the accessibility action open the same confirmation.
 * 设计稿 `.swipe-row`：删除按钮 64dp 宽、与行等高、直角、danger-fill 底、15px / 400；[slide] 时整行左移 64dp
 * （看板行），否则只把内容收窄 64dp（详情事项）。
 */
@Composable
internal fun SwipeDelete(enabled: Boolean, requestDelete: () -> Unit, slide: Boolean = false,
                         content: @Composable (Boolean) -> Unit) {
    if (!enabled) { content(false); return }
    var revealed by remember { mutableStateOf(false) }
    var drag by remember { mutableFloatStateOf(0f) }
    val threshold = with(LocalDensity.current) { 28.dp.toPx() }
    val inset by animateDpAsState(if (revealed) 64.dp else 0.dp, tween(200, easing = LinearOutSlowInEasing), label = "删除操作")
    val fill = if (isSystemInDarkTheme()) Color(0xff45251f) else Color(0xfff8e5e0)
    Box(Modifier.fillMaxWidth().clipToBounds().semantics {
        customActions = listOf(CustomAccessibilityAction("删除") { requestDelete(); true })
    }.draggable(rememberDraggableState { drag += it }, Orientation.Horizontal,
        onDragStarted = { drag = 0f }, onDragStopped = {
            if (drag < -threshold) revealed = true else if (drag > threshold) revealed = false
        })) {
        Box(Modifier.fillMaxWidth().then(
            if (slide) Modifier.offset { IntOffset(-inset.roundToPx(), 0) } else Modifier.padding(end = inset)
        )) { content(revealed) }
        if (revealed) Box(Modifier.matchParentSize()) {
            Box(Modifier.align(Alignment.CenterEnd).width(64.dp).fillMaxHeight().background(fill)
                .clickable(role = Role.Button, onClick = { revealed = false; requestDelete() }),
                contentAlignment = Alignment.Center) {
                Text("删除", fontSize = 15.sp, fontWeight = FontWeight.Normal, letterSpacing = 0.sp,
                    color = MaterialTheme.colorScheme.error)
            }
        }
    }
}

@Composable
private fun ListRow(model: TodoListViewModel, todo: Todo, onRequest: (BoardActionRequest) -> Unit,
                    onDelete: (String) -> Unit) {
    TodoActions(model, todo, allowSwipe = true, onRequest = onRequest, onDelete = onDelete) { target, press, _ ->
        val shape = RoundedCornerShape(16.dp)
        val highlighted = press.highlighted
        val mine = model.isMine(todo)
        val accent = MaterialTheme.colorScheme.primary
        BoxWithConstraints(Modifier.fillMaxWidth()) {
            val stackWidth = maxWidth - ROW_CHROME - TITLE_RESERVE
            Row(target.then(
                if (highlighted) Modifier.clip(shape).background(MaterialTheme.colorScheme.surfaceContainerLow)
                    .border(1.5.dp, accent, shape) else Modifier
            ).drawBehind {
                // 本人创建的清单用左侧竖条区分；颜色之外还有创建者行的「我」。
                if (mine) drawRect(accent, size = Size(3.dp.toPx(), size.height))
            }.padding(start = if (mine) 9.dp else 0.dp, end = 0.dp, top = 10.dp, bottom = 10.dp),
                verticalAlignment = Alignment.CenterVertically) {
                TodoTile(todo.shared)
                Spacer(Modifier.width(10.dp))
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                    var laidOut by remember { mutableIntStateOf(0) }
                    Text(todo.title, Modifier.exactLineHeight(laidOut, 19.5.sp), fontSize = 15.sp, lineHeight = 19.5.sp,
                        fontWeight = FontWeight(660), letterSpacing = 0.sp, color = MaterialTheme.colorScheme.onSurface,
                        maxLines = 2, overflow = TextOverflow.Ellipsis, onTextLayout = { laidOut = it.lineCount })
                    CreatorLine(model, todo, avatarSize = 17.dp, modifier = Modifier.padding(top = 4.dp))
                    ScopeMembers(model, todo)
                }
                Spacer(Modifier.width(10.dp))
                Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(3.dp)) {
                    CollaboratorStack(model, todo, avatarSize = 18.dp, ring = MaterialTheme.colorScheme.surface,
                        available = stackWidth)
                    Text(progress(todo), fontSize = 13.sp, lineHeight = 20.8.sp, fontWeight = FontWeight(650), letterSpacing = 0.sp,
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                    if (todo.isComplete) Text("已完成", fontSize = 12.5.sp, lineHeight = 19.375.sp, letterSpacing = 0.sp,
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
        }
    }
}

/**
 * 设计稿 `.linkbtn`：无底色，12.5px / 620，金色（[danger] 时红色）；手机规则下最小 44dp 见方，禁用时整体 55% 不透明。
 * [fillWidth] 时整行可点、文字居中；否则按内容宽、文字按 [textAlign] 排。
 * [dim] 为 false 时禁用也保持原色（成员页自己的名字在设计稿里没有禁用样式）。
 */
@Composable
internal fun LinkButton(label: String, onClick: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true,
                        danger: Boolean = false, fillWidth: Boolean = false, textAlign: TextAlign = TextAlign.Center,
                        dim: Boolean = true) {
    val color = if (danger) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.primary
    Row(modifier.then(if (fillWidth) Modifier.fillMaxWidth() else Modifier)
        .defaultMinSize(minWidth = 44.dp, minHeight = 44.dp)
        .graphicsLayer { alpha = if (enabled || !dim) 1f else 0.55f }
        .clip(RoundedCornerShape(9.dp))
        .clickable(enabled = enabled, role = Role.Button, onClick = onClick),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = if (textAlign == TextAlign.Start) Arrangement.Start else Arrangement.Center) {
        Text(label, modifier = if (fillWidth) Modifier.fillMaxWidth() else Modifier, fontSize = 12.5.sp, lineHeight = 20.sp,
            fontWeight = FontWeight(620), letterSpacing = 0.sp, color = color, textAlign = textAlign, maxLines = 1,
            overflow = TextOverflow.Ellipsis)
    }
}

/** 详情页导航栏向外扩 6dp 抵消宿主左右各 16dp 内边距：导航占满 10..350，标题列 191dp、中心 171.5；上报给宿主的宽度仍是 328dp。 */
private fun Modifier.navBleed(): Modifier = layout { measurable, constraints ->
    val extra = if (constraints.maxWidth != Constraints.Infinity) 12.dp.roundToPx() else 0
    val placeable = if (extra == 0) measurable.measure(constraints) else
        measurable.measure(constraints.copy(minWidth = constraints.maxWidth + extra, maxWidth = constraints.maxWidth + extra))
    layout((placeable.width - extra).coerceAtLeast(0), placeable.height) { placeable.place(-extra / 2, 0) }
}

/** 设计稿 `.banner`：上下 9dp / 左右 10dp、间隔 9dp；标题 13px / 700（行高 1.6），说明 11px / 1.4，「只读」徽标 10.5px / 720。 */
@Composable
private fun LockNote(todo: Todo, reading: Boolean = false) {
    todo.lock?.let { lock ->
        if (lock.mine) Note("你正在编辑 · 保存或取消后解锁")
        else Row(Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.primaryContainer, RoundedCornerShape(10.dp))
            .padding(horizontal = 10.dp, vertical = 9.dp), verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(9.dp)) {
            Icon(painterResource(R.drawable.ic_lock), null, Modifier.size(18.dp), MaterialTheme.colorScheme.primary)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(1.dp)) {
                Text(lock.name + "正在编辑", color = MaterialTheme.colorScheme.primary, fontWeight = FontWeight(700),
                    fontSize = 13.sp, lineHeight = 20.8.sp, letterSpacing = 0.sp, maxLines = 2, overflow = TextOverflow.Ellipsis)
                var laidOut by remember { mutableIntStateOf(0) }
                Text(if (reading) "当前只读，锁释放后可编辑" else "保存或取消后，你可以修改事项",
                    Modifier.exactLineHeight(laidOut, 15.4.sp), color = MaterialTheme.colorScheme.primary, fontSize = 11.sp,
                    lineHeight = 15.4.sp, letterSpacing = 0.sp, onTextLayout = { laidOut = it.lineCount })
            }
            Text("只读", Modifier.align(Alignment.Top).background(MaterialTheme.colorScheme.surface, RoundedCornerShape(6.dp)).padding(horizontal = 6.dp, vertical = 2.dp),
                fontSize = 10.5.sp, lineHeight = 16.8.sp, fontWeight = FontWeight(720), letterSpacing = 0.sp,
                color = MaterialTheme.colorScheme.primary)
        }
    }
}

@Composable
private fun Detail(model: TodoListViewModel, todo: Todo) {
    var members by rememberSaveable(todo.id) { mutableStateOf(model.openMembersOnDetail) }
    var deletingTodo by rememberSaveable(todo.id) { mutableStateOf(false) }
    var deletingItem by rememberSaveable(todo.id) { mutableStateOf<String?>(null) }
    var actions by remember { mutableStateOf(false) }
    var rebuilding by rememberSaveable(todo.id) { mutableStateOf(false) }
    val colors = MaterialTheme.colorScheme
    if (members) {
        val close = { members = false; model.dismissMembers(); model.clearInvitation() }
        BackHandler(onBack = close)
        Members(model, todo, close)
        return
    }
    // 设计稿 `.nav`：左 62dp / 中 1fr / 右 62dp 三列，最小高 46dp；导航栏占满 10..350。
    Row(Modifier.fillMaxWidth().navBleed().heightIn(min = 46.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.widthIn(min = 62.dp), contentAlignment = Alignment.CenterStart) {
            NavTextButton("面板", model::board, enabled = !model.busy, icon = R.drawable.ic_chevron_left)
        }
        Spacer(Modifier.width(4.dp))
        Text(todo.title, Modifier.weight(1f), textAlign = TextAlign.Center, fontSize = 14.sp, lineHeight = 22.4.sp,
            fontWeight = FontWeight(660), letterSpacing = 0.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Spacer(Modifier.width(4.dp))
        Box(Modifier.widthIn(min = 62.dp), contentAlignment = Alignment.CenterEnd) {
            NavTextButton("成员 · " + todo.members.size, { members = true }, icon = R.drawable.ic_members)
        }
    }
    if (todo.archivedByMe) {
        Row(Modifier.fillMaxWidth().background(colors.surfaceContainerLow, RoundedCornerShape(10.dp))
            .padding(horizontal = 10.dp, vertical = 9.dp), verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(9.dp)) {
            Icon(painterResource(R.drawable.ic_archive), null, Modifier.size(18.dp), colors.onSurfaceVariant)
            Column(Modifier.weight(1f)) {
                Text("已归档", fontSize = 13.sp, lineHeight = 20.8.sp, fontWeight = FontWeight.Bold, letterSpacing = 0.sp,
                    color = colors.onSurfaceVariant)
                var laidOut by remember { mutableIntStateOf(0) }
                Text("取消归档后会重新出现在面板", Modifier.exactLineHeight(laidOut, 15.4.sp), fontSize = 11.sp,
                    lineHeight = 15.4.sp, letterSpacing = 0.sp, color = colors.onSurfaceVariant,
                    onTextLayout = { laidOut = it.lineCount })
            }
            LinkButton("取消归档", { model.setArchived(todo) }, enabled = !model.busy)
        }
    }
    if (rebuilding) GuidancePage("建错地方了？", { rebuilding = false }) {
        SheetGroup(todo.title, bordered = false) {
            Notice("请在正确位置手动新建空清单，原件、成员和历史保留在原处。")
            ExactSize {
                Button({ rebuilding = false; model.board(); model.openCreate() }, Modifier.fillMaxWidth().height(44.dp),
                    shape = RoundedCornerShape(13.dp), enabled = !model.busy, colors = actionColors(),
                    contentPadding = PaddingValues(10.dp)) {
                    Text("手动新建空清单", fontSize = 14.sp, lineHeight = 22.4.sp, fontWeight = FontWeight(680), letterSpacing = 0.sp)
                }
            }
            SheetHint("删除原件对所有成员生效，无法收回别人已看过的内容。")
            if (model.canDelete(todo.ownerId) && !todo.blocked && todo.titleVersion != null) {
                ExactSize {
                    FilledTonalButton({ rebuilding = false; deletingTodo = true }, Modifier.fillMaxWidth().height(44.dp),
                        shape = RoundedCornerShape(12.dp), enabled = !model.busy && !model.offline,
                        colors = secondaryActionColors(), contentPadding = PaddingValues(10.dp)) {
                        Text("另行删除原件", fontSize = 13.5.sp, lineHeight = 20.sp, fontWeight = FontWeight(650),
                            letterSpacing = 0.sp, color = colors.error)
                    }
                }
            } else SheetHint("当前不能删除原件。")
        }
    }
    Column(Modifier.fillMaxSize()) {
        LazyColumn(Modifier.weight(1f)) {
            // 设计稿里 `.detail-head` 整体在 `.scroll` 里：头部随列表一起滚走，导航栏和底栏不动。
            item {
                Column(Modifier.fillMaxWidth().padding(top = 2.dp, bottom = if (todo.items.isEmpty()) 9.dp else 17.dp),
                    verticalArrangement = Arrangement.spacedBy(9.dp)) {
                    Hint(if (todo.shared) "单独共享" else "个人")
                    if (todo.shared) Text(todo.members.joinToString("、") { if (it.id == model.snapshot?.user?.id) "我" else it.displayName },
                        Modifier.padding(top = 3.dp), fontSize = 11.5.sp, lineHeight = 18.4.sp, letterSpacing = 0.sp,
                        color = colors.onSurfaceVariant)
                    CreationTime(todo.createdAt)
                    Box {
                        // 设计稿 `.detail-head .h1` 行高 23px（20px × 1.15），小于字体自然行高，用 exactLineHeight 还原。
                        var titleLines by remember(todo.title) { mutableIntStateOf(0) }
                        Row(Modifier.fillMaxWidth().heightIn(min = 44.dp).combinedClickable(
                            enabled = todo.titleVersion != null && !model.busy, onClickLabel = "编辑标题",
                            onLongClickLabel = "更多操作", onLongClick = { actions = true },
                            onClick = { if (!todo.blocked && !model.offline) model.editTitle() }),
                            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Text(todo.title, Modifier.weight(1f, fill = false).exactLineHeight(titleLines, 23.sp),
                                fontSize = 20.sp, lineHeight = 23.sp, letterSpacing = (-0.6).sp, fontWeight = FontWeight.Bold,
                                maxLines = 2, overflow = TextOverflow.Ellipsis, onTextLayout = { titleLines = it.lineCount })
                            if (todo.titleVersion != null) Icon(painterResource(if (todo.blocked) R.drawable.ic_lock else R.drawable.ic_chevron_right),
                                null, Modifier.size(16.dp), colors.onSurfaceVariant)
                        }
                        if (todo.titleVersion != null) {
                            DropdownMenu(actions, { actions = false }) {
                                DropdownMenuItem(text = { Text("编辑标题") }, enabled = !model.busy && !model.offline && !todo.blocked,
                                    onClick = { actions = false; model.editTitle() })
                                if (model.canDelete(todo.ownerId)) DropdownMenuItem(text = { Text("删除 Todo") },
                                    enabled = !todo.blocked && !model.busy && !model.offline, onClick = { actions = false; deletingTodo = true })
                            }
                        }
                    }
                    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(9.dp)) {
                        Text(if (todo.items.isEmpty()) "暂无事项" else "已完成 " + progress(todo), fontSize = 12.5.sp,
                            lineHeight = 20.sp, letterSpacing = 0.sp, color = colors.onSurfaceVariant)
                        if (todo.items.isNotEmpty()) {
                            // 设计稿 `.track`：5dp 高的整条圆角轨道，填充是同高的一段圆角色块直接盖在轨道上（两者之间没有空隙）。
                            // Material3 的 LinearProgressIndicator 在填充和轨道之间留了 4dp 的空隙，所以这里自己画。
                            val fraction by animateFloatAsState(todo.completed.toFloat() / todo.items.size, label = "进度")
                            val fill = colors.secondary
                            val track = colors.outlineVariant
                            Box(Modifier.weight(1f).height(5.dp).drawBehind {
                                val h = size.height
                                val y = h / 2
                                drawLine(track, Offset(h / 2, y), Offset(size.width - h / 2, y), h, StrokeCap.Round)
                                val end = (size.width * fraction - h / 2).coerceAtLeast(h / 2)
                                if (end > h / 2) drawLine(fill, Offset(h / 2, y), Offset(end, y), h, StrokeCap.Round)
                            })
                        }
                    }
                    LockNote(todo)
                }
            }
            if (todo.items.isEmpty()) item {
                Text("暂无事项", Modifier.fillMaxWidth().padding(top = 36.dp, bottom = 12.dp), textAlign = TextAlign.Center,
                    fontSize = 15.sp, lineHeight = 24.sp, fontWeight = FontWeight.Bold, letterSpacing = 0.sp, color = colors.onSurface)
            }
            items(todo.displayItems, key = { it.id }) { item ->
                Column(Modifier.animateItem(placementSpec = tween(200))) {
                    SwipeDelete(model.canDelete(item.creatorId) && !todo.blocked && !model.busy && !model.offline,
                        { deletingItem = item.id }) {
                        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                            ItemCheck(model, todo, item, hit = 44.dp, visual = 19.dp)
                            Column(Modifier.weight(1f).heightIn(min = 44.dp).clickable(enabled = !model.busy) { model.open(item) }
                                .padding(vertical = 6.dp), verticalArrangement = Arrangement.spacedBy(2.dp, Alignment.CenterVertically)) {
                                // 设计稿 `.item-text strong`：14.5px / 660 / 1.3，不带额外字距。
                                ItemLabel(item, 14.5f, lines = 2, Modifier.fillMaxWidth(), FontWeight(660),
                                    spacing = 0.sp, leading = 18.85.sp)
                                item.text.lineSequence().drop(1).firstOrNull()?.let {
                                    Text(it, fontSize = 12.5.sp, lineHeight = 19.4.sp, letterSpacing = 0.sp, maxLines = 1,
                                        overflow = TextOverflow.Ellipsis, color = colors.onSurfaceVariant)
                                }
                            }
                            // 标题列与箭头之间留 6dp：标题列宽 = 屏宽 − 96dp，正文从 60dp 起。
                            Spacer(Modifier.width(6.dp))
                            Icon(painterResource(if (todo.blocked) R.drawable.ic_lock else R.drawable.ic_chevron_right), null, Modifier.size(14.dp), colors.onSurfaceVariant)
                        }
                    }
                    ItemHistory(model, item)
                    HorizontalDivider(color = colors.outlineVariant)
                }
            }
            item {
                // 链接文字在 20dp 行高里的基线比浏览器低 0.5–1dp，端上字体的「？」点也比参考图大（2dp 对 1dp）。
                // 只读页的内容正好排到底栏上边线，问号的点整颗落到边线下面；链接整体上移 1.25dp，
                // 点的上半 1dp 露在边线上方，和参考图同一位置。其余页面链接不贴底栏，上间距仍是 7.75dp。
                val linkTop = if (todo.blocked) 6.5.dp else 7.75.dp
                Column(Modifier.fillMaxWidth().padding(top = linkTop, bottom = 12.dp), verticalArrangement = Arrangement.spacedBy(9.dp)) {
                    LinkButton("建错地方了？", { rebuilding = true }, fillWidth = true)
                    if (model.canDelete(todo.ownerId) && !todo.blocked && todo.titleVersion != null) {
                        LinkButton("删除整张清单", { deletingTodo = true }, danger = true,
                            enabled = !model.busy && !model.offline, fillWidth = true)
                    }
                }
            }
        }
        // 设计稿 `.detail-foot`：整屏宽的 1dp 顶边 + 8dp 上内边距，ghost 按钮圆角 12、13.5px / 650。
        HorizontalDivider(Modifier.bleedHorizontally(), color = colors.outlineVariant)
        ExactSize {
            Button(model::add, Modifier.fillMaxWidth().padding(top = 8.dp).heightIn(min = 44.dp),
                shape = RoundedCornerShape(12.dp), colors = ButtonDefaults.buttonColors(
                    containerColor = colors.surfaceContainerLow, contentColor = colors.onSurface),
                enabled = !model.busy, contentPadding = PaddingValues(10.dp)) {
                Icon(painterResource(R.drawable.ic_plus), null, Modifier.size(18.dp))
                Spacer(Modifier.width(5.dp))
                Text(if (todo.blocked) "写一条草稿" else "添加事项", fontSize = 13.5.sp, lineHeight = 21.6.sp,
                    fontWeight = FontWeight(650), letterSpacing = 0.sp)
            }
        }
    }
    val item = todo.items.find { it.id == deletingItem }
    if (deletingTodo || item != null) {
        val dismiss = { deletingTodo = false; deletingItem = null }
        // 事项用完整正文（标题 + 备注），换行折叠成空格，和设计稿一致。
        DeleteSheet(if (deletingTodo) todo.title else item?.text?.replace(Regex("\\s+"), " ")?.trim().orEmpty(), !deletingTodo,
            !model.busy && !todo.blocked && !model.offline, dismiss) {
            if (deletingTodo || item != null) model.delete(todo, if (deletingTodo) null else item)
            dismiss()
        }
    }
}

internal fun recordTime(at: Long, zone: ZoneId = ZoneId.systemDefault(), today: LocalDate = LocalDate.now(zone)): String {
    val local = Instant.ofEpochMilli(at).atZone(zone)
    val pattern = when {
        local.toLocalDate() == today -> "'今天' HH:mm"
        local.year == today.year -> "MM-dd HH:mm"
        else -> "yyyy-MM-dd HH:mm"
    }
    return local.format(DateTimeFormatter.ofPattern(pattern))
}

@Composable
private fun ItemHistory(model: TodoListViewModel, item: TodoItem) {
    val latest = item.lastRecord ?: return
    val history = model.histories[item.id]
    val colors = MaterialTheme.colorScheme
    // 设计稿 `.history`：2px 竖线 + 8px 左内边距；Compose 的 drawBehind 不占布局，内边距按 10dp 还原（头像落在 x=70）。
    // 设计稿 `.record + .record { margin-top: 6px }`：只有相邻两条记录之间有 6dp，链接按钮紧跟最后一条记录。
    Column(Modifier.fillMaxWidth().padding(start = 44.dp, bottom = 10.dp)
        .drawBehind { drawRect(colors.outlineVariant, size = Size(2.dp.toPx(), size.height)) }
        .padding(start = 10.dp)) {
        val rows = history?.rows.orEmpty().ifEmpty { listOf(latest) }
        rows.forEachIndexed { index, record ->
            val actor = record.actorName + if (model.snapshot?.user?.id == record.actorId) "（我）" else ""
            Row(Modifier.then(if (index > 0) Modifier.padding(top = 6.dp) else Modifier)
                .semantics(mergeDescendants = true) {},
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                MemberAvatar(model, Member(record.actorId, record.actorName), 16.dp)
                Text(buildAnnotatedString {
                    append("$actor ")
                    // 设计稿 `<b class="checked">`：动作词一律加粗，「勾选」再取绿色。
                    withStyle(SpanStyle(color = if (record.action == "check") colors.secondary else colors.onSurfaceVariant,
                        fontWeight = FontWeight.Bold)) {
                        append(record.actionLabel)
                    }
                }, Modifier.weight(1f), fontSize = 12.sp, lineHeight = 19.2.sp, letterSpacing = 0.sp,
                    color = colors.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
                // 设计稿 `.record time{margin-left:auto}`：时间靠记录行右边缘（x=344）。
                Text(recordTime(record.at), textAlign = TextAlign.End, fontSize = 11.sp,
                    lineHeight = 17.6.sp, letterSpacing = 0.sp, color = colors.onSurfaceVariant, maxLines = 1)
            }
        }
        if (item.recordCount > 1) {
            LinkButton(when {
                history == null -> "还有 " + (item.recordCount - 1) + " 条 · 展开"
                history.loading -> "加载中…"
                history.failed -> "加载失败 · 重试"
                else -> "收起"
            }, { model.toggleHistory(item) }, enabled = history?.loading != true, textAlign = TextAlign.Start)
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Members(model: TodoListViewModel, todo: Todo, close: () -> Unit) {
    val owner = model.snapshot?.user?.id == todo.ownerId
    var remove by remember { mutableStateOf<Pair<String,String>?>(null) }
    val context = LocalContext.current
    val full = todo.members.size >= 50
    var username by rememberSaveable(todo.id) { mutableStateOf("") }
    var missingName by rememberSaveable(todo.id) { mutableStateOf(false) }
    // 设计稿 `.actions` 的快捷按钮：静默读取最近协作人，读取失败时只是没有快捷按钮。
    LaunchedEffect(todo.id) { model.loadRecentCollaboratorsQuietly() }
    Box(Modifier.fillMaxWidth().heightIn(min = 46.dp), contentAlignment = Alignment.Center) {
        Text("清单成员", Modifier.padding(horizontal = 60.dp), textAlign = TextAlign.Center, fontSize = 14.sp,
            lineHeight = 22.4.sp, fontWeight = FontWeight(660), letterSpacing = 0.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
        NavTextButton("完成", close, Modifier.align(Alignment.CenterEnd).offset(x = 6.dp))
    }
    Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(bottom = 12.dp)) {
        Notice(if (todo.shared) "只共享这张清单。关系和其他清单不受影响。" else IRREVERSIBLE)
        Group("成员") {
            todo.members.forEach { person ->
                // 设计稿 `.member`：间距 9dp；名字是占满剩余宽度的 `.linkbtn.member-profile-link`，角色 11.5px 弱化色。
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(9.dp)) {
                    MemberAvatar(model, person, 26.dp)
                    val self = person.id == model.snapshot?.user?.id
                    LinkButton(person.displayName, {
                        close()
                        model.openMemberProfile(person.id)
                    }, Modifier.weight(1f), enabled = !self && !model.busy, textAlign = TextAlign.Start, dim = false)
                    Text(if (person.id == todo.ownerId) "创建者" else "成员", fontSize = 11.5.sp, lineHeight = 18.4.sp,
                        letterSpacing = 0.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    if (owner && person.id != todo.ownerId) {
                        LinkButton("移除", { remove = person.id to person.name }, danger = true)
                    }
                }
            }
            if (full) Text("成员已满", color = MaterialTheme.colorScheme.error)
        }
        if (owner) {
            // 设计稿里该分组是 form 元素，`:first-of-type` 命中后没有上边线。
            Group("定向邀请", bordered = false) {
                FormField("用户名", username, { username = it; missingName = false }, enabled = !model.busy && !full)
                if (missingName) Text("请填写用户名", color = MaterialTheme.colorScheme.error)
                // 设计稿 `.actions`：最近协作人快捷填入用户名（不含已是成员的人和自己）；
                // 为空时输入框和「发送邀请」之间仍留 8 + 8dp。
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    model.recentCollaborators.orEmpty().filter { person ->
                        person.id != model.snapshot?.user?.id && todo.members.none { it.id == person.id }
                    }.forEach { person ->
                        MiniButton(person.displayName, { username = person.displayName; missingName = false },
                            enabled = !model.busy && !full)
                    }
                }
                MiniButton("发送邀请", {
                    missingName = username.isBlank()
                    if (!missingName) model.sendInvite(username, byUsername = true) { username = "" }
                }, Modifier.fillMaxWidth(), enabled = !model.busy && !full)
            }
        }
        InviteStatus.entries.forEach { status ->
            val invites = todo.invites.filter { it.status == status }
            if (invites.isNotEmpty()) {
                Group(when (status) {
                    InviteStatus.PENDING -> "待接受"
                    InviteStatus.DECLINED -> "已拒绝"
                    InviteStatus.EXPIRED -> "已过期"
                }) {
                    invites.forEach { invite ->
                        // 设计稿 `.member` + `.grow`：头像 26dp、名字 14px 省略、右侧是 linkbtn。
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(9.dp)) {
                            MemberAvatar(model, invite.invitee, 26.dp)
                            Text(invite.invitee.displayName, Modifier.weight(1f), fontSize = 14.sp, lineHeight = 22.4.sp,
                                letterSpacing = 0.sp, color = MaterialTheme.colorScheme.onSurface, maxLines = 1,
                                overflow = TextOverflow.Ellipsis)
                            if (status != InviteStatus.DECLINED) {
                                LinkButton("撤回", { model.withdrawInvite(invite.id) }, enabled = !model.busy, danger = true)
                            }
                            if (owner && status != InviteStatus.PENDING) {
                                LinkButton("再次邀请", { model.sendInvite(invite.invitee.id) }, enabled = !model.busy && !full)
                            }
                        }
                    }
                }
            }
        }
        if (owner) {
            Group("链接邀请") {
                if (model.invitation.isNotBlank()) {
                    // 设计稿 `.qr-wrap`：168dp 白卡二维码、10.5px 说明、17px / 720 邀请码，上下 6 / 2dp、间隔 6dp。
                    Column(Modifier.fillMaxWidth().padding(top = 6.dp, bottom = 2.dp), horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        InviteQrImage(model.invitation)
                        Text("邀请二维码示意图", fontSize = 10.5.sp, lineHeight = 16.8.sp, letterSpacing = 0.sp,
                            color = MaterialTheme.colorScheme.onSurfaceVariant)
                        Text(model.invitation, fontSize = 17.sp, lineHeight = 27.2.sp, fontWeight = FontWeight(720),
                            letterSpacing = 0.08.em, color = MaterialTheme.colorScheme.onSurface, textAlign = TextAlign.Center)
                    }
                    if (model.message.isNotEmpty()) Note(model.message)
                    // 设计稿 `.share-row`：分享在左、复制在右，两等宽列、间隔 8dp。
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        MiniButton("分享邀请码", {
                            context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain")
                                .putExtra(Intent.EXTRA_TEXT, model.invitation), "分享邀请码"))
                        }, Modifier.weight(1f), icon = R.drawable.ic_share)
                        MiniButton("复制邀请码", {
                            context.getSystemService(android.content.ClipboardManager::class.java)
                                .setPrimaryClip(android.content.ClipData.newPlainText("邀请码", model.invitation))
                        }, Modifier.weight(1f), icon = R.drawable.ic_copy)
                    }
                }
                Hint("邀请码可使用一次，24 小时内有效。对方在「用邀请码加入」中手输或扫码，核对后点「仅加入这张清单」。")
                LinkButton(if (model.invitation.isEmpty()) "生成邀请码" else "生成新的邀请码", { model.invite() },
                    Modifier.fillMaxWidth(), enabled = !model.busy && !full, fillWidth = true)
            }
        }
    }
    remove?.let { (id,name) -> AlertDialog(onDismissRequest = { remove = null }, title = { Text("移除" + name + "？") },
        confirmButton = { TextButton({ remove = null; model.remove(id) }) { Text("移除") } },
        dismissButton = { TextButton({ remove = null }) { Text("取消") } }) }
}

@Composable
private fun Editor(model: TodoListViewModel, back: () -> Unit) {
    val draft = model.editor ?: return
    val focus = remember { FocusRequester() }
    val needsLease = draft.itemId != null && draft.lease.isBlank() && !draft.pending
    val compare = model.compareWith
    var revising by rememberSaveable(draft.todoId, draft.itemId, compare?.version) { mutableStateOf(false) }
    if (compare != null && !revising && !needsLease) {
        BackHandler { revising = true }
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            TextButton({ revising = true }) { Text("返回编辑") }
            Heading(if (draft.isTitle) "标题冲突" else "正文冲突")
            Note((if (draft.isTitle) "最新标题\n" else "最新正文\n") + compare.text)
            Note("本地草稿\n" + draft.text)
            TextButton({ model.closeEditor(false) }, enabled = !model.busy) { Text("保留最新版") }
            Button({ model.compareConfirmed(); model.save() }, enabled = !model.busy && draft.text.isNotBlank()) { Text("保存我的草稿") }
        }
        return
    }
    val canWrite = !needsLease && !draft.pending
    val colors = MaterialTheme.colorScheme
    // 设计稿 `.nav`：左右各 62dp 的文字按钮，标题 14px / 660 在中间一栏居中（中心 x=180）。
    Box(Modifier.fillMaxWidth().heightIn(min = 46.dp), contentAlignment = Alignment.Center) {
        NavTextButton("取消", back, Modifier.align(Alignment.CenterStart).offset(x = (-6).dp), enabled = !model.busy)
        Text(when {
            draft.isTitle -> "编辑标题"
            draft.itemId == null -> "添加事项"
            else -> "编辑事项"
        }, fontSize = 14.sp, lineHeight = 22.4.sp, fontWeight = FontWeight(660), letterSpacing = 0.sp, maxLines = 1)
        NavTextButton(if (draft.pending) "重试" else "完成", { if (compare != null) revising = false else model.save() },
            Modifier.align(Alignment.CenterEnd).offset(x = 6.dp),
            enabled = !model.busy && !needsLease && draft.text.isNotBlank())
    }
    // 设计稿 `.context`：上下 9dp、底部 1px 边线（画在 padding 之外，占 1dp 高度）；`.tag` 是 10.5px / 720 的金色徽标。
    Row(Modifier.fillMaxWidth().drawBehind {
        drawRect(colors.outlineVariant, topLeft = Offset(0f, size.height - 1.dp.toPx()), size = Size(size.width, 1.dp.toPx()))
    }.padding(top = 9.dp, bottom = 10.dp), verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween) {
        Row(Modifier.weight(1f), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
            Icon(painterResource(R.drawable.ic_checklist), null, Modifier.size(14.dp), colors.onSurfaceVariant)
            Text(model.todo?.title.orEmpty(), fontSize = 12.sp, lineHeight = 19.2.sp, letterSpacing = 0.sp,
                color = colors.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        Text(when {
            draft.lease.isNotBlank() -> "已锁定 Todo"
            draft.itemId == null && model.todo?.blocked != true && !draft.pending -> "新增事项"
            else -> "本地草稿"
        }, Modifier.background(colors.primaryContainer, RoundedCornerShape(6.dp)).padding(horizontal = 6.dp, vertical = 2.dp),
            fontSize = 10.5.sp, lineHeight = 16.8.sp, fontWeight = FontWeight(720), letterSpacing = 0.sp,
            color = colors.primary, maxLines = 1)
    }
    if (draft.pending) Note("正在确认上次保存结果。重试会核对同一条记录。")
    if (needsLease) {
        Note("草稿已保留，需要重新获得编辑权。")
        TextButton(model::recover, enabled = !model.busy && model.todo?.blocked != true) { Text("重新获取编辑权") }
    }
    if (draft.text.isNotBlank() && draft.itemId == null && model.todo?.blocked == true) Note("其他成员正在编辑，可先写草稿，解锁后再保存。")
    if (draft.isTitle) {
        // 设计稿 editorView 标题模式：`.field` + `.input`，只读时没有禁用样式。
        FormField("Todo 标题", draft.text, { if (it.codePointCount(0, it.length) <= 120) model.type(it) },
            readOnly = !canWrite || model.busy, focusRequester = focus)
    } else Box(Modifier.fillMaxSize().padding(top = 14.dp, bottom = 6.dp)) {
        // 设计稿 `.writing`：16.5px / 1.6，占位符用弱化色。
        if (draft.text.isEmpty()) Text("写下你要做的事…", fontSize = 16.5.sp, lineHeight = 26.4.sp, letterSpacing = 0.sp,
            color = colors.onSurfaceVariant)
        BasicTextField(draft.text, model::type, Modifier.fillMaxSize().focusRequester(focus).semantics { contentDescription = "事项正文" },
            readOnly = !canWrite || model.busy,
            textStyle = MaterialTheme.typography.bodyLarge.copy(fontSize = 16.5.sp, lineHeight = 26.4.sp, letterSpacing = 0.sp,
                color = colors.onSurface),
            cursorBrush = SolidColor(colors.primary))
    }
    LaunchedEffect(draft.todoId, draft.itemId) { if (canWrite) focus.requestFocus() }
}

@Composable
private fun JoinScreen(model: TodoListViewModel, close: () -> Unit) {
    val preview = model.joinPreview
    val focusManager = LocalFocusManager.current
    BackHandler(enabled = !model.busy) { if (preview != null) model.leaveJoinPreview() else close() }
    if (preview != null) {
        Column(Modifier.fillMaxSize()) {
            InviteNav("确认邀请", !model.busy) { model.leaveJoinPreview() }
            InviteConfirm(preview.title, preview.inviter.displayName, preview.expiresAt, !model.busy,
                decline = { model.declineJoinPreview() }, accept = { model.confirmJoin() })
        }
        return
    }
    val colors = MaterialTheme.colorScheme
    val rim = if (isSystemInDarkTheme()) Color(0xff504a3e) else Color(0xffdcd5c6)
    Column(Modifier.fillMaxSize()) {
        Box(Modifier.fillMaxWidth().heightIn(min = 46.dp), contentAlignment = Alignment.Center) {
            NavTextButton("取消", close, Modifier.align(Alignment.CenterStart).offset(x = (-6).dp), enabled = !model.busy)
            // 设计稿的标题栏是 62dp / 1fr / 64dp 三栏，标题在这三栏中间居中。
            Text("加入协作", Modifier.padding(start = 60.dp, end = 62.dp), textAlign = TextAlign.Center, fontSize = 14.sp,
                lineHeight = 22.4.sp, fontWeight = FontWeight(660), letterSpacing = 0.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
            // 设计稿点「查看邀请」后输入框不再聚焦（没有金色描边和光标），键盘也收起。
            NavTextButton("查看邀请", { focusManager.clearFocus(); model.previewJoin() }, Modifier.align(Alignment.CenterEnd).offset(x = 6.dp),
                enabled = !model.busy && model.joinCode.isNotBlank())
        }
        Column(Modifier.fillMaxWidth().weight(1f).verticalScroll(rememberScrollState())) {
            if (model.joinBanner.isNotEmpty()) Banner(model.joinBanner)
            // 设计稿里横幅是第一个 div，后面的分组不再命中 `:first-of-type`，上边线保留。
            Group("邀请码", bordered = model.joinBanner.isNotEmpty()) {
                JoinCodeField(model, rim)
                InviteScanButton(onCode = { model.editJoinCode(it) }, onUnavailable = { model.showJoinBanner(it) }) {
                    Hint("扫码识别成功后自动回填邀请码，点「查看邀请」核对范围，本人确认后才加入。相机不可用时仍可手动输入。")
                }
            }
            // Compose 的 border 画在元素边界内、不占尺寸，设计稿的 1px 边框 + 11px/13px 内边距要按 12dp/14dp 还原。
            Row(Modifier.fillMaxWidth().padding(top = 6.dp).background(colors.surfaceContainerLow, RoundedCornerShape(12.dp))
                .border(1.dp, colors.outlineVariant, RoundedCornerShape(12.dp)).padding(horizontal = 14.dp, vertical = 12.dp),
                horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Icon(painterResource(R.drawable.ic_info), null, Modifier.padding(top = 2.dp).size(16.dp), colors.primary)
                Text("已使用、已过期或不属于 TogetherKeep 的邀请码由服务端拒绝，并给出「邀请码无效或已过期」提示。",
                    fontSize = 12.5.sp, lineHeight = 20.sp, letterSpacing = 0.sp, color = colors.onSurfaceVariant)
            }
        }
    }
}

/** 设计稿 `.field` + `.input`：标签 12px / 680，输入框最小高 42dp，聚焦时 2dp 金色描边。 */
@Composable
private fun JoinCodeField(model: TodoListViewModel, rim: Color) {
    val colors = MaterialTheme.colorScheme
    var focused by remember { mutableStateOf(false) }
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text("输入收到的邀请码", fontSize = 12.sp, lineHeight = 19.2.sp, fontWeight = FontWeight(680), letterSpacing = 0.sp,
            color = colors.onSurfaceVariant)
        BasicTextField(model.joinCode, { model.editJoinCode(it.filterNot(Char::isWhitespace).uppercase()) },
            singleLine = true, textStyle = MaterialTheme.typography.bodyMedium.copy(fontSize = 14.5.sp, lineHeight = 23.2.sp,
                letterSpacing = 0.sp, color = colors.onSurface),
            cursorBrush = SolidColor(colors.primary),
            modifier = Modifier.fillMaxWidth().onFocusChanged { focused = it.isFocused }
                .semantics { contentDescription = "输入收到的邀请码" },
            decorationBox = { inner ->
                Box(Modifier.fillMaxWidth().heightIn(min = 42.dp).background(colors.background, RoundedCornerShape(10.dp))
                    .border(if (focused) 2.dp else 1.dp, if (focused) colors.primary else rim, RoundedCornerShape(10.dp))
                    .padding(horizontal = 12.dp, vertical = 8.dp), contentAlignment = Alignment.CenterStart) {
                    if (model.joinCode.isEmpty()) Text("例如 8A0C2D6E74F190B3", fontSize = 14.5.sp, lineHeight = 23.2.sp,
                        letterSpacing = 0.sp, color = Color(0xff757575))
                    inner()
                }
            })
    }
}
