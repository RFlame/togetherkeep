package com.togetherkeep.android.features.todos.presentation

import android.os.SystemClock
import androidx.compose.ui.res.painterResource
import com.togetherkeep.android.R
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Image
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.BasicTextField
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
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.layout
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
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import com.togetherkeep.android.features.todos.domain.Member
import com.togetherkeep.android.features.todos.domain.Todo
import kotlinx.coroutines.withTimeoutOrNull
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.roundToInt

@Composable
internal fun actionColors(): ButtonColors {
    val colors = MaterialTheme.colorScheme
    return ButtonDefaults.buttonColors(
        containerColor = colors.tertiaryContainer,
        contentColor = colors.onTertiaryContainer,
        // 设计稿 `.phone button:disabled { opacity: .55 }`：整组按 55% 叠在纸色上，底色与文字各自取 55%。
        disabledContainerColor = colors.tertiaryContainer.copy(alpha = 0.55f),
        disabledContentColor = colors.onTertiaryContainer.copy(alpha = 0.55f)
    )
}

@Composable
internal fun secondaryActionColors() = ButtonDefaults.filledTonalButtonColors(
    containerColor = MaterialTheme.colorScheme.surfaceContainerLow,
    contentColor = MaterialTheme.colorScheme.onSurface
)

// 设计稿 840 行 `var AVATAR`：头像底色按名字取，映射里没有的名字一律用兜底色 #6e685c。
internal val AVATAR = mapOf(
    "林夏" to Color(0xff426950), "周宁" to Color(0xff6b526b), "陈一" to Color(0xff3b6476),
    "乔一" to Color(0xff81583d), "阿蓝" to Color(0xff476682)
)
private val AVATAR_FALLBACK = Color(0xff6e685c)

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
    val avatarModifier = Modifier.size(size)
        // 设计稿 `.avatars .avatar` 的 box-shadow 画在圆的外侧：布局尺寸仍是 size，描边向外多画 ringWidth。
        .then(if (ring != null) Modifier.drawBehind {
            drawCircle(ring, radius = size.toPx() / 2f + ringWidth.toPx())
        } else Modifier)
        .clip(CircleShape)
        .background(AVATAR[member.displayName] ?: AVATAR_FALLBACK)
    Box(avatarModifier, contentAlignment = Alignment.Center) {
        if (bitmap != null) {
            Image(bitmap.asImageBitmap(), contentDescription = null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
        } else {
            val name = member.displayName
            val initial = name.substring(0, name.offsetByCodePoints(0, 1))
            // 设计稿 avatar()：font-size: round(size × 0.48)，字重 700，行高 1。
            val initialSize = (size.value * 0.48f).roundToInt().sp
            Text(initial, color = Color.White, style = TextStyle(fontSize = initialSize, lineHeight = initialSize,
                fontWeight = FontWeight(700)), maxLines = 1)
        }
    }
}

