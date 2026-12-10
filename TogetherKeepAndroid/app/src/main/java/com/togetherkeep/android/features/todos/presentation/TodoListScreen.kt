package com.togetherkeep.android.features.todos.presentation

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.net.Uri
import android.provider.Settings
import android.text.format.DateFormat
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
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
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.togetherkeep.android.features.todos.domain.Todo
import com.togetherkeep.android.features.todos.domain.InviteStatus
import com.togetherkeep.android.features.todos.domain.TodoItem
import kotlinx.coroutines.delay
import java.util.Date

private val light = lightColorScheme(
    primary = Color(0xff765014), onPrimary = Color.White, primaryContainer = Color(0xfff4e4c0),
    onPrimaryContainer = Color(0xff483615), secondary = Color(0xff43664f),
    secondaryContainer = Color(0xffe1ece2), background = Color(0xfffffcf6),
    surface = Color(0xfffffcf6), surfaceContainerLow = Color(0xfff6f1e6), outlineVariant = Color(0xffdfd8ca)
)
private val dark = darkColorScheme(
    primary = Color(0xffefcb7c), primaryContainer = Color(0xff493b22), onPrimaryContainer = Color(0xfff3dab0),
    secondary = Color(0xffafd1af), secondaryContainer = Color(0xff314a37), background = Color(0xff211f1a),
    surface = Color(0xff211f1a), surfaceContainerLow = Color(0xff2c2923), outlineVariant = Color(0xff554e42)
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
        Surface(Modifier.fillMaxSize()) {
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
                if (model.message.isNotEmpty()) Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(model.message, Modifier.weight(1f), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.error)
                    TextButton(model::dismissMessage) { Text("关闭") }
                }
                when (model.page) {
                    Page.LOGIN -> Login(model)
                    Page.BOARD -> Board(model)
                    Page.DETAIL -> model.todo?.let { Detail(model, it) }
                    Page.READ -> model.todo?.let { todo ->
                        TextButton(back) { Text("‹  返回清单") }
                        LockNote(todo)
                        val item = todo.items.find { it.id == model.readItem }
                        if (item != null) {
                            Text(item.text, Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(4.dp), style = MaterialTheme.typography.bodyLarge)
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
    val context = LocalContext.current
    val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        if (granted) model.authenticate(url, name, password, register) else model.localNetworkDenied()
    }
    Column(Modifier.verticalScroll(rememberScrollState()).padding(top = 42.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Text("TogetherKeep", color = MaterialTheme.colorScheme.primary, fontWeight = FontWeight.SemiBold)
        Heading(if (register) "创建账号" else "登录")
        OutlinedTextField(name, { name = it }, Modifier.fillMaxWidth(), label = { Text("用户名") }, singleLine = true)
        OutlinedTextField(password, { password = it }, Modifier.fillMaxWidth(), label = { Text("密码") },
            supportingText = if (register) ({ Text("6 至 128 个字符") }) else null, singleLine = true, visualTransformation = PasswordVisualTransformation())
        OutlinedTextField(url, { url = it }, Modifier.fillMaxWidth(), label = { Text("服务地址") }, singleLine = true,
            supportingText = { Text("多人协作时，各端连接同一台 TogetherKeep 服务。") })
        Button({
            if (Build.VERSION.SDK_INT >= 37 && localService(url) &&
                context.checkSelfPermission(Manifest.permission.ACCESS_LOCAL_NETWORK) != PackageManager.PERMISSION_GRANTED) {
                permission.launch(Manifest.permission.ACCESS_LOCAL_NETWORK)
            } else model.authenticate(url, name, password, register)
        }, Modifier.fillMaxWidth(),
            enabled = !model.busy && name.isNotBlank() && password.isNotEmpty() && url.isNotBlank()) { Text(if (register) "注册并进入" else "登录") }
        TextButton({ register = !register; model.dismissMessage() }, Modifier.align(Alignment.CenterHorizontally)) {
            Text(if (register) "已有账号，去登录" else "创建新账号")
        }
    }
}

@Composable
private fun Heading(title: String) = Text(title, fontSize = 30.sp, fontWeight = FontWeight.Bold, lineHeight = 36.sp)

@Composable
private fun Note(text: String) {
    Surface(color = MaterialTheme.colorScheme.primaryContainer, shape = RoundedCornerShape(12.dp)) {
        Text(text, Modifier.fillMaxWidth().padding(12.dp), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onPrimaryContainer)
    }
}

@Composable
private fun Board(model: TodoListViewModel) {
    var dialog by rememberSaveable { mutableStateOf("") }
    var menu by remember { mutableStateOf(false) }
    var inviteToOpen by rememberSaveable { mutableStateOf<String?>(null) }
    val openInvites: (String?) -> Unit = { target ->
        inviteToOpen = target
        dialog = "invites"
    }
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End, verticalAlignment = Alignment.CenterVertically) {
        FilledTonalButton({ model.openCreate() }, enabled = !model.busy) { Text("新建 Todo") }
        Box {
            TextButton({ menu = true }, contentPadding = PaddingValues(horizontal = 4.dp)) { Text("更多") }
            DropdownMenu(menu, { menu = false }) {
                DropdownMenuItem(text = { Text("个人资料") }, enabled = !model.busy,
                    onClick = { menu = false; model.openProfile() })
                DropdownMenuItem(text = { Text("通过邀请码加入") }, onClick = { menu = false; dialog = "join" })
                DropdownMenuItem(
                    text = { Text("协作邀请") },
                    trailingIcon = if (model.receivedInvites.isNotEmpty()) {
                        {
                            Text(model.receivedInvites.size.toString(), style = MaterialTheme.typography.labelMedium,
                                color = MaterialTheme.colorScheme.primary)
                        }
                    } else null,
                    onClick = { menu = false; openInvites(null) }
                )
                DropdownMenuItem(text = { Text("退出账号 · " + (model.snapshot?.user?.name ?: "")) }, onClick = { menu = false; dialog = "logout" })
            }
        }
    }
    model.receivedInvites.firstOrNull()?.let { first ->
        val prompt = "${first.inviter.displayName}邀请你协作「${first.title}」"
        val count = model.receivedInvites.size
        TextButton({ openInvites(if (count == 1) first.id else null) }, Modifier.fillMaxWidth()) {
            Text(if (count == 1) prompt else "$prompt 等 $count 个邀请", maxLines = 2, overflow = TextOverflow.Ellipsis)
        }
    }
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.End) {
        Segment("卡片", model.cards) { model.switchView(true) }
        Segment("列表", !model.cards) { model.switchView(false) }
    }
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(2.dp)) {
        Filter.entries.forEach { choice ->
            Segment(choice.label, model.filter == choice, Modifier.weight(1f), enabled = !model.busy) { model.filter = choice }
        }
    }
    Spacer(Modifier.height(10.dp))
    val lists = model.snapshot?.todos.orEmpty()
        .filter(model.filter::includes)
        .sortedBy { it.isComplete }
    if (lists.isEmpty()) {
        Spacer(Modifier.height(26.dp))
        Text(when {
            model.snapshot == null -> "正在读取清单…"
            model.filter == Filter.ARCHIVED -> "暂无归档的 Todo"
            model.filter == Filter.SHARED -> "还没有协作 Todo"
            else -> "暂无 Todo"
        }, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
    if (model.cards) {
        LazyVerticalStaggeredGrid(columns = StaggeredGridCells.Adaptive(145.dp),
            contentPadding = PaddingValues(bottom = 16.dp), verticalItemSpacing = 10.dp,
            horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            items(lists, key = { it.id }) { todo -> TodoCard(model, todo) }
        }
    } else {
        LazyColumn(contentPadding = PaddingValues(bottom = 16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            items(lists, key = { it.id }) { todo -> ListRow(model, todo) }
        }
    }
    if (model.createOpen) {
        CreateTodoDialog(model, close = { model.closeCreate() })
    }
    if (dialog == "invites") ReceivedInvitesDialog(model, inviteToOpen) { dialog = ""; inviteToOpen = null }
    if (dialog == "join") {
        EntryDialog("加入协作", "邀请码", "确认加入", close = { dialog = "" }, scanInvite = true) { value ->
            dialog = ""
            model.join(value)
        }
    }
    if (dialog == "logout") AlertDialog(onDismissRequest = { dialog = "" }, title = { Text("退出当前账号？") },
        confirmButton = { TextButton({ dialog = ""; model.signOut() }) { Text("退出") } },
        dismissButton = { TextButton({ dialog = "" }) { Text("取消") } })
}

@Composable
private fun Segment(label: String, active: Boolean, modifier: Modifier = Modifier, enabled: Boolean = true, select: () -> Unit) {
    TextButton(select, enabled = enabled, colors = ButtonDefaults.textButtonColors(
        containerColor = if (active) MaterialTheme.colorScheme.primaryContainer else Color.Transparent
    ), contentPadding = PaddingValues(horizontal = 6.dp),
        modifier = modifier.defaultMinSize(minWidth = 42.dp).semantics {
            selected = active
            role = Role.Tab
        }) {
        Text(label, fontSize = 13.sp, maxLines = 1)
    }
}

internal const val DELETE_TODO_WARNING = "删除后协作成员会同时失去这张 Todo，不可恢复"
private fun progress(todo: Todo) = if (todo.items.isEmpty()) "暂无事项" else "" + todo.completed + "/" + todo.items.size
private fun Todo.itemsForDisplay() = items.sortedBy { it.done }

private fun boardProgress(todo: Todo): String =
    if (todo.isComplete) "已完成 · " + progress(todo) else progress(todo)

@Composable
private fun CreationTime(createdAt: Long?) {
    val context = LocalContext.current
    val text = if (createdAt == null) "创建时间未知" else {
        val date = Date(createdAt)
        "创建于 ${DateFormat.getDateFormat(context).format(date)} ${DateFormat.getTimeFormat(context).format(date)}"
    }
    Text(text, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
}

@Composable
private fun TodoCard(model: TodoListViewModel, todo: Todo) = TodoActions(model, todo) { target, highlighted ->
    val shape = RoundedCornerShape(16.dp)
    Column(target.clip(shape)
        .background(if (highlighted) MaterialTheme.colorScheme.primaryContainer else MaterialTheme.colorScheme.surfaceContainerLow)
        .border(1.dp, if (highlighted) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outlineVariant, shape)
        .padding(10.dp)) {
        Column(Modifier.fillMaxWidth().padding(vertical = 4.dp)) {
            Text(boardProgress(todo), color = MaterialTheme.colorScheme.primary, style = MaterialTheme.typography.labelMedium)
            Text(todo.title, fontWeight = FontWeight.Bold, fontSize = 17.sp, maxLines = 2, overflow = TextOverflow.Ellipsis)
            if (todo.blocked) {
                Text(todo.lock!!.name + "正在编辑 · 只读", style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            CollaborationInfo(model, todo, avatarSize = 15.dp, ring = MaterialTheme.colorScheme.surfaceContainerLow)
            CreationTime(todo.createdAt)
        }
        todo.itemsForDisplay().take(3).forEach { item ->
            HorizontalDivider()
            Row(Modifier.fillMaxWidth().heightIn(min = 46.dp).toggleable(value = item.done, enabled = !todo.blocked && !model.busy,
                role = Role.Checkbox, onValueChange = { model.check(todo, item) }), verticalAlignment = Alignment.CenterVertically) {
                CircleCheck(item.done)
                Spacer(Modifier.width(6.dp))
                ItemLabel(item, 13)
            }
        }
        if (todo.items.size > 3) TextButton({ model.show(todo.id) }, enabled = !model.busy, contentPadding = PaddingValues(2.dp)) {
            Text("查看全部 " + todo.items.size + " 项", fontSize = 12.sp)
        }
    }
}

@Composable
private fun CircleCheck(done: Boolean) {
    val shade = if (done) MaterialTheme.colorScheme.secondary else MaterialTheme.colorScheme.outline
    Box(Modifier.size(19.dp).border(1.dp, shade, CircleShape)
        .background(if (done) MaterialTheme.colorScheme.secondaryContainer else Color.Transparent, CircleShape), contentAlignment = Alignment.Center) {
        if (done) Text("✓", fontSize = 12.sp, lineHeight = 14.sp, color = shade)
    }
}

@Composable
private fun ItemLabel(item: TodoItem, size: Int) = Text(item.title, fontSize = size.sp, lineHeight = (size + 4).sp,
    maxLines = 2, overflow = TextOverflow.Ellipsis, textDecoration = if (item.done) TextDecoration.LineThrough else null,
    color = if (item.done) MaterialTheme.colorScheme.onSurfaceVariant else MaterialTheme.colorScheme.onSurface)

@Composable
private fun ListRow(model: TodoListViewModel, todo: Todo) {
    TodoActions(model, todo) { target, highlighted ->
        val shape = RoundedCornerShape(16.dp)
        Row(target.then(
            if (highlighted) Modifier.clip(shape).background(MaterialTheme.colorScheme.primaryContainer)
                .border(1.dp, MaterialTheme.colorScheme.primary, shape) else Modifier
        ).padding(vertical = 9.dp), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(todo.title, style = MaterialTheme.typography.titleMedium)
                CollaborationInfo(model, todo, avatarSize = 14.dp, ring = MaterialTheme.colorScheme.surface)
                CreationTime(todo.createdAt)
            }
            Text(boardProgress(todo) + "  ›", color = MaterialTheme.colorScheme.primary)
        }
    }
    HorizontalDivider()
}

@Composable
private fun LockNote(todo: Todo) {
    todo.lock?.let { Note(if (it.mine) "你正在编辑 · 保存或取消后解锁" else it.name + "正在编辑 · 此 Todo 暂时只读") }
}

@Composable
private fun Detail(model: TodoListViewModel, todo: Todo) {
    var members by rememberSaveable(todo.id) { mutableStateOf(model.openMembersOnDetail) }
    var deletingTodo by rememberSaveable(todo.id) { mutableStateOf(false) }
    var deletingItem by rememberSaveable(todo.id) { mutableStateOf<String?>(null) }
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
        TextButton(model::board, enabled = !model.busy) { Text("‹  面板") }
        TextButton({ members = true }) { Text("成员 · " + todo.members.size) }
    }
    Heading(todo.title)
    if (todo.archivedByMe) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("已归档")
            TextButton({ model.setArchived(todo) }, enabled = !model.busy) { Text("取消归档") }
        }
    }
    CreationTime(todo.createdAt)
    if (todo.titleVersion != null) {
        Row {
            TextButton(model::editTitle, enabled = !model.busy && !model.offline) { Text("编辑标题") }
            if (model.canDelete(todo.ownerId)) {
                TextButton({ deletingTodo = true }, enabled = !todo.blocked && !model.busy && !model.offline) {
                    Text("删除 Todo", color = MaterialTheme.colorScheme.error)
                }
            }
        }
    }
    Text(if (todo.items.isEmpty()) "暂无事项" else "已完成 " + progress(todo), Modifier.padding(vertical = 8.dp), color = MaterialTheme.colorScheme.onSurfaceVariant)
    LockNote(todo)
    Column(Modifier.fillMaxSize()) {
        LazyColumn(Modifier.weight(1f)) {
            items(todo.itemsForDisplay(), key = { it.id }) { item ->
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.size(46.dp).semantics { contentDescription = "完成状态，" + item.title }.toggleable(item.done,
                        enabled = !todo.blocked && !model.busy, role = Role.Checkbox, onValueChange = { model.check(todo, item) }),
                        contentAlignment = Alignment.Center) { CircleCheck(item.done) }
                    Column(Modifier.weight(1f).clickable(enabled = !model.busy) { model.open(item) }.padding(vertical = 12.dp)) {
                        ItemLabel(item, 16)
                        item.text.lineSequence().drop(1).firstOrNull()?.let { Text(it, fontSize = 12.sp,
                            maxLines = 1, overflow = TextOverflow.Ellipsis, color = MaterialTheme.colorScheme.onSurfaceVariant) }
                        CreationTime(item.createdAt)
                    }
                    if (model.canDelete(item.creatorId)) {
                        TextButton({ deletingItem = item.id }, enabled = !todo.blocked && !model.busy && !model.offline) {
                            Text("删除", color = MaterialTheme.colorScheme.error)
                        }
                    }
                }
                HorizontalDivider()
            }
        }
        FilledTonalButton(model::add, Modifier.fillMaxWidth().padding(vertical = 6.dp), enabled = !model.busy) {
            Text(if (todo.blocked) "＋ 写一条草稿" else "＋ 添加事项")
        }
    }
    if (members) Members(model, todo) {
        members = false
        model.dismissMembers()
        model.clearInvitation()
    }
    val item = todo.items.find { it.id == deletingItem }
    if (deletingTodo || item != null) {
        val dismiss = { deletingTodo = false; deletingItem = null }
        AlertDialog(onDismissRequest = dismiss,
            title = { Text(if (deletingTodo) "删除此 Todo？" else "删除此事项？") },
            text = { Text(if (deletingTodo) DELETE_TODO_WARNING else item?.title.orEmpty()) },
            confirmButton = {
                TextButton({
                    model.delete(todo, if (deletingTodo) null else item)
                    dismiss()
                }) { Text("删除", color = MaterialTheme.colorScheme.error) }
            },
            dismissButton = { TextButton(dismiss) { Text("取消") } })
    }
}

