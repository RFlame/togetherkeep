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
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.horizontalScroll
import androidx.compose.animation.BoundsTransform
import androidx.compose.animation.animateBounds
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.animateDpAsState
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
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.LookaheadScope
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import com.togetherkeep.android.R
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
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
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.togetherkeep.android.features.todos.domain.Todo
import com.togetherkeep.android.features.todos.domain.InviteStatus
import com.togetherkeep.android.features.todos.domain.TodoItem
import kotlinx.coroutines.delay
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
                        Text(model.notice, Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp),
                            style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSecondaryContainer)
                    }
                }
                if (model.page != Page.BOARD) MessageRow(model)
                when (model.page) {
                    Page.LOGIN -> Login(model)
                    Page.BOARD -> Board(model)
                    Page.DETAIL -> model.todo?.let { Detail(model, it) }
                    Page.READ -> model.todo?.let { todo ->
                        Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                            TextButton(back, Modifier.align(Alignment.CenterStart), contentPadding = PaddingValues(0.dp)) {
                                Icon(painterResource(R.drawable.ic_chevron_left), null, Modifier.size(16.dp))
                                Text("返回")
                            }
                            Text("事项详情", style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.Bold)
                        }
                        LockNote(todo, reading = true)
                        val item = todo.items.find { it.id == model.readItem }
                        if (item != null) {
                            Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(vertical = 14.dp),
                                verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                Text(item.text.substringBefore('\n'), style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                                if ('\n' in item.text) Text(item.text.substringAfter('\n'), style = MaterialTheme.typography.bodyLarge)
                            }
                            if (!todo.blocked && !model.offline) Button({ model.open(item) }, Modifier.fillMaxWidth(), enabled = !model.busy) { Text("编辑事项") }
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
    Column(Modifier.verticalScroll(rememberScrollState()).padding(top = 16.dp)) {
        Box(Modifier.heightIn(min = 51.dp), contentAlignment = Alignment.CenterStart) { Heading("相互记") }
        Row(Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.surfaceContainerLow, RoundedCornerShape(12.dp)).padding(3.dp),
            horizontalArrangement = Arrangement.spacedBy(2.dp)) {
            Segment("登录", !register, Modifier.weight(1f).height(44.dp), enabled = !model.busy) { register = false; model.dismissMessage() }
            Segment("注册", register, Modifier.weight(1f).height(44.dp), enabled = !model.busy) { register = true; model.dismissMessage() }
        }
        LoginSectionTitle("账户")
        FormField("用户名", name, { name = it }, auth = true)
        Spacer(Modifier.height(7.dp))
        FormField(if (register) "密码（至少 6 个字符）" else "密码", password, { password = it }, password = true, auth = true)
        Spacer(Modifier.height(3.dp))
        HorizontalDivider()
        LoginSectionTitle("同步服务")
        FormField("服务地址", url, { url = it }, auth = true)
        if (submitted && validation != null) Text(validation, Modifier.padding(top = 10.dp), color = MaterialTheme.colorScheme.error)
        // The input and Material button already contribute 1 dp and 2 dp of touch padding.
        Spacer(Modifier.height(9.dp))
        Button({
            submitted = true
            if (validation != null) return@Button
            if (Build.VERSION.SDK_INT >= 37 && localService(url) &&
                context.checkSelfPermission(Manifest.permission.ACCESS_LOCAL_NETWORK) != PackageManager.PERMISSION_GRANTED) {
                permission.launch(Manifest.permission.ACCESS_LOCAL_NETWORK)
            } else model.authenticate(url, name, password, register)
        }, Modifier.fillMaxWidth().heightIn(min = 44.dp), shape = RoundedCornerShape(10.dp),
            enabled = !model.busy) { Text(if (model.busy) "正在连接…" else if (register) "注册并进入面板" else "登录") }
    }
}

