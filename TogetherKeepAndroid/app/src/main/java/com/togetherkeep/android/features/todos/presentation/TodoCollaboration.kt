package com.togetherkeep.android.features.todos.presentation

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.togetherkeep.android.features.todos.domain.Member
import com.togetherkeep.android.features.todos.domain.Todo

private val avatarColors = listOf(
    Color(0xff754f36), Color(0xff415a75), Color(0xff42654c),
    Color(0xff784b65), Color(0xff69537b), Color(0xff755b28)
)

@Composable
internal fun MemberAvatar(model: TodoListViewModel, member: Member, size: Dp, ring: Color? = null, ringWidth: Dp = 2.dp) {
    val path = member.avatarUrl
    val bitmap = key(model.service, model.snapshot?.user?.id, path) {
        produceState<android.graphics.Bitmap?>(null, path) {
            if (path != null) value = model.avatar(path)
        }.value
    }
    val avatarModifier = Modifier.size(size).clip(CircleShape)
        .background(avatarColors[Math.floorMod(member.id.hashCode(), avatarColors.size)])
        .then(if (ring != null) Modifier.border(ringWidth, ring, CircleShape) else Modifier)
    Box(avatarModifier, contentAlignment = Alignment.Center) {
        if (bitmap != null) {
            Image(bitmap.asImageBitmap(), contentDescription = null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
        } else {
            val name = member.displayName
            val initial = name.substring(0, name.offsetByCodePoints(0, 1))
            val initialSize = with(LocalDensity.current) { (size * 0.62f).toSp() }
            Text(initial, color = Color.White, style = TextStyle(fontSize = initialSize), maxLines = 1)
        }
    }
}

@Composable
internal fun CollaborationInfo(model: TodoListViewModel, todo: Todo, avatarSize: Dp, ring: Color) {
    val creator = todo.creator ?: todo.members.firstOrNull { it.id == todo.ownerId }
        ?: Member(todo.ownerId ?: todo.id, "")
    val collaborators = todo.members.filter { it.id != creator.id }
    val count = if (collaborators.isEmpty()) "仅自己" else "共 ${1 + collaborators.size} 人"
    val style = MaterialTheme.typography.labelSmall
    val color = MaterialTheme.colorScheme.onSurfaceVariant
    val measurer = rememberTextMeasurer()
    val density = LocalDensity.current
    // v1.3: collaborator avatars overlap by ~30% of their diameter.
    val overlap = avatarSize * 0.3f
    // Text measurement is relatively expensive and the metadata line is composed for
    // every card; cache the few widths this row can need instead of measuring each time.
    val countWidth = remember(count, style, density) {
        with(density) { measurer.measure(count, style).size.width.toDp() }
    }
    val overflowWidths = remember(collaborators.size, style, density) {
        (maxOf(0, collaborators.size - 3)..collaborators.size).associateWith { remaining ->
            with(density) { measurer.measure("+$remaining", style).size.width.toDp() }
        }
    }
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        val spaceForFaces = maxWidth - countWidth - avatarSize - 27.dp
        val visible = (minOf(3, collaborators.size) downTo 0).first { faces ->
            if (faces == 0) true else {
                val remaining = collaborators.size - faces
                val overflowWidth = if (remaining == 0) 0.dp else (overflowWidths[remaining] ?: 0.dp) + 2.dp
                val cluster = avatarSize + (avatarSize - overlap) * (faces - 1)
                cluster + overflowWidth <= spaceForFaces
            }
        }
        val hidden = collaborators.size - visible
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            Row(Modifier.weight(1f, fill = false).clearAndSetSemantics {
                contentDescription = "创建者 ${creator.displayName}"
            }, verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                MemberAvatar(model, creator, avatarSize)
                Text(creator.displayName, style = style, color = color, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            if (collaborators.isEmpty()) {
                Text(count, style = style, color = color, maxLines = 1, softWrap = false)
            } else {
                Row(Modifier.clearAndSetSemantics {
                    contentDescription = "协作成员：${collaborators.joinToString("、") { it.displayName }}，$count"
                }, verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(2.dp)) {
                    if (visible > 0) {
                        AvatarStack(model, collaborators.take(visible), avatarSize, overlap, ring)
                    }
                    if (hidden > 0) Text("+$hidden", style = style, color = color, maxLines = 1, softWrap = false)
                    Text(count, style = style, color = color, maxLines = 1, softWrap = false)
                }
            }
        }
    }
}

@Composable
private fun AvatarStack(model: TodoListViewModel, people: List<Member>, size: Dp, overlap: Dp, ring: Color) {
    val step = size - overlap
    Box(Modifier.width(size + step * (people.size - 1)).height(size)) {
        people.forEachIndexed { index, person ->
            Box(Modifier.offset(x = step * index)) {
                MemberAvatar(model, person, size, ring = ring, ringWidth = 2.dp)
            }
        }
    }
}

@Composable
internal fun TodoActions(
    model: TodoListViewModel,
    todo: Todo,
    allowSwipe: Boolean = false,
    content: @Composable (Modifier, highlighted: Boolean) -> Unit
) {
    var expanded by remember { mutableStateOf(false) }
    var deleting by rememberSaveable { mutableStateOf(false) }
    val shape = RoundedCornerShape(16.dp)
    Box(Modifier.fillMaxWidth()) {
        val target = Modifier.fillMaxWidth()
            .offset(y = if (expanded) (-4).dp else 0.dp)
            .then(if (expanded) Modifier.shadow(6.dp, shape) else Modifier)
            .combinedClickable(
                enabled = !model.busy,
                onClick = { model.show(todo.id) },
                onLongClickLabel = "长按打开菜单",
                onLongClick = { expanded = true }
            )
        // The long-press container color and outline are drawn by the card/row itself:
        // a background applied here would sit behind an opaque card surface.
        SwipeDelete(allowSwipe && model.canDelete(todo.ownerId) && todo.titleVersion != null &&
            !todo.blocked && !model.busy && !model.offline, { deleting = true }) { content(target, expanded) }
        DropdownMenu(expanded, onDismissRequest = { expanded = false }) {
            DropdownMenuItem(text = { Text("协作") }, onClick = {
                expanded = false
                model.show(todo.id, members = true)
            })
            DropdownMenuItem(
                text = { Text(if (todo.archivedByMe) "取消归档" else "归档") },
                enabled = !model.busy,
                trailingIcon = if (model.busy) {
                    { Text("处理中", style = MaterialTheme.typography.labelSmall) }
                } else null,
                onClick = {
                    expanded = false
                    model.setArchived(todo)
                }
            )
            if (model.canDelete(todo.ownerId) && todo.titleVersion != null) {
                DropdownMenuItem(text = { Text("删除", color = MaterialTheme.colorScheme.error) },
                    enabled = !todo.blocked && !model.offline, onClick = {
                        expanded = false
                        deleting = true
                    })
            }
        }
    }
    if (deleting) AlertDialog(onDismissRequest = { deleting = false }, title = { Text("删除此 Todo？") },
        text = { Text(DELETE_TODO_WARNING) },
        confirmButton = { TextButton({
            deleting = false
            model.delete(todo, null, fromBoard = true)
        }, enabled = !model.busy) { Text("删除", color = MaterialTheme.colorScheme.error) } },
        dismissButton = { TextButton({ deleting = false }) { Text("取消") } })
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun CreateTodoDialog(model: TodoListViewModel, close: () -> Unit) {
    var title by rememberSaveable { mutableStateOf("") }
    var selectedIds by rememberSaveable { mutableStateOf(arrayListOf<String>()) }
    val chosen = remember { mutableStateMapOf<String, Member>() }
    var picking by rememberSaveable { mutableStateOf(false) }
    var query by rememberSaveable { mutableStateOf("") }
    val recent = model.recentCollaborators
    val dismiss = {
        if (picking) {
            picking = false
            model.dismissMessage()
        } else if (!model.busy) close()
    }
    AlertDialog(onDismissRequest = dismiss, title = { Text(if (picking) "选择协作人" else "新建 Todo") }, text = {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            if (picking) {
                OutlinedTextField(query, { query = it }, Modifier.fillMaxWidth(), label = { Text("搜索姓名") }, singleLine = true)
                when {
                    recent == null && model.busy -> LinearProgressIndicator(Modifier.fillMaxWidth())
                    recent == null -> TextButton(model::loadRecentCollaborators) { Text("重新加载") }
                    recent.isEmpty() -> Text("还没有协作过的人，可以先创建，再到详情邀请")
                    else -> {
                        val matches = recent.filter { it.displayName.contains(query.trim(), ignoreCase = true) }
                        if (matches.isEmpty()) Text("没有找到协作人")
                        LazyColumn(Modifier.heightIn(max = 240.dp)) {
                            items(matches, key = { it.id }) { candidate ->
                                val checked = candidate.id in selectedIds
                                Row(Modifier.fillMaxWidth().heightIn(min = 48.dp)
                                    .toggleable(checked, role = Role.Checkbox, onValueChange = { select ->
                                        if (select) {
                                            chosen[candidate.id] = candidate
                                            model.clearInvalidInvitee(candidate.id)
                                        }
                                        selectedIds = ArrayList(if (select) selectedIds + candidate.id else selectedIds - candidate.id)
                                    }), verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                    MemberAvatar(model, candidate, 28.dp)
                                    Text(candidate.displayName, Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.Ellipsis)
                                    Checkbox(checked, onCheckedChange = null)
                                }
                            }
                        }
                    }
                }
            } else {
                OutlinedTextField(title, { title = it }, Modifier.fillMaxWidth(), label = { Text("Todo 标题") },
                    singleLine = true, enabled = !model.busy)
                Text("协作人", style = MaterialTheme.typography.titleSmall)
                if (selectedIds.isEmpty()) Text("暂不邀请，创建后可在详情邀请协作")
                TextButton({
                    query = ""
                    picking = true
                    model.loadRecentCollaborators()
                }, enabled = !model.busy) { Text("选择协作人") }
            }
            if (selectedIds.isNotEmpty()) FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp),
                modifier = Modifier.heightIn(max = 108.dp).verticalScroll(rememberScrollState())) {
                selectedIds.forEach { id ->
                    val person = chosen[id] ?: recent?.firstOrNull { it.id == id }
                    val label = person?.displayName ?: "协作人"
                    InputChip(selected = true, onClick = {
                        selectedIds = ArrayList(selectedIds - id)
                        chosen.remove(id)
                        model.clearInvalidInvitee(id)
                        model.dismissMessage()
                    }, enabled = !model.busy, label = {
                        Text(if (id in model.invalidInvitees) "$label · 不可用" else label,
                            maxLines = 1, overflow = TextOverflow.Ellipsis)
                    },
                        avatar = { person?.let { MemberAvatar(model, it, 20.dp) } },
                        trailingIcon = { Text("×", Modifier.clearAndSetSemantics { contentDescription = "移除 $label" }) })
                }
            }
            if (model.message.isNotEmpty()) Text(model.message, color = MaterialTheme.colorScheme.error)
        }
    }, confirmButton = {
        if (picking) TextButton(dismiss) { Text("完成 · ${selectedIds.size} 人") }
        else TextButton({ model.create(title, selectedIds) }, enabled = title.isNotBlank() && !model.busy) { Text("创建") }
    }, dismissButton = {
        if (!picking) TextButton(dismiss, enabled = !model.busy) { Text("取消") }
    })
}