@Composable
private fun Members(model: TodoListViewModel, todo: Todo, close: () -> Unit) {
    val owner = model.snapshot?.user?.id == todo.ownerId
    var remove by remember { mutableStateOf<Pair<String,String>?>(null) }
    val context = LocalContext.current
    val full = todo.members.size >= 50
    AlertDialog(onDismissRequest = close, title = { Text("协作成员") }, text = {
        Column(Modifier.verticalScroll(rememberScrollState())) {
            Text("已加入 · ${todo.members.size} 人", Modifier.padding(bottom = 4.dp), style = MaterialTheme.typography.titleSmall)
            todo.members.forEach { person ->
                Row(verticalAlignment = Alignment.CenterVertically) {
                    MemberAvatar(model, person, 24.dp)
                    Text(person.displayName + if (person.id == todo.ownerId) " · 创建者" else "",
                        Modifier.weight(1f).padding(start = 8.dp))
                    if (person.id != model.snapshot?.user?.id) {
                        TextButton({
                            close()
                            model.openMemberProfile(person.id)
                        }, enabled = !model.busy) { Text("查看资料") }
                    }
                    if (owner && person.id != todo.ownerId) TextButton({ remove = person.id to person.name }) { Text("移除") }
                }
            }
            if (full) Text("成员已满", color = MaterialTheme.colorScheme.error)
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
                        if (status == InviteStatus.PENDING) {
                            TextButton({ model.withdrawInvite(invite.id) }, enabled = !model.busy) { Text("撤回邀请") }
                        } else if (owner) {
                            TextButton({ model.sendInvite(invite.invitee.id) }, enabled = !model.busy && !full) { Text("再次邀请") }
                        }
                    }
                }
            }
            if (model.message.isNotEmpty()) Text(model.message, color = MaterialTheme.colorScheme.error)
            if (owner && model.invitation.isNotBlank()) {
                InviteQrImage(model.invitation, Modifier.align(Alignment.CenterHorizontally))
                Text("邀请码", style = MaterialTheme.typography.labelMedium)
                Text(model.invitation, style = MaterialTheme.typography.titleLarge)
                TextButton({
                    context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain")
                        .putExtra(Intent.EXTRA_TEXT, model.invitation), "分享邀请码"))
                }) { Text("分享邀请码") }
            }
        }
    }, confirmButton = { TextButton(close) { Text("完成") } }, dismissButton = {
        if (owner) TextButton({ model.invite() }, enabled = !model.busy && !full) { Text("生成邀请码") }
    })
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
    val canWrite = !needsLease && !draft.pending && compare == null
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        TextButton(back) { Text("取消") }
        Spacer(Modifier.weight(1f))
        Text(when {
            draft.isTitle -> "编辑标题"
            draft.itemId == null -> "添加事项"
            else -> "编辑事项"
        }, fontWeight = FontWeight.SemiBold)
        Spacer(Modifier.weight(1f))
        TextButton(model::save, enabled = !model.busy && !needsLease && compare == null && draft.text.isNotBlank()) {
            Text(if (draft.pending) "重试" else "完成")
        }
    }
    if (!draft.isTitle) {
        Text(model.todo?.title.orEmpty(), color = MaterialTheme.colorScheme.onSurfaceVariant, fontSize = 13.sp)
    }
    HorizontalDivider(Modifier.padding(vertical = 8.dp))
    if (draft.pending) Note("正在确认上次保存结果。重试会核对同一条记录。")
    if (needsLease) {
        Note("草稿已保留，需要重新获得编辑权。")
        TextButton(model::recover, enabled = !model.busy && model.todo?.blocked != true) { Text("重新获取编辑权") }
    }
    if (draft.itemId == null && model.todo?.blocked == true) Note("其他成员正在编辑，可先写草稿，解锁后再保存。")
    if (compare != null) {
        Column(Modifier.heightIn(max = 180.dp).verticalScroll(rememberScrollState())) { Note("最新内容\n" + compare.text) }
        TextButton(model::compareConfirmed, enabled = !needsLease) { Text("已对照，继续修改我的草稿") }
    }
    if (draft.isTitle) {
        OutlinedTextField(draft.text, { if (it.codePointCount(0, it.length) <= 120) model.type(it) },
            Modifier.fillMaxWidth().focusRequester(focus), label = { Text("Todo 标题") },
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
private fun EntryDialog(title: String, label: String, submit: String, close: () -> Unit, scanInvite: Boolean, onSave: (String) -> Unit) {
    var value by rememberSaveable { mutableStateOf("") }
    AlertDialog(onDismissRequest = close, title = { Text(title) }, text = {
        Column {
            OutlinedTextField(value, { value = it }, label = { Text(label) }, singleLine = true)
            if (scanInvite) InviteScanButton { value = it }
        }
    }, confirmButton = { TextButton({ onSave(value) }, enabled = value.isNotBlank()) { Text(submit) } },
        dismissButton = { TextButton(close) { Text("取消") } })
}
