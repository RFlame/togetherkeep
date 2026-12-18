package com.togetherkeep.android.features.todos.presentation

import android.os.SystemClock
import androidx.compose.ui.res.painterResource
import com.togetherkeep.android.R
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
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
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onLongClick
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.togetherkeep.android.features.todos.domain.Member
import com.togetherkeep.android.features.todos.domain.Todo
import kotlinx.coroutines.withTimeoutOrNull
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

@Composable
internal fun actionColors(): ButtonColors {
    val colors = MaterialTheme.colorScheme
    return ButtonDefaults.buttonColors(
        containerColor = colors.tertiaryContainer,
        contentColor = colors.onTertiaryContainer,
        disabledContainerColor = colors.tertiaryContainer.copy(alpha = 0.52f),
        disabledContentColor = colors.onSurfaceVariant
    )
}

@Composable
private fun secondaryActionColors() = ButtonDefaults.filledTonalButtonColors(
    containerColor = MaterialTheme.colorScheme.surfaceContainerLow,
    contentColor = MaterialTheme.colorScheme.onSurface
)

private val avatarColors = listOf(
    Color(0xff426950), Color(0xff6b526b), Color(0xff3b6476),
    Color(0xff81583d), Color(0xff765242), Color(0xff476682)
)

// The title keeps this much of its row before collaborator faces are dropped.
internal val TITLE_RESERVE = 64.dp

@Composable
internal fun MemberAvatar(model: TodoListViewModel, member: Member, size: Dp, ring: Color? = null, ringWidth: Dp = 2.dp) {
    val path = member.avatarUrl
    val bitmap = key(model.service, model.snapshot?.user?.id, path) {
        produceState<android.graphics.Bitmap?>(null, path) {
            if (path != null) {
                while (true) {
                    value = model.avatar(path)
                    kotlinx.coroutines.delay(300_000L)
                }
            }
        }.value
    }
    val avatarModifier = Modifier.size(size).clip(CircleShape)
        .background(avatarColors[(member.id.hashCode().toUInt() % avatarColors.size.toUInt()).toInt()])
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

/**
 * 创建者行：由 [头像] 名字 在 YYYY-MM-DD 创建；创建时间缺失时省略「在 …」。
 * 只有名字允许截断，其余片段固定不截断，读屏标签始终是完整文案。
 */
@Composable
internal fun CreatorLine(model: TodoListViewModel, todo: Todo) {
    val name = model.creatorName(todo)
    val owner = todo.owner
    val created = todo.createdAt?.let { SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date(it)) }
    val style = MaterialTheme.typography.labelSmall.copy(fontSize = 11.sp)
    val color = MaterialTheme.colorScheme.onSurfaceVariant
    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.clearAndSetSemantics {
        contentDescription = if (created == null) "由 $name 创建" else "由 $name 在 $created 创建"
    }) {
        Text("由", Modifier.padding(end = 3.dp), style = style, color = color)
        if (owner != null) {
            MemberAvatar(model, owner, 15.dp)
            Spacer(Modifier.width(3.dp))
        }
        // The name is the only part allowed to shrink: a long name must never
        // push the creation date out of a narrow column.
        Text(name, style = style, color = color, fontWeight = FontWeight.SemiBold, maxLines = 1,
            overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
        if (created != null) {
            Text("在", Modifier.padding(horizontal = 3.dp), style = style, color = color, maxLines = 1, softWrap = false)
            Text(created, style = style, color = color, maxLines = 1, softWrap = false)
        }
        Text(" 创建", style = style, color = color, maxLines = 1, softWrap = false)
    }
}

/**
 * 协作者头像组：最多 3 个 +「+N」，相邻叠压约 30%，每个带 2dp 纸色描边。
 * 窄列按 3→2→1→0 收起；人数始终由朗读标签承担，单人清单不渲染任何内容。
 *
 * [available] is the width the header leaves for the stack. It has to be passed
 * in: a non-weighted child inside a Row measures against the whole row, so the
 * stack would never see the title's room and would squeeze it instead.
 */