@Composable
internal fun ReceivedInvitesDialog(model: TodoListViewModel, initialInviteId: String? = null, close: () -> Unit) {
    var selectedId by rememberSaveable(initialInviteId) { mutableStateOf(initialInviteId) }
    val selected = model.receivedInvites.find { it.id == selectedId }
    val back = {
        if (!model.busy) {
            model.dismissMessage()
            if (selectedId == null) close() else selectedId = null
        }
    }
    AlertDialog(onDismissRequest = back, title = { Text(if (selected == null) "协作邀请" else selected.title) },
        text = {
            Column {
                when {
                    selected != null -> Row(verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        MemberAvatar(model, selected.inviter, 28.dp)
                        Text("${selected.inviter.displayName}邀请你协作")
                    }
                    model.receivedInvites.isEmpty() -> Text("暂无协作邀请")
                    else -> LazyColumn(Modifier.heightIn(max = 300.dp)) {
                        items(model.receivedInvites, key = { it.id }) { invite ->
                            TextButton({ selectedId = invite.id }) {
                                Text("${invite.inviter.displayName}邀请你协作「${invite.title}」")
                            }
                        }
                    }
                }
                if (model.message.isNotEmpty()) Text(model.message, color = MaterialTheme.colorScheme.error)
            }
        }, confirmButton = {
            if (selected == null) TextButton(close, enabled = !model.busy) { Text("完成") }
            else TextButton({ model.respondToInvite(selected.id, accept = true, handled = close) },
                enabled = !model.busy) { Text("接受") }
        }, dismissButton = {
            if (selected != null) {
                TextButton({ model.respondToInvite(selected.id, accept = false) { selectedId = null } },
                    enabled = !model.busy) { Text("拒绝") }
            }
        })
}