/**
 * 创建者行：由 [头像] 名字 在 YYYY-MM-DD 创建；创建时间缺失时省略「在 …」。
 * 设计稿 `.creator-line` 是可换行的 flex（间距 4dp），只有名字允许截断（最宽 74dp），
 * 其余片段固定不截断，读屏标签始终是完整文案。
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun CreatorLine(model: TodoListViewModel, todo: Todo, avatarSize: Dp = 14.dp, modifier: Modifier = Modifier) {
    val name = model.creatorName(todo)
    val owner = todo.owner
    val created = todo.createdAt?.let { SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date(it)) }
    val color = MaterialTheme.colorScheme.onSurfaceVariant
    FlowRow(modifier = modifier.clearAndSetSemantics {
        contentDescription = if (created == null) "由 $name 创建" else "由 $name 在 $created 创建"
    }, horizontalArrangement = Arrangement.spacedBy(4.dp), verticalArrangement = Arrangement.spacedBy(4.dp),
        itemVerticalAlignment = Alignment.CenterVertically) {
        Text("由", fontSize = 11.sp, lineHeight = 17.6.sp, letterSpacing = 0.sp, color = color)
        if (owner != null) MemberAvatar(model, owner, avatarSize)
        Text(name, fontSize = 11.sp, lineHeight = 17.6.sp, letterSpacing = 0.sp, color = color,
            fontWeight = FontWeight.Normal, maxLines = 1, overflow = TextOverflow.Ellipsis,
            modifier = Modifier.widthIn(max = 74.dp))
        Text(if (created == null) "创建" else "在 $created 创建", fontSize = 11.sp, lineHeight = 17.6.sp,
            letterSpacing = 0.sp, color = color)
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
 * [highlighted] drives the in-place long-press highlight while the finger is
 * still down, and the suppressed tap stops the underlying click from firing
 * when a long press ends.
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

    /**
     * Opens the panel for a recognised press. 设计稿的操作面板状态下，被按的卡片和列表行
     * 不带按压高亮（高亮只属于手指还按着的那段时间），所以面板一打开高亮就结束。
     */
    fun openPanel() {
        highlighted = false
        onSuppressedTap?.invoke()
    }

    fun tap(action: () -> Unit) {
        if (suppressTap) {
            suppressTap = false
            if (SystemClock.elapsedRealtime() - armedAt < armExpiry) openPanel()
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
        .semantics { onLongClick("长按打开菜单") { press.arm(); press.openPanel(); true } }
    SwipeDelete(allowSwipe && model.canDelete(todo.ownerId) && todo.titleVersion != null &&
        !todo.blocked && !model.busy && !model.offline, { onDelete(todo.id) }, slide = true) { content(target, press, it) }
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
    // 跳过「半屏」锚点：面板上方留了 40dp 透明区给投影，内容超过半屏时默认会停在半屏锚点并把底部裁掉。
    ModalBottomSheet(onDismissRequest = dismiss, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        dragHandle = null, containerColor = Color.Transparent, scrimColor = Color(0x4214120E)) {
        // 设计稿 `.menu`：1dp 描边、圆角 18；Compose 的 border 不占尺寸，内边距按 17dp 还原。
        // 面板上方留 40dp 透明区给投影；最高 85%（约 554dp），超出时在面板里滚动；标题不限行数。
        // 投影要挂在滚动容器外面：挂在 verticalScroll 之后时，上下方向的溢出被滚动容器裁掉，只剩左右两侧。
        Column(Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 40.dp, bottom = 18.dp)) {
            Box(Modifier.fillMaxWidth().menuShadow()) {
                Column(Modifier.fillMaxWidth().heightIn(max = 554.dp).verticalScroll(rememberScrollState())
                    .background(MaterialTheme.colorScheme.surface, RoundedCornerShape(18.dp))
                    .border(1.dp, MaterialTheme.colorScheme.outlineVariant, RoundedCornerShape(18.dp))) {
                    Text(todo?.title.orEmpty() + " · 更多操作", Modifier.fillMaxWidth().padding(start = 17.dp, end = 17.dp, top = 12.dp, bottom = 8.dp),
                        fontSize = 11.5.sp, lineHeight = 18.4.sp, fontWeight = FontWeight(720), letterSpacing = 0.04.em,
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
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
    }
}

/** 设计稿 `.menu button`：1dp 上边线、12px 上下 / 16px 左右内边距（+1px 边框按 17dp 还原）、14.5px；取消项居中、弱化色、600。 */
@Composable
internal fun PanelAction(label: String, icon: Int? = null, spoken: String = label, danger: Boolean = false,
                        enabled: Boolean = true, action: () -> Unit) {
    val colors = MaterialTheme.colorScheme
    // 设计稿 `.phone button:disabled { opacity: .55 }`：禁用时整条（含上边线）用自身颜色 × 0.55，不换成弱化色。
    HorizontalDivider(color = colors.outlineVariant, modifier = Modifier.graphicsLayer { alpha = if (enabled) 1f else 0.55f })
    Row(Modifier.fillMaxWidth().heightIn(min = 47.dp).graphicsLayer { alpha = if (enabled) 1f else 0.55f }
        .clickable(enabled, role = Role.Button, onClick = action)
        .semantics { contentDescription = spoken }.padding(horizontal = 17.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = if (icon == null) Arrangement.Center else Arrangement.spacedBy(10.dp)) {
        val tint = if (danger) colors.error else colors.onSurface
        if (icon != null) Icon(painterResource(icon), null, Modifier.size(17.dp), if (danger) tint else colors.onSurfaceVariant)
        Text(label, color = if (icon == null) colors.onSurfaceVariant else tint, fontSize = 14.5.sp, lineHeight = 23.2.sp,
            letterSpacing = 0.sp, fontWeight = if (icon == null) FontWeight(600) else FontWeight.Normal)
        if (danger && label == "删除") {
            Spacer(Modifier.weight(1f))
            Text("永久删除", fontSize = 11.sp, lineHeight = 17.6.sp, letterSpacing = 0.sp, color = colors.onSurfaceVariant)
        }
    }
}

/** 设计稿的 irreversible 文案：新建清单、最近协作人和清单成员页共用。 */
internal const val IRREVERSIBLE = "只共享这张清单。首次发出邀请或生成码后，永久归为单独共享，即使没人加入也不会转回个人。"

/** 设计稿 `.sheet .group-title`：13px / 720 / 字距 .06em。 */
@Composable
internal fun SheetGroupTitle(text: String) = Text(text, fontSize = 13.sp, lineHeight = 20.8.sp, fontWeight = FontWeight(720),
    letterSpacing = 0.06.em, color = MaterialTheme.colorScheme.onSurfaceVariant)

/** 设计稿 `.commit`：禁用时颜色不变，整按钮 .55 不透明。 */
@Composable
private fun commitColors() = ButtonDefaults.buttonColors(
    containerColor = MaterialTheme.colorScheme.tertiaryContainer,
    contentColor = MaterialTheme.colorScheme.onTertiaryContainer,
    disabledContainerColor = MaterialTheme.colorScheme.tertiaryContainer,
    disabledContentColor = MaterialTheme.colorScheme.onTertiaryContainer
)

/**
 * 抵消宿主左右各 16dp 的内边距：这一页按整页宽排版（提交条的分割线通栏），
 * 上报给宿主的宽度仍是去掉内边距后的可用宽度。
 */
internal fun Modifier.bleedHorizontally(bleed: Dp = 16.dp): Modifier = layout { measurable, constraints ->
    val extra = if (constraints.maxWidth != Constraints.Infinity) bleed.roundToPx() else 0
    val placeable = measurable.measure(constraints.copy(
        minWidth = constraints.minWidth + extra * 2, maxWidth = constraints.maxWidth + extra * 2))
    layout((placeable.width - extra * 2).coerceAtLeast(0), placeable.height) { placeable.place(-extra, 0) }
}

/** 设计稿 `.sheet .field` + `.input`：输入框 42 高、1dp rim、圆角 10、paper 底、14.5px、左右内边距 12（含 1px 边框），聚焦时金色描边。 */
@Composable
private fun CreateTitleField(value: String, change: (String) -> Unit, enabled: Boolean) {
    val colors = MaterialTheme.colorScheme
    val rim = if (isSystemInDarkTheme()) Color(0xff504a3e) else Color(0xffdcd5c6)
    var focused by remember { mutableStateOf(false) }
    BasicTextField(value, change, singleLine = true, enabled = enabled,
        textStyle = TextStyle(fontSize = 14.5.sp, lineHeight = 23.2.sp, letterSpacing = 0.sp, color = colors.onSurface),
        cursorBrush = SolidColor(colors.primary),
        modifier = Modifier.fillMaxWidth().onFocusChanged { focused = it.isFocused }
            .semantics { contentDescription = "清单标题" },
        decorationBox = { inner ->
            Box(Modifier.fillMaxWidth().height(42.dp).background(colors.background, RoundedCornerShape(10.dp))
                .border(if (focused) 2.dp else 1.dp, if (focused) colors.primary else rim, RoundedCornerShape(10.dp))
                .padding(horizontal = 12.dp, vertical = 8.dp), contentAlignment = Alignment.CenterStart) {
                if (value.isEmpty()) Text("例如，周末采购", fontSize = 14.5.sp, lineHeight = 23.2.sp, letterSpacing = 0.sp,
                    color = Color(0xff757575))
                inner()
            }
        })
}

/** 设计稿 `.notice.alert`：danger-fill 底、danger 字，13px / 1.65，内边距 12。 */
@Composable
private fun AlertNotice(text: String) {
    val fill = if (isSystemInDarkTheme()) Color(0xff45251f) else Color(0xfff8e5e0)
    Surface(color = fill, shape = RoundedCornerShape(12.dp)) {
        Text(text, Modifier.fillMaxWidth().padding(12.dp), fontSize = 13.sp, lineHeight = 21.45.sp, letterSpacing = 0.sp,
            color = MaterialTheme.colorScheme.error)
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
    val recent = model.recentCollaborators
    val dismiss = {
        if (picking) {
            selectedIds = ArrayList(originalIds)
            picking = false
            model.dismissMessage()
        } else if (!model.busy) close()
    }
    BackHandler { if (!model.busy) dismiss() }
    val colors = MaterialTheme.colorScheme
    // 「更改范围」「更改人选」都进最近协作人页，已选的人保留；取消时退回进入前的选择。
    val pick = {
        originalIds = ArrayList(selectedIds)
        picking = true
        model.loadRecentCollaborators()
    }
    val inviteeNames = selectedIds.map { id ->
        (chosen[id] ?: recent?.firstOrNull { it.id == id })?.displayName ?: "协作人"
    }
    // 保存失败（invalid_invitee）时被服务端拒绝的账号；提示里优先显示昵称。
    val invalidNames = model.invalidInvitees.map { id ->
        (chosen[id] ?: recent?.firstOrNull { it.id == id })?.displayName ?: id
    }
    Column(Modifier.bleedHorizontally().fillMaxSize()) {
        // 设计稿 `.nav`：整页宽、最小高 46dp、左右内边距 10dp；左上角是「‹ 取消」。
        Box(Modifier.fillMaxWidth().heightIn(min = 46.dp).padding(horizontal = 10.dp), contentAlignment = Alignment.Center) {
            NavTextButton("取消", dismiss, Modifier.align(Alignment.CenterStart), enabled = !model.busy,
                icon = R.drawable.ic_chevron_left)
            // 设计稿里右侧没有按钮时仍占 72dp，标题在左 62dp 与右 72dp 两栏之间居中。
            Text(if (picking) "最近协作人" else "新建清单", Modifier.padding(start = 60.dp, end = 70.dp), textAlign = TextAlign.Center,
                fontSize = 14.sp, lineHeight = 22.4.sp, fontWeight = FontWeight(660), letterSpacing = 0.sp, maxLines = 1,
                overflow = TextOverflow.Ellipsis)
        }
        // 设计稿 `.scroll.sheet`：左右内边距 16dp、顶部 6dp、底部 12dp。
        Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState())
            .padding(start = 16.dp, end = 16.dp, top = 6.dp, bottom = 12.dp)) {
            if (picking) {
                Notice("先选人，再写标题。$IRREVERSIBLE")
                // 设计稿里这个分组排在提示条之后，没有上边线。
                Column(Modifier.fillMaxWidth().padding(top = 12.dp, bottom = 4.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    SheetGroupTitle("当前协作人")
                    when {
                        recent == null && model.busy -> LinearProgressIndicator(Modifier.fillMaxWidth())
                        recent == null -> TextButton(model::loadRecentCollaborators) { Text("重新加载") }
                        recent.isEmpty() -> Text("暂无最近协作人。先保存个人清单，再按账号或邀请码邀请。",
                            fontSize = 12.sp, lineHeight = 20.4.sp, letterSpacing = 0.sp, color = colors.onSurfaceVariant)
                        else -> recent.forEach { candidate ->
                            val checked = candidate.id in selectedIds
                            Row(Modifier.fillMaxWidth().heightIn(min = 44.dp)
                                .toggleable(checked, role = Role.Checkbox, onValueChange = { select ->
                                    if (select) chosen[candidate.id] = candidate else model.clearInvalidInvitee(candidate.id)
                                    selectedIds = ArrayList(if (select) selectedIds + candidate.id else selectedIds - candidate.id)
                                }), verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(9.dp)) {
                                MemberAvatar(model, candidate, 26.dp)
                                Text(candidate.displayName, Modifier.weight(1f), fontSize = 14.sp, lineHeight = 22.4.sp,
                                    letterSpacing = 0.sp, color = colors.onSurface, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                // 设计稿 `.phone [data-input="recent"]`：浏览器原生复选框，20×20、1dp #767676 边线、圆角约 2dp；
                                // 选中态整块金色填充、白色对勾。方块到名字 13dp、到行右边 3dp。
                                // 对勾按设计参考图里原生复选框的形状画成实心多边形（短臂是楔形、长臂端点平直）：
                                // 顶点是 20×20 方块内的坐标，依次为短臂尖、内折点、长臂平头两端、底部尖角、左侧角。
                                Box(Modifier.padding(start = 4.dp, end = 3.dp).size(20.dp)
                                    .background(if (checked) colors.primary else if (isSystemInDarkTheme()) colors.surface else Color.White,
                                        RoundedCornerShape(2.dp))
                                    .border(1.dp, if (checked) colors.primary else Color(0xFF767676), RoundedCornerShape(2.dp)),
                                    contentAlignment = Alignment.Center) {
                                    val mark = if (isSystemInDarkTheme()) colors.background else Color.White
                                    if (checked) Canvas(Modifier.matchParentSize()) {
                                        val u = size.width / 20f
                                        // 逐句写在 Path() 后面：不能用 Path().apply { … close() }，
                                        // 本函数的参数 close 会遮蔽 Path.close()，一画对勾就把页面关掉。
                                        val check = Path()
                                        check.moveTo(5.125f * u, 8.745f * u)
                                        check.lineTo(7.89f * u, 11.51f * u)
                                        check.lineTo(14.7f * u, 3f * u)
                                        check.lineTo(17.33f * u, 5.02f * u)
                                        check.lineTo(8.08f * u, 16.33f * u)
                                        check.lineTo(2.81f * u, 11.06f * u)
                                        check.close()
                                        drawPath(check, mark)
                                    }
                                }
                            }
                        }
                    }
                }
                Spacer(Modifier.height(8.dp))
                // 设计稿 `.ghost`：整宽 44 高、圆角 12、subtle 底、13.5px / 650。ExactSize 关掉 Material 的 48dp 最小触控扩展。
                ExactSize {
                    FilledTonalButton({ selectedIds = arrayListOf(); chosen.clear(); picking = false },
                        Modifier.fillMaxWidth().height(44.dp), shape = RoundedCornerShape(12.dp), colors = secondaryActionColors()) {
                        Text("改为仅自己", fontSize = 13.5.sp, lineHeight = 20.sp, fontWeight = FontWeight(650), letterSpacing = 0.sp)
                    }
                }
            } else {
                // 分组 1：无标题、无上边线；设计稿里标签就是 `.field` 本身，13px 墨色常规字重。
                Column(Modifier.fillMaxWidth().padding(top = 12.dp, bottom = 4.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text("清单标题", fontSize = 13.sp, lineHeight = 20.8.sp, letterSpacing = 0.sp, color = colors.onSurface)
                    CreateTitleField(title, { title = it }, enabled = !model.busy)
                }
                Spacer(Modifier.height(8.dp))
                // 设计稿 `note(d.warning, "alert")`：标题分组之后、共享范围分组之前。
                if (invalidNames.isNotEmpty()) {
                    AlertNotice("${invalidNames.joinToString("、")} 不可用，请重新选择人选。")
                    Spacer(Modifier.height(6.dp))
                }
                HorizontalDivider(color = colors.outlineVariant)
                // 分组 2：带上边线。
                Column(Modifier.fillMaxWidth().padding(top = 12.dp, bottom = 4.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    SheetGroupTitle("共享范围")
                    // 设计稿 `.scope-head`：30×30 的 subtle 方块 + 17dp 图标，右侧标题 16px 粗体、副标题 12px。
                    Row(Modifier.fillMaxWidth().padding(vertical = 10.dp), verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Box(Modifier.size(30.dp).background(colors.surfaceContainerLow, RoundedCornerShape(9.dp)),
                            contentAlignment = Alignment.Center) {
                            Icon(painterResource(if (selectedIds.isEmpty()) R.drawable.ic_lock else R.drawable.ic_members), null,
                                Modifier.size(17.dp), colors.onSurfaceVariant)
                        }
                        Column(Modifier.weight(1f)) {
                            Text(if (selectedIds.isEmpty()) "个人" else "单独共享", fontSize = 16.sp, lineHeight = 23.2.sp,
                                fontWeight = FontWeight.Bold, letterSpacing = 0.sp, color = colors.onSurface)
                            Text(if (selectedIds.isEmpty()) "仅自己可见" else "逐张邀请，接受后仅共享该张",
                                Modifier.padding(top = 3.dp), fontSize = 12.sp, lineHeight = 18.6.sp, letterSpacing = 0.sp,
                                color = colors.onSurfaceVariant)
                        }
                    }
                    if (selectedIds.isNotEmpty()) Notice("将邀请 ${inviteeNames.joinToString("、")}。$IRREVERSIBLE")
                    // 设计稿 `.actions`：间距 8dp、可换行。
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        MiniButton("更改范围", pick, enabled = !model.busy)
                        if (selectedIds.isNotEmpty()) MiniButton("更改人选", pick, enabled = !model.busy)
                    }
                }
            }
        }
        // 设计稿 `.detail-foot`：在滚动内容之外，通栏 1dp 上边线（画在内容上沿之上 1dp），上 8 / 左右 16；按钮 44 高、圆角 13。
        val line = colors.outlineVariant
        val canSubmit = if (picking) selectedIds.isNotEmpty() else title.trim().isNotEmpty()
        Column(Modifier.fillMaxWidth().drawBehind {
            drawRect(line, topLeft = Offset(0f, -1.dp.toPx()), size = Size(size.width, 1.dp.toPx()))
        }.padding(start = 16.dp, end = 16.dp, top = 8.dp)) {
            ExactSize {
                Button({
                    if (picking) picking = false else model.create(title, selectedIds)
                }, Modifier.fillMaxWidth().height(44.dp).graphicsLayer { alpha = if (canSubmit && !model.busy) 1f else 0.55f },
                    shape = RoundedCornerShape(13.dp), colors = commitColors(), enabled = canSubmit && !model.busy,
                    contentPadding = PaddingValues(10.dp)) {
                    Text(when {
                        picking -> "完成 · ${selectedIds.size} 人"
                        selectedIds.isEmpty() -> "保存为个人清单"
                        else -> "保存并发出邀请"
                    }, fontSize = 14.sp, lineHeight = 22.4.sp, fontWeight = FontWeight(680), letterSpacing = 0.sp)
                }
            }
        }
    }
}

/** 邀请确认页的导航栏：左上角「返回」，居中标题。定向邀请与邀请码核对共用。 */
@Composable
internal fun InviteNav(title: String, enabled: Boolean, back: () -> Unit) {
    Box(Modifier.fillMaxWidth().heightIn(min = 46.dp), contentAlignment = Alignment.Center) {
        NavTextButton("返回", back, Modifier.align(Alignment.CenterStart).offset(x = (-6).dp), enabled, R.drawable.ic_chevron_left)
        // 设计稿里右侧没有按钮时仍占 72dp，标题在左 62dp 与右 72dp 两栏之间居中。
        Text(title, Modifier.padding(start = 60.dp, end = 70.dp), textAlign = TextAlign.Center, fontSize = 14.sp,
            lineHeight = 22.4.sp, fontWeight = FontWeight(660), letterSpacing = 0.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/** 「确认邀请」页：只展示清单标题、邀请人、到期时间和共享范围说明，不展示成员、事项和记录。 */
@Composable
internal fun InviteConfirm(title: String, inviter: String, expiresAt: Long?, enabled: Boolean,
                           decline: () -> Unit, accept: () -> Unit) {
    val colors = MaterialTheme.colorScheme
    Column(Modifier.fillMaxSize()) {
        // 设计稿 `.scroll.sheet`：6dp 上内边距；分组 12dp 上内边距、8dp 间距。
        Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(top = 6.dp)) {
            Column(Modifier.fillMaxWidth().padding(top = 12.dp, bottom = 4.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("单张清单邀请", fontSize = 13.sp, lineHeight = 20.8.sp, fontWeight = FontWeight(720), letterSpacing = 0.06.em,
                    color = colors.onSurfaceVariant)
                // 设计稿 h2 行高 27.3px，小于字体的自然行高，用 exactLineHeight 还原。
                var titleLines by remember(title) { mutableIntStateOf(0) }
                Text(title, Modifier.exactLineHeight(titleLines, 27.3.sp), fontSize = 21.sp, lineHeight = 27.3.sp,
                    fontWeight = FontWeight(740), letterSpacing = (-0.015).em, onTextLayout = { titleLines = it.lineCount })
                Text("邀请人 " + inviter, fontSize = 15.sp, lineHeight = 24.sp, letterSpacing = 0.sp)
                // 设计稿 previewView：到期提示永远渲染，没有到期时间时用兜底文案「明天 10:00」。
                val expiry = expiresAt?.let { SimpleDateFormat("M月d日 HH:mm", Locale.CHINA).format(Date(it)) } ?: "明天 10:00"
                Text("$expiry 前有效", fontSize = 12.sp, lineHeight = 20.4.sp, letterSpacing = 0.sp,
                    color = colors.onSurfaceVariant)
                Notice("只共享这张清单的已有及后续内容，不会建立关系。")
                // 设计稿 `.linkbtn.danger`：无底色，12.5px / 620，手机规则下最小高 44dp。
                ExactSize {
                    TextButton(decline, Modifier.fillMaxWidth().defaultMinSize(minHeight = 44.dp), enabled = enabled,
                        contentPadding = PaddingValues(0.dp)) {
                        Text("拒绝邀请", fontSize = 12.5.sp, lineHeight = 20.sp, fontWeight = FontWeight(620), letterSpacing = 0.sp,
                            color = colors.error)
                    }
                }
            }
        }
        // 设计稿 `.detail-foot`：通栏上边线（画在内容上沿之上 1dp）+ 8dp 上内边距；提交按钮 44dp 高、圆角 13dp。
        // 页面宿主左右已有 16dp 内边距，边线向两侧各延伸 16dp 画满屏宽。
        val line = colors.outlineVariant
        Column(Modifier.fillMaxWidth().drawBehind {
            drawRect(line, topLeft = Offset(-16.dp.toPx(), -1.dp.toPx()), size = Size(size.width + 32.dp.toPx(), 1.dp.toPx()))
        }.padding(top = 8.dp)) {
            ExactSize {
                Button(accept, Modifier.fillMaxWidth().defaultMinSize(minHeight = 44.dp), colors = actionColors(), enabled = enabled,
                    shape = RoundedCornerShape(13.dp), contentPadding = PaddingValues(10.dp)) {
                    Text("仅加入这张清单", fontSize = 14.sp, lineHeight = 22.4.sp, fontWeight = FontWeight(680), letterSpacing = 0.sp)
                }
            }
        }
    }
}

@Composable
internal fun InvitationsScreen(model: TodoListViewModel, join: () -> Unit, close: () -> Unit) {
    var preview by rememberSaveable { mutableStateOf<String?>(null) }
    val current = model.receivedInvites.firstOrNull { it.id == preview }
    val back = { if (current != null) preview = null else close() }
    BackHandler { if (!model.busy) back() }
    val colors = MaterialTheme.colorScheme
    InviteNav(if (current == null) "协作邀请" else "确认邀请", !model.busy, back)
    if (current != null) {
        InviteConfirm(current.title, current.inviter.displayName, current.expiresAt, !model.busy,
            decline = { model.respondToInvite(current.id, false) { preview = null } },
            accept = { model.respondToInvite(current.id, true, close) })
        return
    }
    // 设计稿 `.scroll.sheet`：顶部 6dp；第一组没有上边线，12dp 上内边距 + 8dp 间距。
    Column(Modifier.fillMaxSize().padding(top = 6.dp).verticalScroll(rememberScrollState())) {
        Column(Modifier.fillMaxWidth().padding(top = 12.dp, bottom = 4.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            SheetGroupTitle("收到的邀请")
            if (model.receivedInvites.isEmpty()) Text("暂无邀请", fontSize = 12.sp, lineHeight = 20.4.sp,
                letterSpacing = 0.sp, color = colors.onSurfaceVariant)
            model.receivedInvites.forEach { invitation ->
                // 设计稿 `.scope-head`：30×30 金底方块 + 17dp 图标，标题 16px 粗体、副标题 12px，右侧 14dp 箭头。
                Row(Modifier.fillMaxWidth().clickable { preview = invitation.id }.padding(vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    // 设计稿 `.tile .ic` 是 17×17，在 30dp 方块里居中。
                    Icon(painterResource(R.drawable.ic_checklist), null, Modifier.size(30.dp)
                        .background(colors.primaryContainer, RoundedCornerShape(9.dp)).padding(6.5.dp), tint = colors.primary)
                    Column(Modifier.weight(1f)) {
                        Text(invitation.title, fontSize = 16.sp, lineHeight = 23.2.sp, fontWeight = FontWeight.Bold,
                            letterSpacing = 0.sp, color = colors.onSurface)
                        Text("${invitation.inviter.displayName} · 仅此清单 · 待接受", Modifier.padding(top = 3.dp),
                            fontSize = 12.sp, lineHeight = 18.6.sp, letterSpacing = 0.sp, color = colors.onSurfaceVariant)
                    }
                    Icon(painterResource(R.drawable.ic_chevron_right), null, Modifier.size(14.dp), colors.onSurfaceVariant)
                }
            }
        }
        // 设计稿 `.ghost`：44dp 高、圆角 12、subtle 底、13.5px / 650。
        ExactSize {
            Button(join, Modifier.fillMaxWidth().padding(top = 8.dp).defaultMinSize(minHeight = 44.dp),
                shape = RoundedCornerShape(12.dp), colors = secondaryActionColors(),
                contentPadding = PaddingValues(horizontal = 16.dp)) {
                Text("用邀请码加入", fontSize = 13.5.sp, lineHeight = 21.6.sp, fontWeight = FontWeight(650), letterSpacing = 0.sp)
            }
        }
    }
}