@Composable
internal fun CollaboratorStack(model: TodoListViewModel, todo: Todo, avatarSize: Dp, ring: Color, available: Dp) {
    val people = todo.collaborators
    if (people.isEmpty()) return
    val style = MaterialTheme.typography.labelSmall
    val color = MaterialTheme.colorScheme.onSurfaceVariant
    val measurer = rememberTextMeasurer()
    val density = LocalDensity.current
    // v1.3: collaborator avatars overlap by ~30% of their diameter.
    val overlap = avatarSize * 0.3f
    val step = avatarSize - overlap
    // Text measurement is relatively expensive and the header is composed for every
    // card; cache the few widths this stack can need instead of measuring each time.
    val widths = remember(people.size, avatarSize, density, style) {
        (0..minOf(3, people.size)).associateWith { shown ->
            val cluster = if (shown == 0) 0.dp else avatarSize + step * (shown - 1)
            val hidden = people.size - shown
            val overflow = if (hidden == 0) 0.dp else
                with(density) { measurer.measure("+$hidden", style).size.width.toDp() } + 3.dp
            cluster + overflow
        }
    }
    val shown = (minOf(3, people.size) downTo 0).first { widths.getValue(it) <= available }
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(3.dp),
        modifier = Modifier.clearAndSetSemantics {
            contentDescription = "协作成员：${people.joinToString("、") { it.displayName }}，共 ${todo.members.size} 人"
        }) {
        if (shown > 0) AvatarStack(model, people.take(shown), avatarSize, overlap, ring)
        if (people.size > shown) {
            Text("+${people.size - shown}", style = style, color = color, fontWeight = FontWeight.SemiBold,
                maxLines = 1, softWrap = false)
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

/**
 * Press state shared between a board card/row and the board-level action panel:
 * [highlighted] drives the in-place long-press highlight, and the suppressed tap
 * stops the underlying click from firing when a long press ends.
 * Every interactive area routes its action through [tap], which doubles as the
 * finger-lift signal: a suppressed tap consumes the arm and opens the panel.
 */
@Stable
internal class BoardPressState {
    /** A recognised press stays armed only until this long after the threshold;
     *  older arms are treated as leftovers of a cancelled touch. */
    private val armExpiry = 5_000L

    var highlighted by mutableStateOf(false)
        private set
    private var suppressTap = false
    private var armedAt = 0L
    var onSuppressedTap: (() -> Unit)? = null

    fun arm() {
        highlighted = true
        suppressTap = true
        armedAt = SystemClock.elapsedRealtime()
    }

    fun clear() {
        highlighted = false
        suppressTap = false
    }

    fun tap(action: () -> Unit) {
        if (suppressTap) {
            suppressTap = false
            if (SystemClock.elapsedRealtime() - armedAt < armExpiry) onSuppressedTap?.invoke()
            // Stale arm from a cancelled touch: heal instead of acting.
            else highlighted = false
            return
        }
        action()
    }
}

/** 一次长按要打开的操作面板请求：清单 id 与触发它的按压状态。 */
internal class BoardActionRequest(val todoId: String, val press: BoardPressState)

/**
 * Arms [press] after a 0.5 s hold that never leaves the touch slop. A new touch
 * heals leftovers of a cancelled press before the long press can arm again, so a
 * stale arm can never turn a later ordinary tap into a panel presentation.
 * Nothing is consumed here: the card's own clickable still reports the finger lift
 * through [BoardPressState.tap], and scrolling or a swipe keeps cancelling it.
 */
private fun Modifier.longPressArm(press: BoardPressState, onArmed: () -> Unit): Modifier =
    pointerInput(press) {
        awaitEachGesture {
            val down = awaitFirstDown(requireUnconsumed = false)
            press.clear()
            val interrupted = withTimeoutOrNull(viewConfiguration.longPressTimeoutMillis) {
                var interrupted = false
                while (!interrupted) {
                    val change = awaitPointerEvent().changes.firstOrNull { it.id == down.id }
                    if (change == null || !change.pressed || change.isConsumed ||
                        (change.position - down.position).getDistance() > viewConfiguration.touchSlop) interrupted = true
                }
                true
            }
            if (interrupted == null) {
                press.arm()
                onArmed()
            }
        }
    }

@Composable
internal fun TodoActions(
    model: TodoListViewModel,
    todo: Todo,
    allowSwipe: Boolean = false,
    onRequest: (BoardActionRequest) -> Unit,
    onDelete: (String) -> Unit,
    content: @Composable (Modifier, BoardPressState, Boolean) -> Unit
) {
    val press = remember { BoardPressState() }
    val haptics = LocalHapticFeedback.current
    val currentRequest by rememberUpdatedState(onRequest)
    SideEffect { press.onSuppressedTap = { currentRequest(BoardActionRequest(todo.id, press)) } }
    val target = Modifier
        .fillMaxWidth()
        // TextHandleMove would be a no-op below API 27, so use the platform long-press tick.
        .longPressArm(press) { haptics.performHapticFeedback(HapticFeedbackType.LongPress) }
        // Gated inside the action (not `enabled`) so the touch-up still reports the
        // finger lift to BoardPressState after the long press recognises.
        .clickable { press.tap { if (!model.busy) model.show(todo.id) } }
        .semantics { onLongClick("长按打开菜单") { press.arm(); press.onSuppressedTap?.invoke(); true } }
    SwipeDelete(allowSwipe && model.canDelete(todo.ownerId) && todo.titleVersion != null &&
        !todo.blocked && !model.busy && !model.offline, { onDelete(todo.id) }) { content(target, press, it) }
}

/**
 * 整个看板只有一个操作面板节点：标题、动作与被归档的清单都来自同一个 id，
 * 卡片各自挂菜单时「标题取被按的那张、动作取最先注册的那张」这类错位不再可能。
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun BoardActionPanel(
    model: TodoListViewModel,
    request: BoardActionRequest?,
    dismiss: () -> Unit,
    delete: (String) -> Unit
) {
    if (request == null) return
    val todo = model.todoById(request.todoId)
    ModalBottomSheet(onDismissRequest = dismiss, dragHandle = null, containerColor = Color.Transparent,
        scrimColor = Color(0x4214120E)) {
        Column(Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, bottom = 18.dp)
            .shadow(14.dp, RoundedCornerShape(16.dp)).background(MaterialTheme.colorScheme.surface)) {
            Text(todo?.title.orEmpty() + " · 更多操作", Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp),
                style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
                fontWeight = FontWeight.Bold, maxLines = 2, overflow = TextOverflow.Ellipsis)
            if (todo != null) {
                PanelAction("协作", R.drawable.ic_members) { dismiss(); model.show(request.todoId, members = true) }
                PanelAction(
                    if (todo.archivedByMe) "取消归档" else "归档",
                    R.drawable.ic_archive,
                    // The 「归档」 filter segment and this action must not share a label.
                    spoken = if (todo.archivedByMe) "取消归档这张清单" else "归档这张清单",
                    enabled = !model.busy
                ) { dismiss(); model.archiveById(request.todoId) }
                if (model.canDelete(todo.ownerId) && todo.titleVersion != null) {
                    PanelAction("删除", R.drawable.ic_trash, danger = true,
                        enabled = !todo.blocked && !model.busy && !model.offline) { delete(request.todoId) }
                }
            }
            PanelAction("取消") { dismiss() }
        }
    }
}

@Composable
internal fun PanelAction(label: String, icon: Int? = null, spoken: String = label, danger: Boolean = false,
                        enabled: Boolean = true, action: () -> Unit) {
    val colors = MaterialTheme.colorScheme
    HorizontalDivider(color = colors.outlineVariant)
    Row(Modifier.fillMaxWidth().heightIn(min = 47.dp).clickable(enabled, role = Role.Button, onClick = action)
        .semantics { contentDescription = spoken }.padding(horizontal = 16.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = if (icon == null) Arrangement.Center else Arrangement.spacedBy(10.dp)) {
        val tint = when {
            !enabled -> colors.onSurfaceVariant
            danger -> colors.error
            else -> colors.onSurface
        }
        if (icon != null) Icon(painterResource(icon), null, Modifier.size(17.dp), if (danger) tint else colors.onSurfaceVariant)
        Text(label, color = tint, fontSize = 15.sp, fontWeight = if (icon == null) FontWeight.Bold else FontWeight.Normal)
        if (danger && label == "删除") {
            Spacer(Modifier.weight(1f))
            Text("永久删除", style = MaterialTheme.typography.labelSmall, color = colors.onSurfaceVariant)
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun CreateTodoScreen(model: TodoListViewModel, startShared: Boolean, close: () -> Unit) {
    var title by rememberSaveable { mutableStateOf("") }
    var selectedIds by rememberSaveable { mutableStateOf(arrayListOf<String>()) }
    val chosen = remember { mutableStateMapOf<String, Member>() }
    var picking by rememberSaveable { mutableStateOf(startShared) }
    androidx.compose.runtime.LaunchedEffect(Unit) { if (picking) model.loadRecentCollaborators() }
    var originalIds by rememberSaveable { mutableStateOf(arrayListOf<String>()) }
    var query by rememberSaveable { mutableStateOf("") }
    val recent = model.recentCollaborators
    val dismiss = {
        if (picking) {
            selectedIds = ArrayList(originalIds)
            picking = false
            model.dismissMessage()
        } else if (!model.busy) close()
    }
    BackHandler { if (!model.busy) dismiss() }
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween) {
        TextButton(dismiss, enabled = !model.busy) { Text("取消") }
        Text(if (picking) "最近协作人" else "新建清单", style = MaterialTheme.typography.titleMedium)
        Spacer(Modifier.width(64.dp))
    }
    Column(Modifier.fillMaxSize()) {
        Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            if (picking) {
                Note("先选人，再写标题。只共享这张清单。对方接受邀请后可见。")
                Text("当前协作人", style = MaterialTheme.typography.labelMedium)
                when {
                    recent == null && model.busy -> LinearProgressIndicator(Modifier.fillMaxWidth())
                    recent == null -> TextButton(model::loadRecentCollaborators) { Text("重新加载") }
                    recent.isEmpty() -> Text("暂无最近协作人。先保存个人清单，再按账号或邀请码邀请。")
                    else -> {
                        if (recent.size > 20 || query.isNotEmpty()) {
                            FormField("按名字搜索", query, { query = it })
                        }
                        val matches = recent.filter { it.displayName.contains(query.trim(), ignoreCase = true) }
                        if (matches.isEmpty()) Text("没有找到协作人")
                        matches.forEach { candidate ->
                            val checked = candidate.id in selectedIds
                            Row(Modifier.fillMaxWidth().heightIn(min = 48.dp)
                                .toggleable(checked, role = Role.Checkbox, onValueChange = { select ->
                                    if (select) chosen[candidate.id] = candidate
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
                FilledTonalButton({ selectedIds = arrayListOf(); picking = false }, Modifier.fillMaxWidth(),
                    shape = RoundedCornerShape(10.dp), colors = secondaryActionColors()) { Text("改为仅自己") }
            } else {
                FormField("清单标题", title, { title = it }, hint = "例如，周末采购", enabled = !model.busy)
                HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant)
                Text("共享范围", style = MaterialTheme.typography.labelMedium)
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Icon(painterResource(if (selectedIds.isEmpty()) R.drawable.ic_lock else R.drawable.ic_members), null, Modifier.size(18.dp))
                    Text(if (selectedIds.isEmpty()) "个人" else "单独共享", fontWeight = FontWeight.Bold)
                }
                if (selectedIds.isEmpty()) Text("仅自己可见", style = MaterialTheme.typography.bodySmall)
                OutlinedButton({
                    query = ""
                    originalIds = ArrayList(selectedIds)
                    picking = true
                    model.loadRecentCollaborators()
                }, enabled = !model.busy, shape = RoundedCornerShape(10.dp)) { Text("更改范围") }
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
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
            }
        }
        Button({
            if (picking) picking = false else model.create(title, selectedIds)
        }, Modifier.fillMaxWidth().heightIn(min = 44.dp), shape = RoundedCornerShape(10.dp),
            colors = actionColors(), enabled = !model.busy && (if (picking) selectedIds.isNotEmpty() else title.isNotBlank())) {
            Text(if (picking) "完成 · ${selectedIds.size} 人" else if (selectedIds.isEmpty()) "保存为个人清单" else "保存并邀请 ${selectedIds.size} 人")
        }
    }
}

@Composable
internal fun InvitationsScreen(model: TodoListViewModel, join: () -> Unit, close: () -> Unit) {
    var preview by rememberSaveable { mutableStateOf<String?>(null) }
    val current = model.receivedInvites.firstOrNull { it.id == preview }
    val back = { if (current != null) preview = null else close() }
    BackHandler { if (!model.busy) back() }
    Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
        TextButton(back, Modifier.align(Alignment.CenterStart), enabled = !model.busy) { Text("‹ 返回") }
        Text(if (current == null) "协作邀请" else "确认邀请", style = MaterialTheme.typography.titleMedium)
    }
    if (current != null) {
        Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            Text("单张清单邀请")
            Text(current.title, style = MaterialTheme.typography.titleLarge)
            Text("邀请人 " + current.inviter.displayName)
            current.expiresAt?.let { time ->
                val expiry = SimpleDateFormat("M月d日 HH:mm", Locale.CHINA).format(Date(time))
                Text("$expiry 前有效", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            Note("只共享这张清单的已有及后续内容，不会建立关系。")
            TextButton({ model.respondToInvite(current.id, false) { preview = null } }, Modifier.fillMaxWidth(), enabled = !model.busy) { Text("拒绝邀请", color = MaterialTheme.colorScheme.error) }
            Spacer(Modifier.weight(1f))
            Button({ model.respondToInvite(current.id, true, close) }, Modifier.fillMaxWidth(), colors = actionColors(), enabled = !model.busy, shape = RoundedCornerShape(10.dp)) { Text("仅加入这张清单") }
        }
        return
    }
    Text("收到的邀请", style = MaterialTheme.typography.labelMedium)
    if (model.receivedInvites.isEmpty()) Text("暂无邀请", Modifier.padding(vertical = 12.dp), style = MaterialTheme.typography.bodySmall)
    LazyColumn {
        items(model.receivedInvites, key = { it.id }) { invitation ->
            Row(Modifier.fillMaxWidth().clickable { preview = invitation.id }.padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Icon(painterResource(R.drawable.ic_checklist), null, Modifier.size(30.dp)
                    .background(MaterialTheme.colorScheme.primaryContainer, RoundedCornerShape(9.dp)).padding(6.dp),
                    tint = MaterialTheme.colorScheme.primary)
                Column(Modifier.weight(1f)) {
                    Text(invitation.title)
                    Text("${invitation.inviter.displayName} · 仅此清单 · 待接受", style = MaterialTheme.typography.bodySmall)
                }
                Text("›")
            }
        }
        item { FilledTonalButton(join, Modifier.fillMaxWidth(), shape = RoundedCornerShape(10.dp), colors = secondaryActionColors()) { Text("用邀请码加入") } }
    }
}