@Composable
private fun LoginSectionTitle(title: String) {
    Text(title, Modifier.padding(top = 12.dp, bottom = 8.dp).heightIn(min = 18.dp),
        style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
}

@Composable
internal fun FormField(label: String, value: String, change: (String) -> Unit,
                      password: Boolean = false, hint: String = "", enabled: Boolean = true,
                      auth: Boolean = false, onFocus: () -> Unit = {}) {
    Column(verticalArrangement = Arrangement.spacedBy(if (auth) 5.dp else 4.dp)) {
        Text(label, if (auth) Modifier.heightIn(min = 19.dp) else Modifier,
            style = MaterialTheme.typography.labelMedium,
            color = if (auth) MaterialTheme.colorScheme.onSurfaceVariant else LocalContentColor.current)
        BasicTextField(value, change, singleLine = true, enabled = enabled,
            visualTransformation = if (password) PasswordVisualTransformation() else androidx.compose.ui.text.input.VisualTransformation.None,
            textStyle = MaterialTheme.typography.bodyMedium.copy(color = MaterialTheme.colorScheme.onSurface),
            cursorBrush = SolidColor(MaterialTheme.colorScheme.primary),
            modifier = Modifier.fillMaxWidth().onFocusChanged { if (it.isFocused) onFocus() }.semantics { contentDescription = label },
            decorationBox = { inner ->
                // Inset only the visible border, keeping the full 44 dp input target.
                Box(Modifier.fillMaxWidth().heightIn(min = 44.dp).padding(vertical = if (auth) 1.dp else 0.dp)
                    .border(1.dp, MaterialTheme.colorScheme.outlineVariant, RoundedCornerShape(10.dp))
                    .padding(horizontal = 12.dp, vertical = 8.dp), contentAlignment = Alignment.CenterStart) {
                    if (value.isEmpty() && hint.isNotEmpty()) Text(hint, color = MaterialTheme.colorScheme.onSurfaceVariant,
                        style = MaterialTheme.typography.bodyMedium)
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

@Composable
private fun GuidancePage(title: String, close: () -> Unit, body: @Composable ColumnScope.() -> Unit) {
    androidx.compose.ui.window.Dialog(close, androidx.compose.ui.window.DialogProperties(usePlatformDefaultWidth = false)) {
        Surface(Modifier.fillMaxSize()) {
            Column(Modifier.fillMaxSize().safeDrawingPadding()) {
                Box(Modifier.fillMaxWidth().heightIn(min = 46.dp), contentAlignment = Alignment.Center) {
                    TextButton(close, Modifier.align(Alignment.CenterStart)) { Text("‹ 返回") }
                    Text(title, style = MaterialTheme.typography.titleMedium)
                }
                Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(14.dp), content = body)
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ActionSheet(title: String, close: () -> Unit, body: @Composable ColumnScope.() -> Unit) {
    ModalBottomSheet(onDismissRequest = close, dragHandle = null, containerColor = Color.Transparent) {
        Column(Modifier.fillMaxWidth().padding(16.dp).background(MaterialTheme.colorScheme.surface, RoundedCornerShape(16.dp))) {
            Text(title, Modifier.padding(16.dp), style = MaterialTheme.typography.titleSmall, maxLines = 3, overflow = TextOverflow.Ellipsis)
            body()
            PanelAction("取消", action = close)
        }
    }
}

@Composable
private fun DeleteSheet(title: String, item: Boolean, enabled: Boolean, close: () -> Unit, confirm: () -> Unit) {
    ActionSheet("永久删除「$title」？", close) {
        Text((if (item) "这条事项及其操作记录" else "整张清单、全部事项及操作记录") + "将对所有成员永久删除，归档中也会消失，无法恢复。",
            Modifier.padding(horizontal = 16.dp).padding(bottom = 12.dp), style = MaterialTheme.typography.bodyMedium)
        PanelAction("确认永久删除", R.drawable.ic_trash, danger = true, enabled = enabled, action = confirm)
    }
}

@Composable
private fun ScopeMembers(model: TodoListViewModel, todo: Todo) {
    if (todo.shared) Text(todo.members.joinToString("、") { if (it.id == model.snapshot?.user?.id) "我" else it.displayName },
        style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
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
    var dialog by rememberSaveable { mutableStateOf("") }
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
        InvitationsScreen(model, join = { dialog = "join" }) { dialog = ""; model.dismissMessage() }
        return
    }
    if (dialog == "join") {
        val close = { dialog = ""; model.dismissMessage() }
        BackHandler(enabled = !model.busy, onBack = close)
        JoinScreen(model, close)
        return
    }
    if (accountMenu) ActionSheet("账户与加入协作", { accountMenu = false }) {
        PanelAction("个人资料", R.drawable.ic_members, enabled = !model.busy) { accountMenu = false; model.openProfile() }
        PanelAction("用邀请码加入", R.drawable.ic_plus) { accountMenu = false; dialog = "join" }
        HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant)
        Row(Modifier.fillMaxWidth().padding(16.dp), verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Icon(painterResource(R.drawable.ic_info), null, Modifier.size(17.dp))
            Text("服务地址", fontSize = 15.sp)
            Text(model.service, Modifier.weight(1f), style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.End)
        }
        PanelAction("退出登录", R.drawable.ic_close, danger = true) { accountMenu = false; dialog = "logout" }
    }
    if (menu) ActionSheet("更多", { menu = false }) {
        PanelAction("协作邀请", R.drawable.ic_members) { menu = false; dialog = "invites" }
    }
    if (dialog == "early") GuidancePage("统一切换前", { dialog = "" }) {
        Text("当前版本", style = MaterialTheme.typography.titleMedium)
        Note("关系协作将在统一切换后开放。")
        Text("仍可按原规则使用个人与协作清单。旧邀请码仍按原期限有效，暂不更改分类或权限。", style = MaterialTheme.typography.bodyMedium)
        Text("提前安装的设备", Modifier.padding(top = 12.dp), style = MaterialTheme.typography.titleMedium)
        Text("请留意原安装渠道的切换时间。切换后旧页面上的确认失效，请联网核对后重新操作。", style = MaterialTheme.typography.bodyMedium)
    }
    val firstUse = model.snapshot?.todos?.isEmpty() == true && model.filter == Filter.ALL
    Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
        IconButton({ accountMenu = true }, Modifier.align(Alignment.CenterStart).semantics { contentDescription = "账户" }) {
            model.snapshot?.user?.let { MemberAvatar(model, it, 30.dp) }
        }
        Text("相互记", fontWeight = FontWeight.Bold)
        Row(Modifier.align(Alignment.CenterEnd)) {
            IconButton({ dialog = "early" }) {
                Icon(painterResource(R.drawable.ic_members), "建立关系", Modifier.size(18.dp), MaterialTheme.colorScheme.primary)
            }
            Box {
                IconButton({ menu = true }) {
                    Icon(painterResource(R.drawable.ic_more), "更多", Modifier.size(20.dp), tint = MaterialTheme.colorScheme.primary)
                }
                if (model.receivedInvites.isNotEmpty()) {
                    Badge(Modifier.align(Alignment.TopEnd).padding(top = 4.dp, end = 2.dp),
                        containerColor = MaterialTheme.colorScheme.primary, contentColor = MaterialTheme.colorScheme.onPrimary) {
                        Text(model.receivedInvites.size.toString())
                    }
                }
            }
        }
    }
    Row(Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.surfaceContainerLow, RoundedCornerShape(10.dp)).padding(3.dp)) {
        Filter.entries.forEach { choice ->
            if (choice == Filter.SHARED) Segment("关系", false, Modifier.weight(1f)) { dialog = "early" }
            val label = if (choice == Filter.SHARED) "单独共享" else choice.label
            Segment(label, model.filter == choice, Modifier.weight(if (choice == Filter.SHARED) 1.4f else 1f),
                enabled = !model.busy, spoken = "筛选 $label") { model.filter = choice }
        }
    }
    if (!firstUse) Row(Modifier.fillMaxWidth().padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        TextButton({ dialog = "early" }) { Text("＋ 建立关系") }
        Spacer(Modifier.weight(1f))
        Row(Modifier.background(MaterialTheme.colorScheme.surfaceContainerLow, RoundedCornerShape(10.dp))) {
            Segment("瀑布流", model.cards, icon = R.drawable.ic_grid) { model.switchView(true) }
            Segment("列表", !model.cards, icon = R.drawable.ic_list) { model.switchView(false) }
        }
    }
    model.receivedInvites.firstOrNull()?.takeUnless { it.id == hiddenInvite }?.let { first ->

        val count = model.receivedInvites.size
        Row(Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.primaryContainer, RoundedCornerShape(10.dp)),
            verticalAlignment = Alignment.CenterVertically) {
            TextButton({ dialog = "invites" }, Modifier.weight(1f)) {
                Icon(painterResource(R.drawable.ic_members), null, Modifier.size(16.dp))
                Spacer(Modifier.width(6.dp))
                Text("$count 份邀请待确认", Modifier.fillMaxWidth(), fontWeight = FontWeight.Bold)
            }
            IconButton({ hiddenInvite = first.id }, Modifier.semantics { contentDescription = "收起邀请提示" }) { Text("×", fontSize = 20.sp, color = MaterialTheme.colorScheme.primary) }
        }
    }

    val lists = model.snapshot?.todos.orEmpty()
        .filter(model.filter::includes)
        .sortedBy { it.isComplete }
    val groups = listOf(false, true).filter { shared ->
        !firstUse && lists.isNotEmpty() && (model.filter == Filter.ALL || lists.any { it.shared == shared })
    }.sortedBy { shared -> lists.none { it.shared == shared } }
    val span = androidx.compose.foundation.lazy.staggeredgrid.StaggeredGridItemSpan.FullLine
    Column(Modifier.fillMaxSize()) {
        BoxWithConstraints(Modifier.weight(1f)) {
            val columns = if (!model.cards) 1 else if (maxWidth >= 600.dp) 3 else 2
            LazyVerticalStaggeredGrid(columns = StaggeredGridCells.Fixed(columns), verticalItemSpacing = 8.dp,
                horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                if (firstUse) item(span = span) {
                    Column(Modifier.fillMaxWidth().padding(top = 48.dp, start = 16.dp, end = 16.dp),
                        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(14.dp)) {
                        Icon(painterResource(R.drawable.ic_checklist), null, Modifier.size(32.dp))
                        Text("先记一件自己的事", fontWeight = FontWeight.Bold)
                        Button({ startShared = false; model.openCreate() }, Modifier.fillMaxWidth().heightIn(min = 44.dp),
                            shape = RoundedCornerShape(10.dp), colors = actionColors()) { Text("新建个人清单") }
                        TextButton({ dialog = "early" }) { Text("建立关系") }
                    }
                } else if (lists.isEmpty()) item(span = span) {
                    Text(if (model.snapshot == null) "正在读取清单…" else if (model.filter == Filter.ARCHIVED) "暂无归档清单" else "暂无清单")
                }
                groups.forEach { shared ->
                    val entries = lists.filter { it.shared == shared }
                    item(span = span) {
                        Row(Modifier.fillMaxWidth().padding(top = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                            Icon(painterResource(if (shared) R.drawable.ic_members else R.drawable.ic_lock), null, Modifier.size(18.dp))
                            Column(Modifier.weight(1f).padding(horizontal = 10.dp)) {
                                Text(if (shared) "单独共享" else "个人", fontWeight = FontWeight.Bold)
                                Text(if (shared) "逐张邀请，接受后仅共享该张" else "仅自己可见", style = MaterialTheme.typography.bodySmall)
                            }
                            if (model.filter != Filter.ARCHIVED) IconButton({ startShared = shared; model.openCreate() },
                                Modifier.background(MaterialTheme.colorScheme.primaryContainer, RoundedCornerShape(12.dp))) {
                                Icon(painterResource(R.drawable.ic_plus), if (shared) "新建单独共享清单" else "新建个人清单", Modifier.size(18.dp))
                            }
                        }
                    }
                    if (entries.isEmpty()) item(span = span) { Text("暂无未归档清单", style = MaterialTheme.typography.bodySmall) }
                    items(entries, key = { it.id }) { todo ->
                        Box(Modifier.animateItem(placementSpec = tween(200))) {
                            if (model.cards) TodoCard(model, todo, { actionRequest = it }, { deletingId = it })
                            else ListRow(model, todo, { actionRequest = it }, { deletingId = it })
                        }
                    }
                }
            }
        }
        if (!firstUse) Button({ startShared = false; model.openCreate() }, Modifier.fillMaxWidth().padding(top = 8.dp).heightIn(min = 44.dp),
            enabled = !model.busy, shape = RoundedCornerShape(10.dp), colors = actionColors()) {
            Text("＋ 新建清单 · 默认个人")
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
    if (dialog == "logout") ActionSheet("退出登录？", { dialog = "" }) {
        Text("重新登录后可以继续查看你的清单。", Modifier.padding(16.dp))
        PanelAction("退出登录", R.drawable.ic_close, danger = true) { dialog = ""; model.signOut() }
    }
}

@Composable
internal fun Segment(label: String, active: Boolean, modifier: Modifier = Modifier, enabled: Boolean = true,
                    spoken: String? = null, icon: Int? = null, select: () -> Unit) {
    TextButton(select, enabled = enabled, colors = ButtonDefaults.textButtonColors(
        containerColor = if (active) MaterialTheme.colorScheme.surface else Color.Transparent,
        contentColor = if (active) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.onSurfaceVariant
    ), shape = RoundedCornerShape(10.dp), contentPadding = PaddingValues(horizontal = 6.dp),
        modifier = modifier.defaultMinSize(minWidth = 42.dp).semantics {
            selected = active
            role = Role.Tab
            // The 「归档」 filter and the 「归档」 panel action must not share a label.
            if (spoken != null) contentDescription = spoken
        }) {
        if (icon != null) {
            Icon(painterResource(icon), null, Modifier.size(15.dp))
            Spacer(Modifier.width(4.dp))
        }
        Text(label, fontSize = 13.sp, maxLines = 1)
    }
}


// Row padding, the 32dp icon and the two 8dp gaps come out of the row before the avatar stack.
private val ROW_CHROME = 72.dp
private fun progress(todo: Todo) = if (todo.items.isEmpty()) "暂无事项" else "" + todo.completed + "/" + todo.items.size

private fun boardProgress(todo: Todo): String =
    if (todo.isComplete) "已完成 · " + progress(todo) else progress(todo)

/** 详情页的创建时间：到分钟；缺失时显示「创建时间未知」。 */
@Composable
private fun CreationTime(createdAt: Long?) {
    val text = if (createdAt == null) "创建时间未知" else
        SimpleDateFormat("M月d日 HH:mm", Locale.CHINA).format(Date(createdAt))
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        Icon(painterResource(R.drawable.ic_clock), null, Modifier.size(12.dp), MaterialTheme.colorScheme.onSurfaceVariant)
        Text(text, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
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
            .border(if (highlighted) 2.dp else if (mine) 1.5.dp else 1.dp,
                if (highlighted || mine) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outlineVariant, shape)
            .padding(10.dp)) {
            Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                BoxWithConstraints(Modifier.fillMaxWidth()) {
                    val stackWidth = maxWidth - TITLE_RESERVE
                    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.Top,
                        horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        Text(todo.title, Modifier.weight(1f), fontWeight = FontWeight.Bold, fontSize = 16.sp,
                            lineHeight = 20.sp, maxLines = 2, overflow = TextOverflow.Ellipsis)
                        CollaboratorStack(model, todo, avatarSize = 18.dp, ring = MaterialTheme.colorScheme.surface,
                            available = stackWidth)
                    }
                }
                CreatorLine(model, todo)
                    ScopeMembers(model, todo)
                if (todo.blocked) {
                    Text("🔒 " + todo.lock!!.name + "正在编辑 · 只读", style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                Text("${todo.completed}/${todo.items.size}", Modifier.align(Alignment.End),
                    fontFamily = FontFamily.Monospace, fontWeight = FontWeight.SemiBold, fontSize = 12.sp,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            HorizontalDivider()
            if (todo.items.isEmpty()) Text("暂无事项", Modifier.padding(vertical = 8.dp), style = MaterialTheme.typography.bodySmall)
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
                            Column(Modifier.weight(1f)) {
                                ItemLabel(item, 15, lines = 2, Modifier.fillMaxWidth())
                                item.lastRecord?.let {
                                    Text((if (it.actorId == model.snapshot?.user?.id) "我" else it.actorName) + " " + it.actionLabel, fontSize = 12.sp, lineHeight = 15.sp,
                                        color = if (it.action == "check") MaterialTheme.colorScheme.secondary else MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                }
                            }
                        }
                    }
                }
            }
            if (todo.items.size > Todo.PREVIEW_LIMIT) {
                TextButton({ press.tap { if (!model.busy) model.show(todo.id) } }, enabled = !model.busy,
                    contentPadding = PaddingValues(2.dp), modifier = Modifier.height(34.dp)) {
                    Text("查看全部 " + todo.items.size + " 项", fontSize = 12.sp)
                }
            }
        }
    }

@Composable
private fun TodoTile(shared: Boolean) {
    Icon(painterResource(if (shared) R.drawable.ic_members else R.drawable.ic_checklist),
        contentDescription = if (shared) "协作清单" else "个人清单",
        modifier = Modifier.size(24.dp).background(
            if (shared) MaterialTheme.colorScheme.primaryContainer else MaterialTheme.colorScheme.surfaceContainerLow,
            RoundedCornerShape(6.dp)).padding(4.dp), tint = MaterialTheme.colorScheme.primary)
}

@Composable
private fun CircleCheck(done: Boolean, size: Dp = 19.dp) {
    val shade = if (done) MaterialTheme.colorScheme.secondary else MaterialTheme.colorScheme.outline
    Box(Modifier.size(size).border(1.dp, shade, CircleShape)
        .background(if (done) MaterialTheme.colorScheme.secondaryContainer else Color.Transparent, CircleShape), contentAlignment = Alignment.Center) {
        if (done) Text("✓", fontSize = with(LocalDensity.current) { (size * 0.63f).toSp() },
            lineHeight = with(LocalDensity.current) { (size * 0.74f).toSp() }, color = shade)
    }
}

@Composable
private fun ItemLabel(item: TodoItem, size: Int, lines: Int = 2, modifier: Modifier = Modifier,
                      weight: FontWeight? = null) = Text(item.title,
    modifier = modifier, fontSize = size.sp, lineHeight = (size + 4).sp, fontWeight = weight,
    maxLines = lines, overflow = TextOverflow.Ellipsis, textDecoration = if (item.done) TextDecoration.LineThrough else null,
    color = if (item.done) MaterialTheme.colorScheme.onSurfaceVariant else MaterialTheme.colorScheme.onSurface)

@Composable
private fun ItemCheck(model: TodoListViewModel, todo: Todo, item: TodoItem, press: BoardPressState? = null,
                      hit: Dp = 44.dp, visual: Dp = 19.dp) {
    // requiredSize keeps the hit area at its full size even inside a shorter row.
    Box(Modifier.requiredSize(hit).semantics { contentDescription = (if (item.done) "取消完成：" else "完成：") + item.title }
        .toggleable(item.done, enabled = !todo.blocked && !model.busy && !model.offline, role = Role.Checkbox,
            onValueChange = { press?.tap { model.check(todo, item) } ?: model.check(todo, item) }),
        contentAlignment = Alignment.Center) { CircleCheck(item.done, visual) }
}

/** A drag only reveals the action. Both tapping it and the accessibility action open the same confirmation. */
@Composable
internal fun SwipeDelete(enabled: Boolean, requestDelete: () -> Unit, content: @Composable (Boolean) -> Unit) {
    if (!enabled) { content(false); return }
    var revealed by remember { mutableStateOf(false) }
    var drag by remember { mutableFloatStateOf(0f) }
    val threshold = with(LocalDensity.current) { 28.dp.toPx() }
    val inset by animateDpAsState(if (revealed) 64.dp else 0.dp, tween(150), label = "删除操作")
    Box(Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).semantics {
        customActions = listOf(CustomAccessibilityAction("删除") { requestDelete(); true })
    }.draggable(rememberDraggableState { drag += it }, Orientation.Horizontal,
        onDragStarted = { drag = 0f }, onDragStopped = {
            if (drag < -threshold) revealed = true else if (drag > threshold) revealed = false
        })) {
        if (revealed) TextButton({ revealed = false; requestDelete() },
            Modifier.align(Alignment.CenterEnd).width(64.dp).background(MaterialTheme.colorScheme.error.copy(alpha = 0.10f))) {
            Text("删除", color = MaterialTheme.colorScheme.error)
        }
        Box(Modifier.fillMaxWidth().padding(end = inset)) { content(revealed) }
    }
}

@Composable
private fun ListRow(model: TodoListViewModel, todo: Todo, onRequest: (BoardActionRequest) -> Unit,
                    onDelete: (String) -> Unit) {
    TodoActions(model, todo, allowSwipe = true, onRequest = onRequest, onDelete = onDelete) { target, press, revealed ->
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
                if (mine && !revealed) drawRect(accent, size = Size(3.dp.toPx(), size.height))
            }.padding(12.dp), verticalAlignment = Alignment.CenterVertically) {
                if (!revealed) {
                    TodoTile(todo.shared)
                    Spacer(Modifier.width(8.dp))
                }
                Column(Modifier.weight(1f)) {
                    Text(todo.title, style = MaterialTheme.typography.titleMedium, maxLines = 2, overflow = TextOverflow.Ellipsis)
                    CreatorLine(model, todo)
                    ScopeMembers(model, todo)
                }
                Spacer(Modifier.width(8.dp))
                Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    CollaboratorStack(model, todo, avatarSize = 18.dp, ring = MaterialTheme.colorScheme.surface,
                        available = stackWidth)
                    Text(boardProgress(todo) + "  ›", color = accent)
                }
            }
        }
    }
}

@Composable
private fun LockNote(todo: Todo, reading: Boolean = false) {
    todo.lock?.let { lock ->
        if (lock.mine) Note("你正在编辑 · 保存或取消后解锁")
        else Row(Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.primaryContainer, RoundedCornerShape(10.dp))
            .padding(10.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Icon(painterResource(R.drawable.ic_lock), null, Modifier.size(18.dp), MaterialTheme.colorScheme.primary)
            Column(Modifier.weight(1f)) {
                Text(lock.name + "正在编辑", color = MaterialTheme.colorScheme.primary, fontWeight = FontWeight.Bold, style = MaterialTheme.typography.titleSmall, maxLines = 2, overflow = TextOverflow.Ellipsis)
                Text(if (reading) "当前只读，锁释放后可编辑" else "保存或取消后，你可以修改事项", color = MaterialTheme.colorScheme.primary, fontSize = 11.sp, style = MaterialTheme.typography.bodySmall)
            }
            Text("只读", Modifier.align(Alignment.Top).background(MaterialTheme.colorScheme.surface, RoundedCornerShape(6.dp)).padding(horizontal = 6.dp, vertical = 2.dp),
                style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.primary)
        }
    }
}

@Composable
private fun Detail(model: TodoListViewModel, todo: Todo) {
    var members by rememberSaveable(todo.id) { mutableStateOf(model.openMembersOnDetail) }
    var deletingTodo by rememberSaveable(todo.id) { mutableStateOf(false) }
    var deletingItem by rememberSaveable(todo.id) { mutableStateOf<String?>(null) }
    var actions by remember { mutableStateOf(false) }
    if (members) {
        val close = { members = false; model.dismissMembers(); model.clearInvitation() }
        BackHandler(onBack = close)
        Members(model, todo, close)
        return
    }
    Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
        TextButton(model::board, Modifier.align(Alignment.CenterStart), enabled = !model.busy, contentPadding = PaddingValues(0.dp)) {
            Icon(painterResource(R.drawable.ic_chevron_left), null, Modifier.size(16.dp))
            Text("面板")
        }
        Text(todo.title, Modifier.padding(horizontal = 88.dp), textAlign = TextAlign.Center, style = MaterialTheme.typography.titleSmall,
            fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
        TextButton({ members = true }, Modifier.align(Alignment.CenterEnd), contentPadding = PaddingValues(0.dp)) {
            Icon(painterResource(R.drawable.ic_members), null, Modifier.size(16.dp))
            Text(" 成员 · " + todo.members.size, fontSize = 13.sp, fontWeight = FontWeight.Bold)
        }
    }
    if (todo.archivedByMe) {
        Row(Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.surfaceContainerLow, RoundedCornerShape(10.dp))
            .padding(horizontal = 12.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(9.dp)) {
            Icon(painterResource(R.drawable.ic_archive), null, Modifier.size(18.dp), MaterialTheme.colorScheme.onSurfaceVariant)
            Column(Modifier.weight(1f)) {
                Text("已归档", style = MaterialTheme.typography.titleSmall)
                Text("取消归档后会重新出现在面板", style = MaterialTheme.typography.bodySmall)
            }
            TextButton({ model.setArchived(todo) }, enabled = !model.busy) { Text("取消归档") }
        }
        Spacer(Modifier.height(6.dp))
    }
    Text(if (todo.shared) "单独共享" else "个人", style = MaterialTheme.typography.bodySmall)
    ScopeMembers(model, todo)
    CreationTime(todo.createdAt)
    var rebuilding by rememberSaveable(todo.id) { mutableStateOf(false) }
    if (rebuilding) GuidancePage("建错地方了？", { rebuilding = false }) {
        Text(todo.title, style = MaterialTheme.typography.titleMedium, maxLines = 2, overflow = TextOverflow.Ellipsis)
        Note("请在正确位置手动新建空清单，原件、成员和历史保留在原处。")
        Button({ rebuilding = false; model.board(); model.openCreate() }, Modifier.fillMaxWidth(),
            shape = RoundedCornerShape(10.dp), enabled = !model.busy, colors = actionColors()) { Text("手动新建空清单") }
        Text("删除原件对所有成员生效，无法收回别人已看过的内容。", style = MaterialTheme.typography.bodySmall)
        if (model.canDelete(todo.ownerId) && !todo.blocked && todo.titleVersion != null) {
            OutlinedButton(onClick = {
                rebuilding = false
                deletingTodo = true
            }, modifier = Modifier.fillMaxWidth().heightIn(min = 44.dp), shape = RoundedCornerShape(10.dp),
                enabled = !model.busy && !model.offline) { Text("另行删除原件", color = MaterialTheme.colorScheme.error) }
        }
    }
    Box {
        Row(Modifier.fillMaxWidth().heightIn(min = 64.dp).combinedClickable(
            enabled = todo.titleVersion != null && !model.busy, onClickLabel = "编辑标题",
            onLongClickLabel = "更多操作", onLongClick = { actions = true },
            onClick = { if (!todo.blocked && !model.offline) model.editTitle() }),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(todo.title, Modifier.weight(1f, fill = false), fontSize = 20.sp, fontWeight = FontWeight.Bold,
                maxLines = 2, overflow = TextOverflow.Ellipsis)
            if (todo.titleVersion != null) Icon(painterResource(if (todo.blocked) R.drawable.ic_lock else R.drawable.ic_chevron_right),
                null, Modifier.size(14.dp), MaterialTheme.colorScheme.onSurfaceVariant)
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
    Row(Modifier.fillMaxWidth().padding(bottom = 12.dp), verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(9.dp)) {
        Text(if (todo.items.isEmpty()) "暂无事项" else "已完成 " + progress(todo),
            style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        if (todo.items.isNotEmpty()) LinearProgressIndicator(progress = { todo.completed.toFloat() / todo.items.size },
            modifier = Modifier.weight(1f), color = MaterialTheme.colorScheme.secondary,
            trackColor = MaterialTheme.colorScheme.outlineVariant, drawStopIndicator = {})
    }
    LockNote(todo)
    if (todo.lock != null) Spacer(Modifier.height(10.dp))
    Column(Modifier.fillMaxSize()) {
        LazyColumn(Modifier.weight(1f)) {
            if (todo.items.isEmpty()) item {
                Text("暂无事项", Modifier.fillMaxWidth().padding(top = 36.dp), textAlign = TextAlign.Center,
                    style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
            }
            items(todo.displayItems, key = { it.id }) { item ->
                Column(Modifier.animateItem(placementSpec = tween(200))) {
                    SwipeDelete(model.canDelete(item.creatorId) && !todo.blocked && !model.busy && !model.offline,
                        { deletingItem = item.id }) {
                        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                            ItemCheck(model, todo, item, hit = 44.dp, visual = 22.dp)
                            Column(Modifier.weight(1f).heightIn(min = 44.dp).clickable(enabled = !model.busy) { model.open(item) }
                                .padding(vertical = 6.dp), verticalArrangement = Arrangement.spacedBy(2.dp, Alignment.CenterVertically)) {
                                ItemLabel(item, 15, lines = 2, Modifier.fillMaxWidth(), FontWeight.SemiBold)
                                item.text.lineSequence().drop(1).firstOrNull()?.let {
                                    Text(it, fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                                }
                            }
                            Icon(painterResource(if (todo.blocked) R.drawable.ic_lock else R.drawable.ic_chevron_right), null, Modifier.size(14.dp), MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                    ItemHistory(model, item)
                    HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant)
                }
            }
            item {
                TextButton({ rebuilding = true }, Modifier.fillMaxWidth()) { Text("建错地方了？") }
                if (model.canDelete(todo.ownerId) && !todo.blocked && todo.titleVersion != null) {
                    TextButton({ deletingTodo = true }, Modifier.fillMaxWidth(), enabled = !model.busy && !model.offline) {
                        Text("删除整张清单", color = MaterialTheme.colorScheme.error)
                    }
                }
            }
        }
        Button(model::add, Modifier.fillMaxWidth().padding(top = 8.dp).heightIn(min = 44.dp),
            shape = RoundedCornerShape(10.dp), colors = ButtonDefaults.buttonColors(
                containerColor = MaterialTheme.colorScheme.surfaceContainerLow, contentColor = MaterialTheme.colorScheme.onSurface),
            enabled = !model.busy) {
            Text(if (todo.blocked) "＋ 写一条草稿" else "＋ 添加事项", fontWeight = FontWeight.Bold)
        }
    }
    val item = todo.items.find { it.id == deletingItem }
    if (deletingTodo || item != null) {
        val dismiss = { deletingTodo = false; deletingItem = null }
        DeleteSheet(if (deletingTodo) todo.title else item?.title.orEmpty(), !deletingTodo,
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
    Column(Modifier.fillMaxWidth().padding(start = 44.dp, bottom = 4.dp)
        .drawBehind { drawRect(colors.outlineVariant, size = Size(1.5.dp.toPx(), size.height)) }
        .padding(start = 9.dp)) {
        val rows = history?.rows.orEmpty().ifEmpty { listOf(latest) }
        rows.forEach { record ->
            val actor = record.actorName + if (model.snapshot?.user?.id == record.actorId) "（我）" else ""
            Row(Modifier.semantics(mergeDescendants = true) {}.heightIn(min = 22.dp),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                MemberAvatar(model, Member(record.actorId, record.actorName), 16.dp)
                Text(buildAnnotatedString {
                    append("$actor ")
                    withStyle(SpanStyle(color = if (record.action == "check") colors.secondary else colors.onSurfaceVariant)) {
                        append(record.actionLabel)
                    }
                    append(" · " + recordTime(record.at))
                }, fontSize = 12.sp, color = colors.onSurfaceVariant)
            }
        }
        if (item.recordCount > 1) {
            TextButton({ model.toggleHistory(item) }, enabled = history?.loading != true,
                modifier = Modifier.heightIn(min = 44.dp)) {
                Text(when {
                    history == null -> "还有 " + (item.recordCount - 1) + " 条 · 展开"
                    history.loading -> "加载中…"
                    history.failed -> "加载失败 · 重试"
                    else -> "收起"
                })
            }
        }
    }
}

@Composable
private fun Members(model: TodoListViewModel, todo: Todo, close: () -> Unit) {
    val owner = model.snapshot?.user?.id == todo.ownerId
    var remove by remember { mutableStateOf<Pair<String,String>?>(null) }
    val context = LocalContext.current
    val full = todo.members.size >= 50
    var username by rememberSaveable(todo.id) { mutableStateOf("") }
    var missingName by rememberSaveable(todo.id) { mutableStateOf(false) }
    var showPicker by remember(todo.id) { mutableStateOf(false) }
    var picking by rememberSaveable(todo.id) { mutableStateOf(false) }
    if (picking && owner) {
        var search by rememberSaveable { mutableStateOf("") }
        BackHandler { if (!model.busy) picking = false }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("选择协作人", Modifier.weight(1f), style = MaterialTheme.typography.titleLarge)
            TextButton({ picking = false }, enabled = !model.busy) { Text("完成") }
        }
        OutlinedTextField(search, { search = it }, Modifier.fillMaxWidth(), label = { Text("按名字搜索") }, singleLine = true)
        val matches = model.recentCollaborators?.filter { person ->
            todo.members.none { it.id == person.id } && person.displayName.contains(search.trim(), ignoreCase = true)
        }
        when {
            matches == null && model.busy -> LinearProgressIndicator()
            matches == null -> TextButton(model::loadRecentCollaborators) { Text("重新加载") }
            matches.isEmpty() -> Text("暂无匹配的协作人")
            else -> LazyColumn {
                items(matches, key = { it.id }) { person ->
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        MemberAvatar(model, person, 28.dp)
                        Text(person.displayName, Modifier.weight(1f).padding(start = 8.dp))
                        TextButton({ model.sendInvite(person.id) { picking = false } },
                            enabled = !model.busy && !full) { Text("邀请") }
                    }
                }
            }
        }
        return
    }
    Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
        Text("清单成员", style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.Bold)
        TextButton(close, Modifier.align(Alignment.CenterEnd)) { Text("完成") }
    }
    Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Note(if (todo.shared) "只共享这张清单。关系和其他清单不受影响。" else "发出邀请后，对方接受才能看到这张清单。")
            Text("成员", style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            todo.members.forEach { person ->
                Row(verticalAlignment = Alignment.CenterVertically) {
                    MemberAvatar(model, person, 26.dp)
                    val self = person.id == model.snapshot?.user?.id
                    Text(person.displayName, Modifier.weight(1f).clickable(enabled = !self && !model.busy,
                        onClickLabel = "查看资料") {
                        close()
                        model.openMemberProfile(person.id)
                    }.heightIn(min = 44.dp).padding(horizontal = 8.dp, vertical = 10.dp),
                        color = MaterialTheme.colorScheme.primary, fontWeight = FontWeight.Bold, fontSize = 13.sp, maxLines = 2, overflow = TextOverflow.Ellipsis)
                    Text(if (person.id == todo.ownerId) "创建者" else "成员", style = MaterialTheme.typography.bodySmall)
                    if (owner && person.id != todo.ownerId) TextButton({ remove = person.id to person.name }) {
                        Text("移除", color = MaterialTheme.colorScheme.error)
                    }
                }
            }
            if (full) Text("成员已满", color = MaterialTheme.colorScheme.error)
            if (owner) {
                Text("定向邀请", Modifier.padding(top = 6.dp), style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                FormField("用户名", username, { username = it; missingName = false }, enabled = !model.busy && !full, onFocus = { showPicker = true })
                if (missingName) Text("请填写用户名", color = MaterialTheme.colorScheme.error)
                OutlinedButton({
                    missingName = username.isBlank()
                    if (!missingName) model.sendInvite(username, byUsername = true) { username = "" }
                },
                    Modifier.fillMaxWidth(), shape = RoundedCornerShape(10.dp),
                    border = androidx.compose.foundation.BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
                    colors = ButtonDefaults.outlinedButtonColors(contentColor = MaterialTheme.colorScheme.onSurface),
                    enabled = !model.busy && !full) { Text("发送邀请", fontSize = 13.sp, fontWeight = FontWeight.Bold) }
                if (showPicker) TextButton({ picking = true; model.loadRecentCollaborators() }, enabled = !model.busy && !full) {
                    Text("选择协作人")
                }
            }
            InviteStatus.entries.forEach { status ->
                val invites = todo.invites.filter { it.status == status }
                if (invites.isNotEmpty()) {
                    Text(when (status) {
                        InviteStatus.PENDING -> "待确认"
                        InviteStatus.DECLINED -> "已拒绝"
                        InviteStatus.EXPIRED -> "已过期"
                    }, Modifier.padding(top = 12.dp), style = MaterialTheme.typography.titleSmall)
                }
                invites.forEach { invite ->
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        MemberAvatar(model, invite.invitee, 24.dp)
                        Text(invite.invitee.displayName, Modifier.weight(1f).padding(start = 8.dp))
                        if (status != InviteStatus.DECLINED) {
                            TextButton({ model.withdrawInvite(invite.id) }, enabled = !model.busy) { Text("撤回", color = MaterialTheme.colorScheme.error) }
                        }
                        if (owner && status != InviteStatus.PENDING) {
                            TextButton({ model.sendInvite(invite.invitee.id) }, enabled = !model.busy && !full) { Text("再次邀请") }
                        }
                    }
                }
            }
            if (owner) {
                HorizontalDivider()
                Text("链接邀请", style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                Text("邀请码可使用一次，24 小时内有效。对方在「用邀请码加入」中输入或扫码后核对，再点「确认加入」。",
                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            if (owner && model.invitation.isNotBlank()) {
                InviteQrImage(model.invitation, Modifier.align(Alignment.CenterHorizontally))
                if (model.message.isNotEmpty()) Note(model.message)
        Text("邀请码", style = MaterialTheme.typography.labelMedium)
                Text(model.invitation, style = MaterialTheme.typography.titleLarge)
                TextButton({
                    context.getSystemService(android.content.ClipboardManager::class.java)
                        .setPrimaryClip(android.content.ClipData.newPlainText("邀请码", model.invitation))
                }) { Text("复制邀请码") }
                TextButton({
                    context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain")
                        .putExtra(Intent.EXTRA_TEXT, model.invitation), "分享邀请码"))
                }) { Text("分享邀请码") }
            }
        if (owner) TextButton({ model.invite() }, Modifier.fillMaxWidth(), enabled = !model.busy && !full) {
            Text(if (model.invitation.isEmpty()) "生成邀请码" else "生成新的邀请码", fontWeight = FontWeight.Bold)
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
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        TextButton(back) { Text("取消") }
        Spacer(Modifier.weight(1f))
        Text(when {
            draft.isTitle -> "编辑标题"
            draft.itemId == null -> "添加事项"
            else -> "编辑事项"
        }, fontWeight = FontWeight.SemiBold)
        Spacer(Modifier.weight(1f))
        TextButton({ if (compare != null) revising = false else model.save() },
            enabled = !model.busy && !needsLease && draft.text.isNotBlank()) {
            Text(if (draft.pending) "重试" else "完成")
        }
    }
    Row(verticalAlignment = Alignment.CenterVertically) {
        Icon(painterResource(R.drawable.ic_checklist), null, Modifier.size(16.dp), MaterialTheme.colorScheme.onSurfaceVariant)
        Text(model.todo?.title.orEmpty(), Modifier.weight(1f).padding(horizontal = 8.dp), maxLines = 2, overflow = TextOverflow.Ellipsis, color = MaterialTheme.colorScheme.onSurfaceVariant, fontSize = 13.sp)
        Text(when {
            draft.lease.isNotBlank() -> "已锁定 Todo"
            draft.itemId == null && model.todo?.blocked != true && !draft.pending -> "新增事项"
            else -> "本地草稿"
        }, Modifier.background(MaterialTheme.colorScheme.primaryContainer, RoundedCornerShape(8.dp)).padding(6.dp),
            color = MaterialTheme.colorScheme.primary, fontSize = 12.sp)
    }
    HorizontalDivider(Modifier.padding(vertical = 8.dp))
    if (draft.pending) Note("正在确认上次保存结果。重试会核对同一条记录。")
    if (needsLease) {
        Note("草稿已保留，需要重新获得编辑权。")
        TextButton(model::recover, enabled = !model.busy && model.todo?.blocked != true) { Text("重新获取编辑权") }
    }
    if (draft.text.isNotBlank() && draft.itemId == null && model.todo?.blocked == true) Note("其他成员正在编辑，可先写草稿，解锁后再保存。")
    if (draft.isTitle) {
        Text("Todo 标题", style = MaterialTheme.typography.labelMedium)
        OutlinedTextField(draft.text, { if (it.codePointCount(0, it.length) <= 120) model.type(it) },
            Modifier.fillMaxWidth().focusRequester(focus), shape = RoundedCornerShape(10.dp),
            singleLine = true, readOnly = !canWrite || model.busy)
    } else Box(Modifier.fillMaxSize().padding(vertical = 10.dp)) {
        if (draft.text.isEmpty()) Text("写下你要做的事…", color = MaterialTheme.colorScheme.onSurfaceVariant)
        BasicTextField(draft.text, model::type, Modifier.fillMaxSize().focusRequester(focus).semantics { contentDescription = "事项正文" },
            readOnly = !canWrite || model.busy, textStyle = MaterialTheme.typography.bodyLarge.copy(color = MaterialTheme.colorScheme.onSurface),
            cursorBrush = SolidColor(MaterialTheme.colorScheme.primary))
    }
    LaunchedEffect(draft.todoId, draft.itemId) { if (canWrite) focus.requestFocus() }
}

@Composable
private fun JoinScreen(model: TodoListViewModel, close: () -> Unit) {
    var value by rememberSaveable { mutableStateOf("") }
    Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
        TextButton(close, Modifier.align(Alignment.CenterStart), enabled = !model.busy, contentPadding = PaddingValues(0.dp)) { Text("取消") }
        Text("加入协作", style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.Bold)
        TextButton({ model.join(value) }, Modifier.align(Alignment.CenterEnd), enabled = !model.busy && value.isNotBlank()) { Text("确认加入") }
    }
    Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(top = 12.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp)) {
        if (model.message.isNotEmpty()) Note(model.message)
        Text("邀请码", style = MaterialTheme.typography.labelMedium)
        FormField("输入收到的邀请码", value, { model.dismissMessage(); value = it.filterNot(Char::isWhitespace).uppercase() }, hint = "例如 8A0C2D6E74F190B3")
        InviteScanButton { value = it }
        Text("扫码识别成功后自动回填邀请码，点右上角「确认加入」才提交。相机不可用时仍可手动输入。",
            style = MaterialTheme.typography.bodySmall)
        Row(Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.surfaceContainerLow, RoundedCornerShape(10.dp)).padding(12.dp),
            horizontalArrangement = Arrangement.spacedBy(9.dp)) {
            Icon(painterResource(R.drawable.ic_info), null, Modifier.size(17.dp), MaterialTheme.colorScheme.primary)
            Text("已使用、已过期或不属于 TogetherKeep 的邀请码由服务端拒绝，并给出「邀请码无效或已过期」提示。",
                style = MaterialTheme.typography.bodySmall, lineHeight = 19.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}
