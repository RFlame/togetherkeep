import { ColorMetrics, window } from '@kit.ArkUI'
import { pasteboard } from '@kit.BasicServicesKit'
import { InviteScanner } from './InviteScanner'
import { photoAccessHelper } from '@kit.MediaLibraryKit'
import { vibrator } from '@kit.SensorServiceKit'
import { common } from '@kit.AbilityKit'
import { systemShare } from '@kit.ShareKit'
import { inviteQrPayload } from '../domain/InviteQRCode'
import { CheckRecord, DirectedInvitation, Gender, IncomingInvitation, Item, RecentCollaborator, Todo, User } from '../domain/TodoRepository'
import { actionLabel, recordTime, PREVIEW_LIMIT, TodoListModel } from './TodoListModel'
import { loadAvatarImage } from './AvatarImage'
import { CollaboratorStack, CreatorLine, MemberAvatar } from './CollaborationLine'

// 设计稿 `.phone button:disabled { opacity: .55 }`：ArkUI 的 enabled(false) 会在系统禁用态上再乘 0.4，
// 所以按钮统一用透明度 .55 + 命中拦截（K3），点击回调里再守卫一次。
@Extend(Button)
function paperDisabled(on: boolean) {
  .opacity(on ? 1 : 0.55)
  .hitTestBehavior(on ? HitTestMode.Default : HitTestMode.None)
}

const WATERFALL_GAP = 8
const TODO_MENU_HINT = '长按打开菜单'
const CARD_PADDING = 10
// The title keeps this much of its row before collaborator faces are dropped.
const TITLE_RESERVE = 64
// A recognised press stays armed only until this long after the threshold;
// older arms are treated as leftovers of a cancelled touch.
const ARM_EXPIRY = 5000
// Checkbox sizes travel together: the drawn circle and the hit area around it.
interface CheckMetrics { visual: number; hit: number }
// 设计 .check .mark：视觉 19×19、描边 1.4；.phone .check 点击区 44×44（卡片预览与详情行同一规格）。
const CARD_CHECK: CheckMetrics = { visual: 19, hit: 44 }
const DETAIL_CHECK: CheckMetrics = { visual: 19, hit: 44 }
// 设计稿的 irreversible 文案：成员页、选人页和新建页共用同一句。
const IRREVERSIBLE = '只共享这张清单。首次发出邀请或生成码后，永久归为单独共享，即使没人加入也不会转回个人。'

function creationDate(createdAt: number | null | undefined): string {
  if (typeof createdAt !== 'number' || !Number.isFinite(createdAt)) return ''
  const date = new Date(createdAt)
  return String(date.getFullYear()).padStart(4, '0') + '-' +
    String(date.getMonth() + 1).padStart(2, '0') + '-' + String(date.getDate()).padStart(2, '0')
}

function creationTime(createdAt: number | null | undefined): string {
  if (typeof createdAt !== 'number' || !Number.isFinite(createdAt)) return '创建时间未知'
  const date = new Date(createdAt)
  return (date.getMonth() + 1) + '月' + date.getDate() + '日 ' +
    String(date.getHours()).padStart(2, '0') + ':' + String(date.getMinutes()).padStart(2, '0')
}

// 设计稿 i-check（viewBox 24，描边 1.7，圆头圆角）缩到 11×11 后的两条线段：M5 12.5 L9.5 17 L19 7。
const CHECK_A: number[] = [5 * 11 / 24, 12.5 * 11 / 24]
const CHECK_B: number[] = [9.5 * 11 / 24, 17 * 11 / 24]
const CHECK_C: number[] = [19 * 11 / 24, 7 * 11 / 24]
const CHECK_STROKE: number = 1.7 * 11 / 24

// 一条圆头线段的轮廓（两端的半圆各 8 段）。Path 的 commands 在这个 SDK 里会被按组件尺寸重新映射
// （实测 11×11 的 Path 把 6.4×4.6 的折线画成了约 7.5×9），所以对勾用 Polygon 的填充轮廓来画。
function checkCapsule(from: number[], to: number[], radius: number): number[][] {
  const dx = to[0] - from[0]
  const dy = to[1] - from[1]
  const len = Math.sqrt(dx * dx + dy * dy)
  const ux = dx / len
  const uy = dy / len
  const nx = -uy
  const ny = ux
  const points: number[][] = []
  const steps = 8
  for (let i = 0; i <= steps; i++) {
    const t = Math.PI * i / steps
    const along = Math.sin(t) * radius
    const across = Math.cos(t) * radius
    points.push([to[0] + nx * across + ux * along, to[1] + ny * across + uy * along])
  }
  for (let i = 0; i <= steps; i++) {
    const t = Math.PI * i / steps
    const along = Math.sin(t) * radius
    const across = Math.cos(t) * radius
    points.push([from[0] - nx * across - ux * along, from[1] - ny * across - uy * along])
  }
  return points
}

const CHECK_SHORT_LEG: number[][] = checkCapsule(CHECK_A, CHECK_B, CHECK_STROKE / 2)
const CHECK_LONG_LEG: number[][] = checkCapsule(CHECK_B, CHECK_C, CHECK_STROKE / 2)

const BOARD_CONTROL_GAP = 8

@ComponentV2
struct BoardControls {
  @Require @Param model: TodoListModel
  @Event relation: () => void = () => {}

  // 与 TodoListScreen.iconTint 相同：保留描边图标的透明中心，只换颜色。
  private plusTint(): ColorFilter {
    const color = ColorMetrics.resourceColor($r('app.color.accent'))
    return new ColorFilter([
      0, 0, 0, color.red / 255, 0,
      0, 0, 0, color.green / 255, 0,
      0, 0, 0, color.blue / 255, 0,
      0, 0, 0, 1, 0
    ])
  }

  build() {
    Column({ space: 6 }) {
      // 设计 .segment：内边距 3、间距 2、圆角 12；按钮 44 高、左右内边距 2、12px/620（Bold）、未选 muted、选中 raised + ink（无阴影）。
      Row({ space: 2 }) {
        ForEach(['全部', '个人', '关系', '协作', '归档'], (tab: string) => {
          Button(tab === '协作' ? '单独共享' : tab, { type: ButtonType.Normal }).padding({ left: 2, right: 2 })
            .flexGrow(1).height(44).fontSize(12).fontWeight(FontWeight.Bold).borderRadius(9)
            .fontColor(this.model.filter === tab ? $r('app.color.ink') : $r('app.color.collaboration_ink'))
            .backgroundColor(this.model.filter === tab ? $r('app.color.panel') : Color.Transparent)
            .accessibilitySelected(this.model.filter === tab).paperDisabled(!this.model.busy)
            // The 「归档」 filter and the 「归档」 panel action must not share a label.
            .accessibilityText('筛选 ' + (tab === '协作' ? '单独共享' : tab))
            .onClick(() => { if (this.model.busy) return; if (tab === '关系') this.relation(); else this.model.filter = tab })
        })
      }.padding(3).borderRadius(12).backgroundColor($r('app.color.collaboration_tint'))
        .width('100%')
      if (this.model.todos.length || this.model.filter !== '全部') {
        Row() {
          // 设计 .tools .linkbtn：18 的加号图标 + 12.5px/620 金色文字，无底色。
          Button({ type: ButtonType.Normal }) {
            Row({ space: 4 }) {
              Image($r('app.media.ic_plus')).width(18).height(18).colorFilter(this.plusTint())
              Text('建立关系').fontSize(12.5).fontWeight(FontWeight.Bold).lineHeight(20).halfLeading(true)
                .fontColor($r('app.color.accent'))
            }
          }.height(44).padding(0).backgroundColor(Color.Transparent).accessibilityText('建立关系')
            .onClick(() => { this.relation() })
          Blank()
          // 设计 harmony 变体 .layout：只有文字、没有底槽；选中 = 金色文字 + 金色填充。
          Row({ space: 4 }) {
            ForEach(['瀑布流', '列表'], (mode: string) => {
              Button({ type: ButtonType.Normal }) {
                Row({ space: 4 }) {
                  Text(mode).fontSize(12).fontWeight(FontWeight.Bold).lineHeight(19.2).halfLeading(true)
                    .fontColor(this.model.cards === (mode === '瀑布流') ? $r('app.color.accent') : $r('app.color.collaboration_ink'))
                }
              }.constraintSize({ minWidth: 44, minHeight: 44 }).padding({ left: 7, right: 7 }).borderRadius(9)
                .accessibilityText(mode)
                .backgroundColor(this.model.cards === (mode === '瀑布流') ? $r('app.color.collaboration_banner') : Color.Transparent)
                .accessibilitySelected(this.model.cards === (mode === '瀑布流')).paperDisabled(!this.model.busy)
                .onClick(() => { if (!this.model.busy) this.model.selectMode(mode === '瀑布流') })
            })
          }
        }.width('100%').margin({ bottom: 6 })
      }
    }.width('100%')
  }
}

@ComponentV2
export struct TodoListScreen {
  @Local waterfallColumns: string = '1fr 1fr'
  @Local waterfallItemWidth: number = 0
  @Require @Param model: TodoListModel
  @Local name: string = ''
  @Local password: string = ''
  @Local address: string = ''
  @Local reveal: string = ''
  @Local panel: string = ''
  @Local deletingList: string = ''
  @Local deletingItem: string = ''
  @Local previewId: string = ''
  @Local register: boolean = false
  @Local input: string = ''
  @Local inviteUsername: string = ''
  @Local revisingConflict: boolean = false
  @Local hiddenInvite: string = ''
  @Local choosingAvatar: boolean = false
  @Local listWidth: number = 0
  // The card/row highlighted by a recognised long press, and the one whose panel is open.
  @Local pressedId: string = ''
  @Local menuId: string = ''
  private armedAt: number = 0
  private avatarRequest: number = 0
  private joinInput: TextInputController = new TextInputController()

  aboutToAppear(): void {
    this.address = this.model.endpoint
    // 整页浮层（early / wrong）打开时，系统返回键只关这一页，不动底下的 board / detail。
    this.model.backHandler = () => this.closeFullPage()
  }

  aboutToDisappear(): void {
    this.model.backHandler = null
  }

  // 设计稿 early / wrong 是整页（.nav + .scroll.sheet），不是底部浮层。
  private fullPagePanel(): boolean {
    return this.panel === '统一切换前' || this.panel === '建错地方了？'
  }

  private closeFullPage(): boolean {
    if (!this.fullPagePanel()) return false
    this.panel = ''
    return true
  }

  @Monitor('model.selected', 'model.page')
  resetInviteForm(): void {
    if (this.model.page !== 'board') this.closeBoardMenu()
    // 整页浮层只属于 board / detail：页面切走时一并收起（原先由 bindSheet 的 onDisappear 负责）。
    if (this.model.page !== 'board' && this.model.page !== 'detail') this.closeFullPage()
    if (this.model.page !== 'members') {
      this.inviteUsername = ''
    }
    if (this.model.page !== 'editor') this.revisingConflict = false
  }

  @Monitor('model.toastId')
  showModelToast(): void {
    const message = this.model.toast
    if (!message) return
    try { this.getUIContext().getPromptAction().showToast({ message: message, duration: 2000 }) } catch (_) {}
  }

  private async chooseAvatar(): Promise<void> {
    if (this.choosingAvatar || this.model.busy) return
    const request = ++this.avatarRequest
    this.choosingAvatar = true
    this.model.error = ''
    try {
      const picker = new photoAccessHelper.PhotoViewPicker()
      const result = await picker.select({
        MIMEType: photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE, maxSelectNumber: 1
      })
      if (request !== this.avatarRequest || this.model.page !== 'profile' || !result.photoUris.length) return
      const avatar = await loadAvatarImage(result.photoUris[0])
      if (request === this.avatarRequest && this.model.page === 'profile') this.model.profileAvatar = avatar
    } catch (error) {
      if (request === this.avatarRequest && this.model.page === 'profile') {
        this.model.error = (error as Error).message || '无法读取所选图片'
      }
    } finally {
      if (request === this.avatarRequest) this.choosingAvatar = false
    }
  }

  private genderLabel(gender: Gender): string {
    if (gender === 'male') return '男'
    if (gender === 'female') return '女'
    if (gender === 'other') return '其他'
    return '未填写'
  }

  @Builder
  avatar(value: () => string | null, name: string, label: string = '本人头像') {
    if (value()) {
      Image(value() ?? '').width(72).height(72).borderRadius(36).objectFit(ImageFit.Cover).accessibilityText(label)
    } else {
      // 设计稿 .avatar：底色固定 #6e685c、字纯白、字号 round(72×0.48)=35，深浅色一致。
      Text(Array.from(name.trim() || '未')[0]).width(72).height(72).borderRadius(36).backgroundColor('#6E685C')
        .fontSize(35).lineHeight(35).halfLeading(true).fontWeight(FontWeight.Bold).fontColor(Color.White).textAlign(TextAlign.Center).accessibilityText(label)
    }
  }

  @Builder
  profileEditor() {
    // 导航在滚动区之外（pageNav）；这里只有正文，页面外层的 12 间距不应漏进正文。
    Column({ space: 0 }) {
      // 设计稿 .profile-head：上 24 下 16、居中、元素间距 8。
      Column({ space: 8 }) {
        this.avatar(() => this.model.profileAvatar, this.model.profileName)
        // 设计稿 .mini：paper 底、ink 字、1px line 描边、圆角 10、12.5px/620（设备上用 Bold）；不在 .actions 里，左右只留 6。
        Button('更换头像', { type: ButtonType.Normal }).height(44).borderRadius(10)
          .backgroundColor($r('app.color.paper')).border({ width: 1, color: $r('app.color.line'), radius: 10 })
          .fontColor($r('app.color.ink')).fontSize(12.5).fontWeight(FontWeight.Bold).padding({ left: 6, right: 6 })
          .paperDisabled(!this.model.busy && !this.choosingAvatar).onClick(() => { if (!this.model.busy && !this.choosingAvatar) this.chooseAvatar() })
        if (this.model.profileAvatar) {
          this.linkButton('移除头像', () => { this.model.profileAvatar = null }, true)
        }
      }.width('100%').alignItems(HorizontalAlign.Center).padding({ top: 24, bottom: 16 })
      Divider().strokeWidth(1).width('100%').color($r('app.color.line'))
      // 设计稿 .group：1px 上边线、上 12 下 4、元素间距 8。
      Column({ space: 8 }) {
        // 设计稿 .field：12px/680 说明（设备上用 Bold）+ 42 高输入框（1px rim、圆角 10、14.5px、paper 底、左右内边距 11）。
        Column({ space: 6 }) {
          Text('昵称').fontSize(12).fontWeight(FontWeight.Bold).lineHeight(19.2).halfLeading(true).fontColor($r('app.color.secondary_ink'))
          TextInput({ text: this.model.profileName }).maxLength(40).height(42).borderRadius(10).fontSize(14.5)
            .padding({ left: 11, right: 11 }).fontColor($r('app.color.ink')).backgroundColor($r('app.color.paper'))
            .border({ width: 1, color: $r('app.color.input_line') })
            .onChange((name: string) => { this.model.profileName = name })
        }.width('100%').alignItems(HorizontalAlign.Start)
        this.groupTitle('性别')
        Row({ space: 2 }) {
          this.genderOption(null)
          this.genderOption('female')
          this.genderOption('male')
          if (this.model.profileGender === 'other') { this.genderOption('other') }
        }.width('100%').padding(3).borderRadius(12).backgroundColor($r('app.color.collaboration_tint'))
      }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: 12, bottom: 4 })
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  genderOption(gender: Gender) {
    // 设计稿 .segment button：先按内容定宽再等分余量（flex:auto），12px/620（设备上用 Bold），未选 muted、选中 ink。
    Button(this.genderLabel(gender), { type: ButtonType.Normal }).flexGrow(1).height(44).fontSize(12)
      .fontWeight(FontWeight.Bold).padding({ left: 2, right: 2 })
      .backgroundColor(this.model.profileGender === gender ? $r('app.color.panel') : Color.Transparent)
      .borderRadius(9).fontColor(this.model.profileGender === gender ? $r('app.color.ink') : $r('app.color.secondary_ink'))
      .onClick(() => { this.model.profileGender = gender })
  }

  @Builder
  action(label: string | (() => string), click: () => void, primary: boolean = false,
    enabled: () => boolean = () => true) {
    Button(typeof label === 'string' ? label : label(), { type: ButtonType.Normal }).borderRadius(10)
      .fontColor(primary ? $r('app.color.strong_ink') : $r('app.color.accent'))
      .backgroundColor(primary ? $r('app.color.action') : $r('app.color.tint'))
      .fontSize(14).fontWeight(FontWeight.Medium).height(44).constraintSize({ minWidth: 44 })
      .padding({ left: 12, right: 12 }).paperDisabled(enabled() && !this.model.busy)
      .onClick(() => { if (enabled() && !this.model.busy) click() })
  }

  @Builder
  outlinedAction(label: string, click: () => void, enabled: () => boolean = () => true) {
    Button(label, { type: ButtonType.Normal }).height(44).borderRadius(10)
      .backgroundColor(Color.Transparent).border({ width: 1, color: $r('app.color.line'), radius: 10 })
      .fontColor($r('app.color.accent')).fontSize(14).padding({ left: 12, right: 12 })
      .paperDisabled(enabled() && !this.model.busy).onClick(() => { if (enabled() && !this.model.busy) click() })
  }

  @Builder
  heading(value: string) {
    Text(value).fontSize(27).lineHeight(31.05).halfLeading(true).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
      .width('100%').maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis })
  }

  @Builder
  small(value: string, lineHeight: number = 19.2, size: number = 12) {
    // 行盒按承载它的设计元素框给（.hint 17.8 / .who 18.4 / .card-empty 19.2 / .progress 20 …）；
    // 字号按设计给（.who / .peek / .hint 11.5、.progress 12.5、.banner small 11），默认 12 不动其它调用点。
    Text(value).fontSize(size).lineHeight(lineHeight).halfLeading(true).fontColor($r('app.color.secondary_ink'))
  }

  @Builder
  notice(value: string) {
    Text(value).fontSize(13).lineHeight(21.5).halfLeading(true).fontColor($r('app.color.accent')).width('100%').padding(12)
      .backgroundColor($r('app.color.tint')).borderRadius(12).margin({ top: 6, bottom: 6 })
  }

  @Builder
  backbar(title: string) {
    Row({ space: 12 }) {
      this.action('‹ 返回', () => { this.model.back() })
      Text(title).fontSize(17).lineHeight(27.2).halfLeading(true).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
    }.width('100%')
  }

  // Preserve the transparent centers of the prototype's stroke-only SVGs.
  private iconTint(resource: Resource): ColorFilter {
    const color = ColorMetrics.resourceColor(resource)
    return new ColorFilter([
      0, 0, 0, color.red / 255, 0,
      0, 0, 0, color.green / 255, 0,
      0, 0, 0, color.blue / 255, 0,
      0, 0, 0, 1, 0
    ])
  }

  @Builder
  icon(source: Resource, size: number, color: Resource) {
    Image(source).width(size).height(size).colorFilter(this.iconTint(color)).accessibilityLevel('no').flexShrink(0)
  }

  // 设计稿 .nav .text：透明底、金色 13px/650，手机内最小 44×44，文案贴内容起点；禁用时 muted + 透明度 .55。
  // 系统禁用态会再叠一层 0.4 透明度，所以这里不用 enabled(false)，改为命中拦截 + 点击兜底。
  @Builder
  navText(label: string, click: () => void, enabled: () => boolean = () => true) {
    Button({ type: ButtonType.Normal }) {
      Row() {
        Text(label).fontSize(13).fontWeight(FontWeight.Bold).lineHeight(20.8).halfLeading(true)
          .fontColor(enabled() ? $r('app.color.accent') : $r('app.color.secondary_ink'))
      }.constraintSize({ minWidth: 32 })
    }.height(44).constraintSize({ minWidth: 44 })
      .padding({ left: 6, right: 6 }).borderRadius(9).backgroundColor(Color.Transparent)
      .accessibilityText(label)
      .opacity(enabled() && !this.model.busy ? 1 : 0.55)
      .hitTestBehavior(enabled() && !this.model.busy ? HitTestMode.Default : HitTestMode.None)
      .onClick(() => { if (enabled() && !this.model.busy) click() })
  }

  // 设计稿 .nav：左栏最小 62、右栏最小 62（为空时 72），中间栏 14px/660 居中标题；手机内文字按钮最小 44×44。
  // 整栏比页面内容左右各外扩 6 以贴合设计稿的 10px 边距；alignSelf 避免在居中对齐的父 Column 里被二次偏移。
  @Builder
  centeredBar(title: string | (() => string), back: string, submit: string = '', action: () => void = () => {},
    enabled: () => boolean = () => true, backAction: () => void = () => { this.model.back() }) {
    Row({ space: 4 }) {
      Row() {
        this.navText(back, backAction)
      }.constraintSize({ minWidth: 62 })
      Text(typeof title === 'string' ? title : title()).layoutWeight(1).textAlign(TextAlign.Center).maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis }).fontSize(14).fontWeight(FontWeight.Bold).lineHeight(22.4).halfLeading(true)
        .fontColor($r('app.color.ink'))
      Row() {
        if (submit) { this.navText(submit, action, enabled) }
      }.constraintSize({ minWidth: submit ? 62 : 72 }).justifyContent(FlexAlign.End)
    }.width('calc(100% + 12vp)').margin({ left: -6 }).alignSelf(ItemAlign.Start).height(46)
  }

  // 设计稿 .nav .text（左栏带尖角）：18 尖角 + 3 间距 + 13px/650 金色文案，手机内最小 44×44。
  // K3：不用 enabled(false)（系统会再乘 0.4），改为弱化色 + 透明度 .55 + 命中拦截 + 点击守卫。
  @Builder
  navBack(label: string, click: () => void) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 3 }) {
        Image($r('app.media.ic_chevron_left')).width(18).height(18).flexShrink(0).accessibilityLevel('no')
          .colorFilter(this.iconTint(this.model.busy ? $r('app.color.secondary_ink') : $r('app.color.accent')))
        Text(label).fontSize(13).fontWeight(FontWeight.Bold).lineHeight(20.8).halfLeading(true)
          .fontColor(this.model.busy ? $r('app.color.secondary_ink') : $r('app.color.accent'))
      }
    }.height(44).constraintSize({ minWidth: 44 }).padding({ left: 6, right: 6 }).borderRadius(9)
      .backgroundColor(Color.Transparent).accessibilityText(label)
      .opacity(this.model.busy ? 0.55 : 1)
      .hitTestBehavior(this.model.busy ? HitTestMode.None : HitTestMode.Default)
      .onClick(() => { if (!this.model.busy) click() })
  }

  // 设计稿 page() 的返回按钮：左尖角 18 + 文案，44 高；右栏为空时占 72，标题居中于中间栏。
  // 整栏比页面内容左右各外扩 6 以贴合设计稿的 10px 边距；alignSelf 避免在居中对齐的父 Column 里被二次偏移。
  @Builder
  backBar(title: string, label: string, click: () => void) {
    Row({ space: 4 }) {
      Row() {
        this.navBack(label, click)
      }.constraintSize({ minWidth: 62 })
      Text(title).layoutWeight(1).textAlign(TextAlign.Center).maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis }).fontSize(14).fontWeight(FontWeight.Bold).lineHeight(22.4).halfLeading(true)
        .fontColor($r('app.color.ink'))
      Row().width(72)
    }.width('calc(100% + 12vp)').margin({ left: -6 }).alignSelf(ItemAlign.Start).height(46)
  }

  // 设计稿 detailView 的导航：左栏 62 起（18 尖角 + 3 + 「面板」）、中间栏 1fr 居中标题、
  // 右栏按内容取宽（18 图标 + 3 + 「成员 · N」，62 起）。标题中心 x = 187 + (左栏宽 − 右栏宽) / 2，
  // 长标题在中间栏内单行省略（设计节点：标题栏 [76,12,280,34]，右栏 [284,1,364,45]）。
  @Builder
  detailBar(todo: Todo) {
    Row({ space: 4 }) {
      Row() {
        this.navBack('面板', () => { this.model.back() })
      }.constraintSize({ minWidth: 62 })
      // 设计 .nav .center：短标题在中间栏内居中；被截断时截断行从中间栏左缘起排（设计节点 longdetail
      // SPAN center [76,12,280,34]，墨迹从 76.3 起）。Text 自己不撑满中间栏，居中交给外层 Row。
      Row() {
        Text(todo.title).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).textAlign(TextAlign.Start)
          .constraintSize({ maxWidth: '100%' })
          .fontSize(14).fontWeight(FontWeight.Bold).lineHeight(22.4).halfLeading(true)
          .fontColor($r('app.color.ink'))
      }.layoutWeight(1).justifyContent(FlexAlign.Center)
      Row() {
        Button({ type: ButtonType.Normal }) {
          Row({ space: 3 }) {
            this.icon($r('app.media.ic_users'), 18, $r('app.color.accent'))
            Text('成员 · ' + todo.members.length).fontSize(13).fontWeight(FontWeight.Bold).lineHeight(20.8).halfLeading(true)
              .fontColor($r('app.color.accent'))
          }
        }.height(44).constraintSize({ minWidth: 44 }).padding({ left: 6, right: 6 }).borderRadius(9)
          .backgroundColor(Color.Transparent).accessibilityText('成员 · ' + todo.members.length)
          .onClick(() => { this.model.navigate('members') })
      }.constraintSize({ minWidth: 62 }).justifyContent(FlexAlign.End)
    }.width('calc(100% + 12vp)').margin({ left: -6 }).alignSelf(ItemAlign.Start).height(46)
  }

  // 设计稿 readView 的导航：左栏 chevron + 「返回」，右栏锁定时为空 72、未锁定时是贴右的「编辑」。
  @Builder
  readBar(todo: Todo) {
    Row({ space: 4 }) {
      Row() {
        this.navBack('返回', () => { this.model.back() })
      }.constraintSize({ minWidth: 62 })
      Text('事项详情').layoutWeight(1).textAlign(TextAlign.Center).maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis }).fontSize(14).fontWeight(FontWeight.Bold).lineHeight(22.4).halfLeading(true)
        .fontColor($r('app.color.ink'))
      if (this.model.blocked(todo)) {
        Row().width(72)
      } else {
        Row() {
          this.navText('编辑', () => {
            const record = todo.items.find((row: Item) => row.id === this.model.readId)
            if (record) this.model.start(record)
          })
        }.constraintSize({ minWidth: 62 }).justifyContent(FlexAlign.End)
      }
    }.width('calc(100% + 12vp)').margin({ left: -6 }).alignSelf(ItemAlign.Start).height(46)
  }

  // 成员页页头：左栏占 62，标题居中于中间栏，右侧 44×44「完成」贴右。
  @Builder
  membersBar() {
    Row({ space: 4 }) {
      Row().width(62)
      Text('清单成员').layoutWeight(1).textAlign(TextAlign.Center).maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis }).fontSize(14).fontWeight(FontWeight.Bold).lineHeight(22.4).halfLeading(true)
        .fontColor($r('app.color.ink'))
      Row() {
        this.navText('完成', () => { this.model.back() })
      }.constraintSize({ minWidth: 62 }).justifyContent(FlexAlign.End)
    }.width('calc(100% + 12vp)').margin({ left: -6 }).alignSelf(ItemAlign.Start).height(46)
  }

  // 设计稿里 .nav 是 .scroll 的兄弟：导航固定在滚动区之外（占 [0,0,374,46]），正文从 y=46 开始滚动。
  // 走 build() else 分支的页面（个人资料 / 成员资料 / 加入协作 / 编辑 / 只读 / 成员 / 协作邀请）都由这里出导航，
  // 各自的正文 builder 里不再重复画；冲突核对态（设计稿没有）保持现状，不出导航。
  @Builder
  pageNav() {
    if (this.model.page === 'profile') {
      this.centeredBar('个人资料', '取消', '保存', () => { this.model.saveProfile() },
        () => !!this.model.profileName.trim() && !this.choosingAvatar, () => { this.model.cancelProfile() })
    } else if (this.model.page === 'member-profile') {
      this.centeredBar('成员资料', '返回')
    } else if (this.model.page === 'join') {
      this.centeredBar('加入协作', '取消', '查看邀请', () => {
        // 设计稿点「查看邀请」后输入框不再聚焦（没有金色描边和光标），键盘也收起。
        this.joinInput.stopEditing()
        this.getUIContext().getFocusController().clearFocus()
        this.model.previewInvite()
      }, () => !!this.model.joinCode.trim())
    } else if (this.model.page === 'editor' && !(this.model.conflict && !this.revisingConflict)) {
      this.centeredBar(() => this.model.editingTitle() ? '编辑标题' : (this.model.draft?.itemId ? '编辑事项' : '添加事项'),
        '取消', '完成', () => {
          this.revisingConflict = false
          if (!this.model.conflict) this.model.save()
        }, () => !!this.model.editingText.trim(), () => { this.cancelEdit() })
    } else if (this.model.page === 'read' && this.model.current()) {
      this.readBar(this.model.current()!)
    } else if (this.model.page === 'members' && this.model.current()) {
      this.membersBar()
    } else if (this.model.page === 'invitations') {
      this.backBar('协作邀请', '返回', () => { this.model.back() })
    }
  }

  // 设计稿 .group-title：11.5px/720/.06em；.sheet 页面内为 13px。
  @Builder
  groupTitle(value: string, sheet: boolean = false) {
    Text(value).fontSize(sheet ? 13 : 11.5).fontWeight(FontWeight.Bold).letterSpacing(sheet ? 0.78 : 0.69)
      .lineHeight(sheet ? 20.8 : 18.4).halfLeading(true).fontColor($r('app.color.secondary_ink'))
  }

  // 设计稿 .mini：44 高、1px line 描边、圆角 10、paper 底、12.5px/620 ink。
  @Builder
  mini(label: string, click: () => void, full: boolean = false, enabled: () => boolean = () => true) {
    if (full) {
      Button(label, { type: ButtonType.Normal }).width('100%').height(44).borderRadius(10)
        .backgroundColor($r('app.color.paper')).border({ width: 1, color: $r('app.color.line'), radius: 10 })
        .fontColor($r('app.color.ink')).fontSize(12.5).fontWeight(FontWeight.Bold).padding({ left: 12, right: 12 })
        .paperDisabled(enabled() && !this.model.busy).onClick(() => { if (enabled() && !this.model.busy) click() })
    } else {
      Button(label, { type: ButtonType.Normal }).height(44).borderRadius(10)
        .backgroundColor($r('app.color.paper')).border({ width: 1, color: $r('app.color.line'), radius: 10 })
        .fontColor($r('app.color.ink')).fontSize(12.5).fontWeight(FontWeight.Bold).padding({ left: 12, right: 12 })
        .paperDisabled(enabled() && !this.model.busy).onClick(() => { if (enabled() && !this.model.busy) click() })
    }
  }

  // 设计稿 .linkbtn：12.5px/620 金色文字按钮（danger 为红色），手机内最小 44×44。
  // K3：不用 enabled(false)（系统会再乘 0.4），改为透明度 .55 + 命中拦截 + 点击守卫。
  @Builder
  linkButton(label: string, click: () => void, danger: boolean = false, full: boolean = false,
    enabled: () => boolean = () => true) {
    if (full) {
      Button(label, { type: ButtonType.Normal }).width('100%').height(44).padding(0).borderRadius(9)
        .fontSize(12.5).fontWeight(FontWeight.Bold).backgroundColor(Color.Transparent)
        .fontColor(danger ? $r('app.color.collaboration_danger') : $r('app.color.accent'))
        .opacity(enabled() && !this.model.busy ? 1 : 0.55)
        .hitTestBehavior(enabled() && !this.model.busy ? HitTestMode.Default : HitTestMode.None)
        .onClick(() => { if (enabled() && !this.model.busy) click() })
    } else {
      Button(label, { type: ButtonType.Normal }).constraintSize({ minWidth: 44 }).height(44).padding(0).borderRadius(9)
        .fontSize(12.5).fontWeight(FontWeight.Bold).backgroundColor(Color.Transparent)
        .fontColor(danger ? $r('app.color.collaboration_danger') : $r('app.color.accent'))
        .opacity(enabled() && !this.model.busy ? 1 : 0.55)
        .hitTestBehavior(enabled() && !this.model.busy ? HitTestMode.Default : HitTestMode.None)
        .onClick(() => { if (enabled() && !this.model.busy) click() })
    }
  }

  // 设计稿 .ghost：手机内按钮最小 44 高、圆角 12、subtle 底、13.5px/650（根行高 1.6 = 21.6），
  // 可带 18 的图标 + 5 间距；danger 变体只把字色和图标色换成 danger（没有描边）。
  // K3：不用 enabled(false)（系统会再乘 0.4），改为透明度 .55 + 命中拦截 + 点击守卫。
  @Builder
  ghost(label: string, click: () => void, danger: boolean = false, glyph?: Resource) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 5 }) {
        if (glyph) {
          this.icon(glyph, 18, danger ? $r('app.color.collaboration_danger') : $r('app.color.ink'))
        }
        Text(label).fontSize(13.5).fontWeight(FontWeight.Bold).lineHeight(21.6).halfLeading(true)
          .fontColor(danger ? $r('app.color.collaboration_danger') : $r('app.color.ink'))
      }
    }.width('100%').height(44).borderRadius(12).padding({ left: 12, right: 12 })
      .backgroundColor($r('app.color.collaboration_tint'))
      .opacity(this.model.busy ? 0.55 : 1)
      .hitTestBehavior(this.model.busy ? HitTestMode.None : HitTestMode.Default)
      .onClick(() => { if (!this.model.busy) click() })
  }

  // 设计稿 .commit：44 高、圆角 13、14px/680，禁用时透明度 .55；系统禁用态会再叠一层 0.4，所以改用命中拦截。
  @Builder
  commit(label: string, click: () => void, enabled: () => boolean = () => true) {
    Button(label, { type: ButtonType.Normal }).width('100%').height(44).borderRadius(13).padding({ left: 10, right: 10 })
      .backgroundColor($r('app.color.action')).fontColor($r('app.color.strong_ink')).fontSize(14).fontWeight(FontWeight.Bold)
      .opacity(enabled() && !this.model.busy ? 1 : 0.55)
      .hitTestBehavior(enabled() && !this.model.busy ? HitTestMode.Default : HitTestMode.None)
      .onClick(() => { if (enabled() && !this.model.busy) click() })
  }

  // 设计稿 .detail-foot：通栏 1px 上边线，上内边距 8，左右 16；bleed 用于左右已留 16 内边距的页面。
  @Builder
  foot(label: string, click: () => void, enabled: () => boolean = () => true, bleed: boolean = false) {
    if (bleed) {
      Column() {
        this.commit(label, click, enabled)
      }.width('calc(100% + 32vp)').margin({ left: -16 }).padding({ top: 8, left: 16, right: 16 })
        .border({ width: { top: 1 }, color: $r('app.color.line') })
    } else {
      Column() {
        this.commit(label, click, enabled)
      }.width('100%').padding({ top: 8, left: 16, right: 16 })
        .border({ width: { top: 1 }, color: $r('app.color.line') })
    }
  }

  // 设计稿 .field：12px/680 说明 + 42 高输入框（1px rim、圆角 10、14.5px、左右内边距 11）。
  @Builder
  collabField(label: string, value: string, change: (v: string) => void, hint: string = '', limit: number = 2048,
    enabled: boolean = true) {
    Column({ space: 6 }) {
      Text(label).fontSize(12).fontWeight(FontWeight.Bold).lineHeight(19.2).halfLeading(true).fontColor($r('app.color.secondary_ink'))
      TextInput({ text: value, placeholder: hint }).maxLength(limit).enabled(enabled)
        .accessibilityText(label).height(42).borderRadius(10).fontSize(14.5).padding({ left: 11, right: 11 })
        .placeholderFont({ size: 14.5 })
        .backgroundColor($r('app.color.paper')).border({ width: 1, color: $r('app.color.input_line') })
        .onChange(change)
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  field(label: string, value: string, change: (v: string) => void, type: InputType = InputType.Normal,
    hint: string = '', limit: number = 2048, enabled: boolean = true) {
    // 设计 .field：标签 12px/680（Bold）弱化色、间距 6；.input：42 高、1px input_line 描边、圆角 10、14.5px、paper 底、左右内边距 11。
    Column({ space: 6 }) {
      Text(label).fontSize(12).fontWeight(FontWeight.Bold).lineHeight(19.2).halfLeading(true)
        .fontColor($r('app.color.secondary_ink'))
      TextInput({ text: value, placeholder: hint }).type(type).showPasswordIcon(false).maxLength(limit).enabled(enabled)
        .accessibilityText(label).height(42).borderRadius(10).fontSize(14.5).padding({ left: 11, right: 11 })
        .placeholderFont({ size: 14.5 })
        .fontColor($r('app.color.ink')).backgroundColor($r('app.color.paper'))
        .border({ width: 1, color: $r('app.color.input_line') })
        .onChange(change)
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  auth() {
    // 设计 authView：标题行（内边距 8/12）→ 分段 → 账户分组 → 同步服务分组（1px 上边线）→ 错误 banner（margin-top 8）→ 主按钮（margin-top 8）。
    Column({ space: 0 }) {
      Text('相互记').fontSize(27).lineHeight(31.05).halfLeading(true).fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.ink')).padding({ top: 8, bottom: 12 })
      Row({ space: 2 }) {
        ForEach(['登录', '注册'], (label: string, index: number) => {
          Button(label, { type: ButtonType.Normal }).height(44).layoutWeight(1).borderRadius(9)
            .fontSize(12).fontWeight(FontWeight.Bold).padding({ left: 2, right: 2 })
            .fontColor(this.register === (index === 1) ? $r('app.color.ink') : $r('app.color.secondary_ink'))
            .backgroundColor(this.register === (index === 1) ? $r('app.color.panel') : Color.Transparent)
            .accessibilitySelected(this.register === (index === 1)).paperDisabled(!this.model.busy)
            .onClick(() => { if (this.model.busy) return; this.register = index === 1; this.model.error = '' })
        })
      }.padding(3).width('100%').borderRadius(12).backgroundColor($r('app.color.collaboration_tint'))
      // 设计 .group：上 12 下 4 内边距、元素间距 8；第一组没有上边线。
      Column({ space: 8 }) {
        this.groupTitle('账户')
        this.field('用户名', this.name, (v: string) => { this.name = v }, InputType.Normal, '', 40)
        if (this.register) {
          this.field('密码（至少 6 个字符）', this.password, (v: string) => { this.password = v }, InputType.Password, '', 128)
        } else {
          this.field('密码', this.password, (v: string) => { this.password = v }, InputType.Password, '', 128)
        }
      }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: 12, bottom: 4 })
      Column({ space: 8 }) {
        this.groupTitle('同步服务')
        this.field('服务地址', this.address, (v: string) => { this.address = v })
      }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: 12, bottom: 4 })
        .border({ width: { top: 1 }, color: $r('app.color.line') })
      if (this.model.error) {
        this.banner(8)
      }
      // 设计 .primary：13px/680、40 高（手机内 44）、圆角 10、margin-top 8。
      Button(this.model.busy ? '正在连接…' : this.register ? '注册并进入面板' : '登录',
        { type: ButtonType.Normal }).width('100%').height(44).borderRadius(10).margin({ top: 8 })
        .fontSize(13).fontColor($r('app.color.paper')).backgroundColor($r('app.color.accent'))
        .paperDisabled(!this.model.busy).fontWeight(FontWeight.Bold)
        .onClick(() => {
          if (this.model.busy) return
          if (!this.name.trim() || !this.password || !this.address.trim()) {
            this.model.error = '请填写用户名、密码和服务地址'
            return
          }
          if (this.register && this.password.length < 6) {
            this.model.error = '密码至少 6 个字符'
            return
          }
          this.model.auth(this.register, this.name, this.password, this.address).then(() => {
            if (this.model.page !== 'auth') { this.password = ''; this.name = ''; this.register = false }
          })
        })
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  // K3：只读 / 锁定 / 离线 / 忙碌时不可点；不用 enabled(false)（系统会在 .opacity 之外再乘 0.4）。
  private checkLive(todo: Todo): boolean {
    return !this.model.blocked(todo) && this.model.online && !this.model.busy
  }

  @Builder
  check(todo: Todo, record: Item, metrics: CheckMetrics) {
    Row() {
      // 设计 .check .mark：19×19、描边 1.4；勾是 11×11 的 i-check（viewBox 24，描边 1.7 → 0.78，圆头圆角），在圆里居中。
      // 「✓」字形比设计稿的细折线粗一倍多，所以这里按设计稿的折线画（两条圆头线段的并集）。
      Stack() {
        Text('').width(metrics.visual).height(metrics.visual).borderRadius(metrics.visual / 2)
          .border({ width: 1.4, color: record.done ? $r('app.color.check') : $r('app.color.secondary_ink') })
          .backgroundColor(record.done ? $r('app.color.check_tint') : Color.Transparent)
        if (record.done) {
          Polygon({ width: 11, height: 11 })
            .points(CHECK_SHORT_LEG)
            .fill($r('app.color.check'))
          Polygon({ width: 11, height: 11 })
            .points(CHECK_LONG_LEG)
            .fill($r('app.color.check'))
        }
      }.width(metrics.visual).height(metrics.visual)
    }.width(metrics.hit).height(metrics.hit).justifyContent(FlexAlign.Center)
    .opacity(this.checkLive(todo) ? 1 : 0.6)
    .hitTestBehavior(this.checkLive(todo) ? HitTestMode.Default : HitTestMode.None)
    .accessibilityText((record.done ? '取消完成：' : '完成：') + record.text.split('\n')[0])
    .onClick(() => {
      if (!this.checkLive(todo)) return
      // The tap that ends a long press opens the panel instead of toggling the item.
      if (this.suppressing(todo)) return
      this.getUIContext().animateTo({ duration: 200, curve: Curve.EaseInOut }, () => { this.model.check(todo, record) })
    })
  }

  private menuFeedback(): void {
    try {
      vibrator.startVibration({ type: 'time', duration: 25 }, { usage: 'touch' }).catch(() => {})
    } catch (_) {
      // The menu remains available on devices that lack a vibrator.
    }
  }

  // Press state shared by every board card and row: `pressedId` drives the
  // in-place long-press highlight while the finger is still down. 设计稿的操作面板状态下
  // 被按的卡片和列表行不带高亮，所以面板打开（`menuId`）时高亮已经结束；`menuId` 只用来
  // 吞掉结束长按的那一次点击。
  private highlighted(todo: Todo): boolean {
    return this.pressedId === todo.id
  }

  private suppressing(todo: Todo): boolean {
    return this.pressedId === todo.id || this.menuId === todo.id
  }

  private arm(id: string): void {
    this.pressedId = id
    this.armedAt = Date.now()
    this.menuFeedback()
  }

  private cancelPress(id: string): void {
    if (this.pressedId === id) this.pressedId = ''
  }

  private releasePress(id: string): void {
    if (this.pressedId !== id) return
    const armed = this.armedAt
    this.pressedId = ''
    // A stale arm from a cancelled touch heals instead of acting.
    if (Date.now() - armed > ARM_EXPIRY) return
    this.openBoardMenu(id)
  }

  private touchDown(): void {
    // A new touch heals leftovers of a cancelled press, and of a panel that was
    // dismissed without a callback, before the long press can arm again: a
    // stale arm must never turn a later ordinary tap into a panel.
    this.pressedId = ''
    this.menuId = ''
  }

  private openDetail(todo: Todo): void {
    if (this.reveal === todo.id) {
      this.reveal = ''
      return
    }
    this.reveal = ''
    // The tap that ends a long press opens the panel instead of the detail page.
    if (this.pressedId === todo.id || this.menuId === todo.id) return
    this.model.open(todo.id)
  }

  // ArkUI 必须在 .gesture 中直接声明 LongPressGesture。普通方法返回的
  // 手势对象不会注册识别回调，卡片和列表行都会把长按当作点击。
  private pressTouch(todo: Todo, event: TouchEvent): void {
    if (event.type === TouchType.Down) this.touchDown()
    else if (event.type === TouchType.Up) this.releasePress(todo.id)
    else if (event.type === TouchType.Cancel) this.cancelPress(todo.id)
  }

  private cardStackWidth(): number {
    return this.waterfallItemWidth > 0 ? this.waterfallItemWidth - CARD_PADDING * 2 - TITLE_RESERVE : 0
  }

  private rowStackWidth(): number {
    // Icon, gaps and the title column come out of the row before the stack.
    return this.listWidth > 0 ? this.listWidth - 28 - 32 - 24 - TITLE_RESERVE : 0
  }

  // The board owns a single panel node: its title and every action are read
  // from this id, so 「标题取被按的那张、动作取最先注册的那张」 cannot happen.
  private openBoardMenu(id: string): void {
    const todo = this.model.find(id)
    if (!todo || this.menuId) return
    this.menuId = id
  }

  // 设计 .menu-title：11.5px/720（Bold）、字距 .04em、弱化色、内边距 11/16/8；行盒 18.4（11.5×1.6）。
  @Builder
  menuTitle(value: string) {
    Text(value).fontSize(11.5).fontWeight(FontWeight.Bold).letterSpacing(0.46).lineHeight(18.4).halfLeading(true)
      .width('100%').maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
      .fontColor($r('app.color.secondary_ink')).padding({ left: 16, right: 16, top: 11, bottom: 8 })
  }

  // 设计 .menu-message：12.5px/1.55（行盒 19.4）、弱化色、左对齐、内边距 4/16/12。
  @Builder
  menuMessage(value: string) {
    Text(value).fontSize(12.5).lineHeight(19.4).halfLeading(true).fontColor($r('app.color.secondary_ink'))
      .width('100%').padding({ left: 16, right: 16, top: 4, bottom: 12 })
  }

  // 设计 .menu button：1px 上边线、12px 16px 内边距、14.5px（行盒 23.2）、图标 17 弱化色、small 11 弱化色；danger 整行红色。
  // 忙碌时用透明度 .55 + 命中拦截，不用 enabled(false)（系统会再乘 0.4）。
  @Builder
  menuRow(label: string, icon: Resource, run: () => void, danger: boolean = false, hint: string = '') {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 10 }) {
        this.icon(icon, 17, danger ? $r('app.color.collaboration_danger') : $r('app.color.secondary_ink'))
        Text(label).fontSize(14.5).lineHeight(23.2).halfLeading(true)
          .fontColor(danger ? $r('app.color.collaboration_danger') : $r('app.color.ink')).layoutWeight(1)
        if (hint) {
          Text(hint).fontSize(11).lineHeight(17.05).halfLeading(true).fontColor($r('app.color.secondary_ink'))
        }
      }.width('100%')
    }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: 12 })
      .backgroundColor(Color.Transparent).border({ width: { top: 1 }, color: $r('app.color.line') })
      .opacity(this.model.busy ? 0.55 : 1)
      .hitTestBehavior(this.model.busy ? HitTestMode.None : HitTestMode.Default)
      .onClick(() => { if (!this.model.busy) run() })
  }

  // 设计 .menu .menu-cancel：14.5px/600（Bold）弱化色居中，与条目同高；任何时候都能关。
  @Builder
  menuCancel(run: () => void) {
    Button({ type: ButtonType.Normal }) {
      Text('取消').fontSize(14.5).fontWeight(FontWeight.Bold).lineHeight(23.2).halfLeading(true)
        .fontColor($r('app.color.secondary_ink')).width('100%').textAlign(TextAlign.Center)
    }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: 12 })
      .backgroundColor(Color.Transparent).border({ width: { top: 1 }, color: $r('app.color.line') })
      .onClick(run)
  }

  // 清单长按菜单（设计 openMenu）：标题 = 清单标题 + 「 · 更多操作」，协作 / 归档 / 删除（danger + small「永久删除」）。
  @Builder
  boardMenuRows(todo: Todo | undefined) {
    if (todo) {
      this.menuTitle(todo.title + ' · 更多操作')
      this.menuRow('协作', $r('app.media.ic_users'), () => { this.menuMembers(todo.id) })
      this.menuRow(todo.archivedByMe ? '取消归档' : '归档', $r('app.media.ic_archive'), () => { this.menuArchive(todo.id) })
      if (this.model.canDelete(todo.ownerId) && !this.model.blocked(todo)) {
        this.menuRow('删除', $r('app.media.ic_trash'), () => { this.menuDelete(todo.id) }, true, '永久删除')
      }
    }
    this.menuCancel(() => { this.closeBoardMenu() })
  }

  private menuBottom(): number {
    const context = this.getUIContext()
    try {
      const ability = context.getHostContext() as common.UIAbilityContext
      const area = ability.windowStage.getMainWindowSync().getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR)
      return 18 + context.px2vp(area.bottomRect.height)
    } catch (_) {
      return 18
    }
  }

  // 设计 show-endpoint：点「服务地址」用 toast 报出当前服务地址。
  private showEndpoint(): void {
    try { this.getUIContext().getPromptAction().showToast({ message: '服务地址：' + this.model.endpoint, duration: 2000 }) } catch (_) {}
  }

  // 账户浮层（设计 accountMenu）：个人资料 / 用邀请码加入 / 服务地址（small = endpoint）/ 退出登录（danger）。
  @Builder
  accountMenuRows() {
    this.menuTitle('账户与加入协作')
    this.menuRow('个人资料', $r('app.media.ic_users'), () => { this.panel = ''; this.avatarRequest++; this.choosingAvatar = false; this.model.openAccount() })
    this.menuRow('用邀请码加入', $r('app.media.ic_user_plus'), () => { this.panel = ''; this.model.openJoin() })
    this.menuRow('服务地址', $r('app.media.ic_info'), () => { this.showEndpoint() }, false, this.model.endpoint)
    this.menuRow('退出登录', $r('app.media.ic_close'), () => { this.panel = '退出登录？' }, true)
    this.menuCancel(() => { this.panel = '' })
  }

  // 退出确认（设计 menuOverlay 的 confirm 变体）：标题 + 说明 + danger 条目（图标 x）+ 取消。
  @Builder
  logoutMenuRows() {
    this.menuTitle('退出登录？')
    this.menuMessage('重新登录后可以继续查看你的清单。')
    this.menuRow('退出登录', $r('app.media.ic_close'), () => { this.panel = ''; this.model.logout() }, true)
    this.menuCancel(() => { this.panel = '' })
  }

  // 页头「更多」浮层（设计 2771 行）：标题「更多」+ 协作邀请（有未处理邀请时带「 · N」）+ 取消。
  @Builder
  moreMenuRows() {
    this.menuTitle('更多')
    this.menuRow(this.model.incoming.length ? '协作邀请 · ' + this.model.incoming.length : '协作邀请', $r('app.media.ic_users'),
      () => { this.panel = ''; this.previewId = ''; this.model.navigate('invitations') })
    this.menuCancel(() => { this.panel = '' })
  }

  // 删除确认（清单与事项共用）：标题用完整文本，说明两行，danger 条目「确认永久删除」（图标 trash）。
  @Builder
  deleteMenuRows() {
    this.menuTitle(this.panel)
    this.menuMessage((this.deletingItem ? '这条事项及其操作记录' : '整张清单、全部事项及操作记录') +
      '将对所有成员永久删除，归档中也会消失，无法恢复。')
    this.menuRow('确认永久删除', $r('app.media.ic_trash'), () => { this.applyDelete() }, true)
    this.menuCancel(() => { this.panel = '' })
  }

  // 设计 .menu：左右 16、距底 18、1px line 描边、圆角 18、阴影 0 16px 40px #1a150c33；内容按当前打开的浮层取。
  // ShadowOptions 的 radius / offsetY 单位是 px，设计的 40 / 16 是 vp，这里换算后再传给系统。
  // 系统的模糊曲线和 CSS 的 box-shadow 不一样：按 40 / 16 画出来，顶边上方的投影比设计稿淡 1–3 级。
  // 在真机上逐组量过（40/16、40/12、40/10、44/14、48/16、44/12），44 / 14 最接近：顶边上方每行差 ≤ 2 级，左右两侧差 ≤ 1 级。
  @Builder
  menuPanel() {
    Column() {
      // 半模态按内容高度裁切：弹层顶边正好贴着半模态上沿时，顶边上方的投影会被裁掉（左右两侧不受影响）。
      // 留 40vp 透明区给投影；半模态贴底，弹层在屏幕上的位置不变。
      // 这段透明区按遮罩处理：点一下和点遮罩一样收起弹层。
      Column().width('100%').height(40).onClick(() => { this.dismissMenuPanel() })
      Column() {
        if (this.menuId) { this.boardMenuRows(this.model.find(this.menuId)) }
        else if (this.panel === '账户') { this.accountMenuRows() }
        else if (this.panel === '退出登录？') { this.logoutMenuRows() }
        else if (this.panel === '更多') { this.moreMenuRows() }
        else { this.deleteMenuRows() }
      }.width('calc(100% - 32vp)').borderRadius(18).clip(true).backgroundColor($r('app.color.panel'))
        .border({ width: 1, color: $r('app.color.line') })
        .shadow({
          radius: this.getUIContext().vp2px(44), color: '#331A150C', offsetY: this.getUIContext().vp2px(14)
        })
        .margin({ left: 16, right: 16, bottom: this.menuBottom() })
    }
  }

  // 点弹层上方投影带：和点遮罩一样收起当前弹层。
  private dismissMenuPanel(): void {
    if (this.menuId) { this.closeBoardMenu() } else { this.panel = '' }
  }

  @Builder
  boardMenu() {
    this.menuPanel()
  }

  private closeBoardMenu(): void { this.menuId = '' }

  private menuMembers(id: string): void {
    this.closeBoardMenu()
    const todo = this.model.find(id)
    if (todo) this.model.openMembers(todo)
  }

  private menuArchive(id: string): void {
    this.closeBoardMenu()
    // Resolve again at action time: the panel must never act on anything but
    // the list it was opened for.
    const todo = this.model.find(id)
    if (todo) this.model.archive(todo)
  }

  private menuDelete(id: string): void {
    this.closeBoardMenu()
    // Resolve again at action time, and only for a list I still own: the panel
    // must never act on anything but the list it was opened for.
    const todo = this.model.find(id)
    if (todo && this.model.canDelete(todo.ownerId) && !this.model.busy && this.model.online &&
      !this.model.blocked(todo)) this.confirmDelete(todo)
  }

  @Builder
  card(todo: Todo) {
    Column() {
      // 设计头部各行的上边距是显式的：.creator-line 4、.who 3、.card-progress 4（进度下内边距 2）。
      Column({ space: 0 }) {
        Row({ space: 8 }) {
          Text(todo.title).fontSize(16).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
            .lineHeight(21).halfLeading(true).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
          // 设计里没有协作者时不渲染头像组，标题独占整行。
          if (this.model.collaborators(todo).length > 0) {
            CollaboratorStack({ todo: todo, model: this.model, diameter: 18, available: this.cardStackWidth() })
          }
        }.width('100%').alignItems(VerticalAlign.Top)
        CreatorLine({ todo: todo, model: this.model, date: creationDate(todo.createdAt) }).margin({ top: 4 })
        if (this.model.shared(todo)) {
          Row() { this.small(this.sharingNames(todo), 18.4, 11.5) }.margin({ top: 3 })
        }
        if (this.model.blocked(todo)) {
          // 设计稿 `.lockline`：上距 4，12vp 金色锁图标 + 4vp 间距 + 12px / 650 金色「{成员}正在编辑」。
          Row({ space: 4 }) {
            this.icon($r('app.media.ic_lock'), 12, $r('app.color.accent'))
            Text(todo.lock!.name + '正在编辑').fontSize(12).lineHeight(19.2).halfLeading(true).fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.accent'))
          }.margin({ top: 4 })
        }
        // 设计 .card-progress：.75rem = 11.25px、line-height 1.6 = 18、下内边距 2，其后是 1px 分隔线。
        Text(todo.items.length ? this.model.progress(todo) : '0/0').fontSize(11.25).fontWeight(FontWeight.Bold).lineHeight(18)
          .halfLeading(true).fontFeature('"tnum" on').fontColor($r('app.color.secondary_ink')).width('100%').textAlign(TextAlign.End)
          .margin({ top: 4 }).padding({ bottom: 2 })
      }.width('100%').alignItems(HorizontalAlign.Start)
      Divider().strokeWidth(1).color($r('app.color.line')).margin({ bottom: 2 })
      if (!todo.items.length) {
        Row() { this.small('暂无事项', 19.2) }.padding({ top: 8, bottom: 2 })
      }
      ForEach(this.model.previewItems(todo), (record: Item) => {
        // 设计 .preview li：勾选列 44 + gap 2 + 文字列。
        Row({ space: 2 }) {
          // The hit area stays 44×44 and overflows the 34vp row; where two
          // rows overlap the lower one wins.
          this.check(todo, record, CARD_CHECK)
          Column() {
            Text(record.text.split('\n')[0]).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              .fontSize(15).lineHeight(19.5).halfLeading(true).fontColor(record.done ? $r('app.color.secondary_ink') : $r('app.color.ink'))
              // 不写 color 时删除线用系统默认色（浅色下是纯黑、深色下是近白），与文字不同色；设计稿是 text-decoration: line-through，跟随文字颜色。
              .decoration({ type: record.done ? TextDecorationType.LineThrough : TextDecorationType.None, color: $r('app.color.secondary_ink') })
              .padding({ top: record.lastRecord ? 1 : 0, bottom: record.lastRecord ? 1 : 0 })
            if (record.lastRecord) {
              // 设计 .phone .peek：11.5px / 1.35 = 15.5、margin-top 1；.has-record .task 上下内边距各 1。
              Text((this.model.isSelf(this.actor(record.lastRecord)) ? '我' : record.lastRecord.actorName) + ' ' + actionLabel(record.lastRecord))
                .fontSize(11.5).lineHeight(15.5).halfLeading(true).fontColor($r('app.color.check')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                .margin({ top: 1 })
            }
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        }.width('100%').height(record.lastRecord ? 44 : 34)
      }, (record: Item) => JSON.stringify(record) + JSON.stringify(todo.lock))
      if (todo.items.length > PREVIEW_LIMIT) {
        // 设计 .more：左右内边距 2、34 高、margin-top 2。
        Text('查看全部 ' + todo.items.length + ' 项').fontSize(12.5).fontWeight(FontWeight.Bold).lineHeight(20).halfLeading(true).fontColor($r('app.color.accent'))
          .height(34).margin({ top: 2 }).padding({ left: 2, right: 2 }).onClick(() => { this.openDetail(todo) })
      }
    }.width(this.waterfallItemWidth || '100%').padding(CARD_PADDING).alignItems(HorizontalAlign.Start)
    .backgroundColor(this.highlighted(todo) ? $r('app.color.collaboration_tint') : $r('app.color.panel'))
    .borderRadius(14)
    // 本人创建的清单用强调色描边区分；颜色之外还有创建者行的「我」。
    .border({
      width: this.highlighted(todo) ? 2 : 1,
      color: this.highlighted(todo) || this.model.isMine(todo) ? $r('app.color.accent') : $r('app.color.line')
    })
    .onClick(() => { this.openDetail(todo) })
    .accessibilityDescription(TODO_MENU_HINT)
    .gesture(LongPressGesture({ duration: 500, repeat: false })
      .onAction(() => { this.arm(todo.id) })
      .onActionEnd(() => { this.releasePress(todo.id) })
      .onActionCancel(() => { this.cancelPress(todo.id) }))
    .onTouch((event: TouchEvent) => { this.pressTouch(todo, event) })
  }
  @Builder
  tile(todo: Todo) {
    // 设计 .tile：30×30 圆角 9，17 的图标；共享清单是金色底的 users。
    Stack() {
      this.icon(this.model.shared(todo) ? $r('app.media.ic_users') : $r('app.media.ic_checklist'), 17,
        this.model.shared(todo) ? $r('app.color.accent') : $r('app.color.secondary_ink'))
    }.width(30).height(30).borderRadius(9)
      .backgroundColor(this.model.shared(todo) ? $r('app.color.tint') : $r('app.color.collaboration_tint'))
      .accessibilityText(this.model.shared(todo) ? '协作清单' : '个人清单')
  }
  @Builder
  listRow(todo: Todo) {
    Row({ space: 10 }) {
      this.tile(todo)
      Column({ space: 7 }) {
        Text(todo.title).fontSize(15).fontWeight(FontWeight.Bold).lineHeight(19.5).halfLeading(true).fontColor($r('app.color.ink'))
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        // 设计稿 row() 用 creatorLine(todo, 17)：列表行的创建者头像比卡片大一圈。
        CreatorLine({ todo: todo, model: this.model, date: creationDate(todo.createdAt), diameter: 17 })
        if (this.model.shared(todo)) { this.small(this.sharingNames(todo), 18.4, 11.5) }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Column({ space: 3 }) {
        if (this.model.collaborators(todo).length > 0) {
          // 设计 .row .avatars .avatar：列表行上的环取纸面色。
          CollaboratorStack({ todo: todo, model: this.model, diameter: 18, available: this.rowStackWidth(), ringColor: $r('app.color.paper') })
        }
        Text(this.model.progress(todo)).fontSize(13).fontWeight(FontWeight.Bold).lineHeight(20.8).halfLeading(true)
          .fontFeature('"tnum" on').fontColor($r('app.color.secondary_ink'))
        if (todo.items.length && todo.items.every((item: Item) => item.done)) { this.small('已完成', 19.4) }
      }.alignItems(HorizontalAlign.End).flexShrink(0)
    }.padding({ left: this.model.isMine(todo) ? 6 : 0, right: 0, top: 10, bottom: 10 }).width('100%')
    .backgroundColor(this.highlighted(todo) ? $r('app.color.collaboration_tint') : Color.Transparent)
    // 本人创建的清单用左侧竖条区分；颜色之外还有创建者行的「我」。
    .border({
      width: {
        left: this.model.isMine(todo) ? 3 : 0, top: this.highlighted(todo) ? 1.5 : 0,
        right: this.highlighted(todo) ? 1.5 : 0, bottom: this.highlighted(todo) ? 1.5 : 0
      },
      color: this.highlighted(todo) || this.model.isMine(todo) ? $r('app.color.accent') : Color.Transparent
    })
    .onClick(() => { this.openDetail(todo) })
    .accessibilityDescription(TODO_MENU_HINT)
    .gesture(LongPressGesture({ duration: 500, repeat: false })
      .onAction(() => { this.arm(todo.id) })
      .onActionEnd(() => { this.releasePress(todo.id) })
      .onActionCancel(() => { this.cancelPress(todo.id) }))
    .onTouch((event: TouchEvent) => { this.pressTouch(todo, event) })
  }

  private scopeNames(todo: Todo): string {
    return todo.members.map((user: User) => this.model.isSelf(user) ? '我' : this.model.memberName(user)).join('、')
  }

  // A standalone list nobody has joined yet still says who can see it.
  private sharingNames(todo: Todo): string {
    return todo.members.length > 1 ? this.scopeNames(todo) : '目前仅自己可见'
  }

  private groupRows(shared: boolean): Todo[] {
    return this.model.rows().filter((row: Todo) => this.model.shared(row) === shared)
  }

  private createList(shared: boolean): void {
    this.input = ''
    this.model.beginCreation()
    if (shared) this.model.choosePeople()
  }

  @Builder
  boardGroup(shared: boolean, after: boolean = false) {
    if (this.groupRows(shared).length || this.model.filter === '全部') {
      // 设计 .set + .set：组间 12 + 1px 分隔线 + 6。
      if (after) {
        Divider().strokeWidth(1).color($r('app.color.line')).margin({ top: 12, bottom: 6 })
      }
      Row({ space: 10 }) {
        // 设计 .tile：30×30 圆角 9 的浅色底，里面是 17 的图标。
        Stack() {
          this.icon(shared ? $r('app.media.ic_user_plus') : $r('app.media.ic_lock'), 17, $r('app.color.secondary_ink'))
        }.width(30).height(30).borderRadius(9).backgroundColor($r('app.color.collaboration_tint'))
        Column() {
          Text(shared ? '单独共享' : '个人').fontSize(16).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
            .lineHeight(23.2).halfLeading(true)
          Text(shared ? '逐张邀请，接受后仅共享该张' : '仅自己可见').fontSize(12).fontColor($r('app.color.secondary_ink'))
            .lineHeight(18.6).halfLeading(true).margin({ top: 3 })
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        if (this.model.filter !== '归档') {
          // 设计 .group-add：44×44、金色底（tint）、金色 18 加号、圆角 13、无描边。
          Button({ type: ButtonType.Normal }) {
            this.icon($r('app.media.ic_plus'), 18, $r('app.color.accent'))
          }.width(44).height(44).padding(0).borderRadius(13).backgroundColor($r('app.color.tint'))
            .accessibilityText(shared ? '新建单独共享清单' : '新建个人清单')
            .opacity(this.model.busy ? 0.55 : 1)
            .hitTestBehavior(this.model.busy ? HitTestMode.None : HitTestMode.Default)
            .onClick(() => { if (!this.model.busy) this.createList(shared) })
        }
      }.width('100%').padding({ top: 10, bottom: 10 })
      if (!this.groupRows(shared).length) {
        // 设计 .phone .set > .hint：左缩进 40，行高 1.55。
        Text('暂无未归档清单').fontSize(12).lineHeight(18.6).halfLeading(true).fontColor($r('app.color.secondary_ink'))
          .padding({ left: 40 })
      } else if (this.model.cards) {
        // 设计 .cards 底部 6，加上每张卡多占 8 行（layoutCards）留下的 8。
        WaterFlow() {
          ForEach(this.groupRows(shared), (todo: Todo) => {
            FlowItem() { this.card(todo) }.width(this.waterfallItemWidth || '100%')
          }, (todo: Todo) => JSON.stringify(todo))
        }.width('100%').columnsTemplate(this.waterfallColumns).columnsGap(WATERFALL_GAP).rowsGap(WATERFALL_GAP).margin({ bottom: 14 })
      } else {
        ForEach(this.groupRows(shared), (todo: Todo, index: number) => {
          // 设计 .swipe-row：整行左移 64 露出删除，不压缩行宽；相邻行之间 1px 分隔线。
          // 删除键放在行尾并用 -64 的左外边距拉回行内，行内容仍按整行宽度排版，键高拉伸到整行。
          Row() {
            Column() { this.listRow(todo) }
              .layoutWeight(1).translate({ x: this.reveal === todo.id ? -64 : 0 })
            if (this.reveal === todo.id && this.model.canDelete(todo.ownerId) && this.model.online && !this.model.blocked(todo)) {
              this.deleteAction(todo, undefined, 64)
            }
          }.width('100%').clip(true)
          .border({ width: { top: index > 0 ? 1 : 0 }, color: $r('app.color.line') })
          .priorityGesture(PanGesture({ direction: PanDirection.Horizontal, distance: 22 })
            .onActionEnd((event: GestureEvent) => { this.reveal = event.offsetX < 0 && this.model.canDelete(todo.ownerId) && this.model.online && !this.model.blocked(todo) ? todo.id : '' }))
        }, (todo: Todo) => JSON.stringify(todo))
      }
    }
  }

  @Builder
  board() {
    // 设计稿 boardView 页头：左栏 44×44 头像按钮（内含 30 圆头像），标题居中于中间栏，
    // 右栏两个 44×44 图标按钮、间距 2；整栏左右各外扩 6 以贴合 10px 边距。
    // 导航是下面这个 Column 的第一个子节点：board() 只留一个根节点，页面外层的 8 间距
    // 才不会漏进导航与筛选分段之间（设计 segment [16,46,358,96] 紧贴导航）。
    Column({ space: 0 }) {
      Row({ space: 4 }) {
        Row() {
          Button({ type: ButtonType.Circle }) {
            Text(this.model.username.slice(0, 1)).width(30).height(30).borderRadius(15).textAlign(TextAlign.Center)
              .fontSize(14).lineHeight(14).halfLeading(true).fontWeight(FontWeight.Bold).fontColor(Color.White).backgroundColor('#6E685C')
          }.width(44).height(44).padding(0).backgroundColor(Color.Transparent).accessibilityText('账户')
            .onClick(() => { this.panel = '账户' })
        }.constraintSize({ minWidth: 62 })
        Text('相互记').layoutWeight(1).textAlign(TextAlign.Center).fontSize(14).fontWeight(FontWeight.Bold).lineHeight(22.4).halfLeading(true)
          .fontColor($r('app.color.ink'))
        Row({ space: 2 }) {
          Button() { this.icon($r('app.media.ic_user_plus'), 18, $r('app.color.accent')) }.width(44).height(44)
            .backgroundColor(Color.Transparent).padding(0).accessibilityText('建立关系').onClick(() => { this.panel = '统一切换前' })
          Stack({ alignContent: Alignment.TopEnd }) {
            Button() { this.icon($r('app.media.ic_more'), 18, $r('app.color.accent')) }
              .width(44).height(44).padding(0).backgroundColor(Color.Transparent)
              .fontColor($r('app.color.accent')).accessibilityText('更多')
            if (this.model.incoming.length) {
              Text(this.model.incoming.length.toString()).fontSize(10).lineHeight(16).halfLeading(true).fontWeight(FontWeight.Bold).textAlign(TextAlign.Center)
                .constraintSize({ minWidth: 15 }).height(15).padding({ left: 4, right: 4 }).borderRadius(7.5)
                .margin({ top: 5, right: 4 }).backgroundColor($r('app.color.accent')).fontColor($r('app.color.paper'))
            }
          }.onClick(() => { this.panel = '更多' })
        }.constraintSize({ minWidth: 62 }).height(44)
      }.width('calc(100% + 12vp)').margin({ left: -6 }).alignSelf(ItemAlign.Start).height(46)
      // 设计稿：筛选分段紧贴导航（segment [16,46,358,96]），工具行到分组头 6（146 → 152）。
      BoardControls({ model: this.model, relation: () => { this.panel = '统一切换前' } })
        .bindSheet(this.menuId !== '', this.boardMenu(), {
          height: SheetSize.FIT_CONTENT, showClose: false, dragBar: false,
          backgroundColor: Color.Transparent, maskColor: '#4214120E', onDisappear: () => { this.closeBoardMenu() }
        })
      if (this.model.incoming.length && this.model.incoming[0].id !== this.hiddenInvite) {
        Row({ space: 8 }) {
          // 设计 .invite-hint：上下 4、左右 10 的内边距，18 的图标，12.5px/620 的金色文字，下外边距 8。
          this.icon($r('app.media.ic_users'), 18, $r('app.color.collaboration_accent'))
          Text(this.model.incoming.length + ' 份邀请待确认').fontSize(12.5).fontWeight(FontWeight.Bold).lineHeight(20).halfLeading(true).fontColor($r('app.color.collaboration_accent'))
            .layoutWeight(1).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })

          // 设计稿是 18×18 的细线 i-x 图标（描边 1.7 / viewBox 24，圆头），不是「×」字形。
          // 设计稿里图标带 4vp 右外边距居中、并且按基线对齐，比按钮正中偏左 2、偏下约 1.4。
          Button() { Row() { this.icon($r('app.media.ic_close'), 18, $r('app.color.accent')) }.offset({ x: -2, y: 1.4 }) }.width(44).height(44).padding(0).backgroundColor(Color.Transparent)
            .accessibilityText('收起邀请提示').onClick(() => { this.hiddenInvite = this.model.incoming[0].id })
        }.width('100%').padding({ left: 10, right: 10, top: 4, bottom: 4 }).margin({ bottom: 8 }).borderRadius(10).backgroundColor($r('app.color.collaboration_banner'))
        .accessibilityText(this.invitationBanner())
        .onClick(() => {
          this.previewId = ''
          this.model.navigate('invitations')
        })
      }
      if (!this.model.todos.length && this.model.filter === '全部') {
        // 设计 .empty：内边距 56/16/20，元素间距 10；图标 30，标题 15，按钮圆角 13。
        Column({ space: 10 }) {
          this.icon($r('app.media.ic_checklist'), 30, $r('app.color.secondary_ink'))
          Text('先记一件自己的事').fontSize(15).lineHeight(24).halfLeading(true).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
          Button('新建个人清单', { type: ButtonType.Normal }).height(44).width('100%').borderRadius(13)
            .fontSize(14).fontWeight(FontWeight.Bold)
            .backgroundColor($r('app.color.action')).fontColor($r('app.color.strong_ink')).onClick(() => { this.createList(false) })
          Button('建立关系', { type: ButtonType.Normal }).height(44).padding(0)
            .fontSize(12.5).fontWeight(FontWeight.Bold).fontColor($r('app.color.accent'))
            .backgroundColor(Color.Transparent)
            .onClick(() => { this.panel = '统一切换前' })
        }.width('100%').padding({ top: 56, left: 16, right: 16 })
      } else {
        Scroll() {
          Column() {
            if (!this.model.rows().length) {
              // 设计 .hint：11.5px / 1.55 = 17.8。
              this.small(this.model.filter === '归档' ? '暂无归档清单' : '暂无清单', 17.8, 11.5)
            } else {
              if (this.groupRows(false).length) {
                this.boardGroup(false)
                this.boardGroup(true, true)
              } else {
                this.boardGroup(true)
                this.boardGroup(false, true)
              }
            }
          }.width('100%').alignItems(HorizontalAlign.Start)
        }.width('100%').layoutWeight(1).align(Alignment.Top)
          .onSizeChange((_old: SizeOptions, current: SizeOptions) => {
            if (typeof current.width === 'number' && current.width > 0) {
              const columns = current.width >= 600 ? 3 : 2
              this.listWidth = current.width
              this.waterfallItemWidth = (current.width - (columns - 1) * WATERFALL_GAP) / columns
              this.waterfallColumns = '1fr '.repeat(columns).trim()
            }
          })
        this.foot('＋ 新建清单 · 默认个人', () => { this.createList(false) }, () => !this.model.busy, true)
      }
    }.width('100%').layoutWeight(1).alignItems(HorizontalAlign.Start)
  }

  @Builder
  actionPanel() {
    if (this.panel === '统一切换前' || this.panel === '建错地方了？') {
      Column({ space: 0 }) {
        // 设计稿 page() 的导航：整栏 46、左右内边距 10；左栏 62 起、右栏空 72、标题 14px/660 居中于中间栏。
        Row({ space: 4 }) {
          Row() {
            if (this.panel === '建错地方了？') {
              this.navBack('返回', () => { this.panel = '' })
            } else {
              // 设计稿 early 的导航左侧为空（不发明可见控件）；这里只在原位置留一个 44×44、
              // 透明度 0、仅无障碍可见的「返回」热区，用户仍可用系统返回键 / 返回手势关闭这一页。
              Button({ type: ButtonType.Normal }).width(44).height(44).padding(0).backgroundColor(Color.Transparent)
                .opacity(0).accessibilityText('返回').onClick(() => { this.panel = '' })
            }
          }.constraintSize({ minWidth: 62 })
          Text(this.panel).layoutWeight(1).textAlign(TextAlign.Center).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis }).fontSize(14).fontWeight(FontWeight.Bold).lineHeight(22.4).halfLeading(true)
            .fontColor($r('app.color.ink'))
          Row().width(72)
        }.width('100%').padding({ left: 10, right: 10 }).height(46)
        Scroll() {
          // 设计 .scroll.sheet：上内边距 6、左右 16、下 12；.sheet .group 间距 8、内边距 12/0/4、margin-bottom 8，
          // 第二个块起有 1px 上边线（.group:first-of-type 没有）。
          Column({ space: 0 }) {
            if (this.panel === '统一切换前') {
              Column({ space: 8 }) {
                this.groupTitle('当前版本', true)
                this.notice('关系协作将在统一切换后开放。')
                this.small('仍可按原规则使用个人与协作清单。旧邀请码仍按原期限有效，暂不更改分类或权限。', 20.4)
              }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: 12, bottom: 4 }).margin({ bottom: 8 })
              Column({ space: 8 }) {
                this.groupTitle('提前安装的设备', true)
                this.small('请留意原安装渠道的切换时间。切换后旧页面上的确认失效，请联网核对后重新操作。', 20.4)
              }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: 12, bottom: 4 }).margin({ bottom: 8 })
                .border({ width: { top: 1 }, color: $r('app.color.line') })
            } else if (this.model.current()) {
              this.rebuildActions(this.model.current()!)
            }
          }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: 6, left: 16, right: 16, bottom: 12 })
        }.width('100%').layoutWeight(1).align(Alignment.Top)
      }.width('100%').height('100%').backgroundColor($r('app.color.paper'))
    } else {
      this.menuPanel()
    }
  }

  @Builder
  rebuildActions(todo: Todo) {
    // 设计稿 wrong：单个块（无上边线），块标题是清单标题；主按钮是 .commit，
    // 「另行删除原件」是 .ghost danger（subtle 底、圆角 12、13.5px Bold、danger 色、无描边）。
    Column({ space: 8 }) {
      this.groupTitle(todo.title, true)
      this.notice('请在正确位置手动新建空清单，原件、成员和历史保留在原处。')
      this.commit('手动新建空清单', () => { this.panel = ''; this.createList(false) })
      this.small('删除原件对所有成员生效，无法收回别人已看过的内容。', 20.4)
      if (this.model.canDelete(todo.ownerId) && this.model.online && !this.model.blocked(todo)) {
        this.ghost('另行删除原件', () => { this.confirmDelete(todo) }, true)
      } else if (!this.model.canDelete(todo.ownerId)) {
        // 设计稿的兜底说明（canDelete 为假时）；离线 / 被锁时仍按现有实现不出现按钮。
        this.small('当前不能删除原件。', 20.4)
      }
    }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: 12, bottom: 4 }).margin({ bottom: 8 })
  }

  private applyDelete(): void {
    const todo = this.model.find(this.deletingList)
    const item = todo?.items.find((candidate: Item) => candidate.id === this.deletingItem)
    this.panel = ''
    if (!todo || (this.deletingItem && !item) || this.model.blocked(todo) || this.model.busy || !this.model.online) return
    if (this.model.canDelete(item ? item.creatorId : todo.ownerId)) this.model.delete(todo, item)
  }
  @Builder
  deleteAction(todo: Todo, item?: Item, overlap: number = 0) {
    // 设计稿 .swipe-delete：宽 64、通栏高（行多高就多高，不再写死 64）、danger-fill 底、danger 字。
    // K3：不用 enabled(false)（系统会再乘 0.4），改为透明度 .55 + 命中拦截 + 点击守卫。
    Button('删除', { type: ButtonType.Normal }).width(64).borderRadius(0)
      .alignSelf(ItemAlign.Stretch).constraintSize({ minHeight: item ? 44 : 64 }).margin({ left: -overlap })
      // 设计稿 .swipe-delete 是 font: inherit（正文 15px）；不写 fontSize 时 ArkUI 的 Button 默认 16fp。
      .fontSize(15).fontWeight(FontWeight.Normal)
      .backgroundColor($r('app.color.danger_tint')).fontColor($r('app.color.collaboration_danger'))
      .opacity(this.model.busy || !this.model.online || this.model.blocked(todo) ? 0.55 : 1)
      .hitTestBehavior(this.model.busy || !this.model.online || this.model.blocked(todo) ? HitTestMode.None : HitTestMode.Default)
      .onClick(() => { if (!this.model.busy && this.model.online && !this.model.blocked(todo)) this.confirmDelete(todo, item) })
  }
  private actor(record: CheckRecord): User {
    return { id: record.actorId, name: record.actorName }
  }

  @Builder
  itemHistory(item: Item) {
    Column() {
      Column() {
        ForEach(this.model.recordRows(item), (entry: CheckRecord, index: number) => {
          Row({ space: 4 }) {
            MemberAvatar({ user: this.actor(entry), model: this.model, diameter: 16 })
            Text() {
              Span(entry.actorName + (this.model.isSelf(this.actor(entry)) ? '（我）' : '') + ' ')
              Span(actionLabel(entry)).fontWeight(FontWeight.Bold)
                .fontColor(entry.action === 'check' ? $r('app.color.check') : $r('app.color.secondary_ink'))
            }.layoutWeight(1).fontSize(12).lineHeight(19.2).halfLeading(true).fontColor($r('app.color.secondary_ink'))
            Text(recordTime(entry.at)).fontSize(11).lineHeight(17.6).halfLeading(true).fontColor($r('app.color.secondary_ink'))
          }.width('100%').constraintSize({ minHeight: 19 }).margin({ top: index > 0 ? 6 : 0 }).accessibilityGroup(true)
        }, (entry: CheckRecord) => JSON.stringify(entry))
        if ((item.recordCount ?? 0) > 1) {
          // 设计 .history .linkbtn：文字贴左（text-align:left）、12.5px/620，手机内最小 44×44。
          // K3：加载中不用 enabled(false)，改为透明度 .55 + 命中拦截 + 点击守卫。
          Button({ type: ButtonType.Normal }) {
            Row() {
              Text(this.model.historyLabel(item)).fontSize(12.5).fontWeight(FontWeight.Bold).lineHeight(20).halfLeading(true)
                .fontColor($r('app.color.accent'))
            }.constraintSize({ minWidth: 44 }).justifyContent(FlexAlign.Start)
          }.height(44).padding(0).backgroundColor(Color.Transparent)
            .opacity(this.model.history(item)?.loading ? 0.55 : 1)
            .hitTestBehavior(this.model.history(item)?.loading ? HitTestMode.None : HitTestMode.Default)
            .onClick(() => { if (!this.model.history(item)?.loading) this.model.toggleHistory(item) })
        }
      }.alignItems(HorizontalAlign.Start).width('100%').padding({ left: 8 })
        .border({ width: { left: 2 }, color: $r('app.color.line') })
    }.alignItems(HorizontalAlign.Start).width('100%').padding({ left: 44, right: 0, bottom: 10 })
  }

  @Builder
  lockBanner(todo: Todo, marginTop: number = 0) {
    if (todo.lock && !todo.lock.mine) {
      // 设计 .banner：间距 9、内边距 9/10、圆角 10（手机）；标题 13px/700、说明 11px/1.4、标签 10.5px/720 贴顶。
      // 高度 = 9 + (20.8 + 1 + 15.4) + 9 = 55.2（设计节点 [16,215,358,270]）。
      Row({ space: 9 }) {
        this.icon($r('app.media.ic_lock'), 18, $r('app.color.accent'))
        Column({ space: 1 }) {
          Text(todo.lock.name + '正在编辑').fontSize(13).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            .fontWeight(FontWeight.Bold).lineHeight(20.8).halfLeading(true).fontColor($r('app.color.accent'))
          Text(this.model.page === 'read' ? '当前只读，锁释放后可编辑' : '保存或取消后，你可以修改事项')
            .fontSize(11).lineHeight(15.4).halfLeading(true).fontColor($r('app.color.accent'))
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        Text('只读').fontSize(10.5).fontWeight(FontWeight.Bold).lineHeight(16.8).halfLeading(true).alignSelf(ItemAlign.Start).padding({ left: 6, right: 6, top: 2, bottom: 2 }).borderRadius(6).backgroundColor($r('app.color.paper'))
          .fontColor($r('app.color.accent'))
      }.padding({ top: 9, bottom: 9, left: 10, right: 10 }).width('100%').borderRadius(10).backgroundColor($r('app.color.tint'))
        .margin({ top: marginTop })
    } else if (todo.lock) {
      this.notice('你正在编辑 · 此 Todo 已锁定')
    }
  }

  @Builder
  detailContent(todo: Todo) {
    // 设计稿：导航 46 → 归档横幅（在 detail-head 之外，紧贴导航）→ detail-head（上内边距 2、元素间距 9）
    // → 事项列表（间距 9 + margin-top 8 = 17）→ 页脚（通栏 1px 上边线）。
    Column({ space: 0 }) {
      this.detailBar(todo)
      if (todo.archivedByMe) {
        // 设计稿 detailView 的归档横幅：.banner 换成 subtle 底 + muted 字色（图标、标题、说明都继承 muted），
        // 图标 18、间距 9、内边距 9/10、圆角 10；strong 13px/700（行盒 20.8）、small 11px/1.4（行盒 15.4）、
        // 两行间距 1；右侧是 .linkbtn「取消归档」（12.5px/620 → Bold、金色、50×44）。
        Row({ space: 9 }) {
          this.icon($r('app.media.ic_archive'), 18, $r('app.color.secondary_ink'))
          Column({ space: 1 }) {
            Text('已归档').fontSize(13).fontWeight(FontWeight.Bold).lineHeight(20.8).halfLeading(true).fontColor($r('app.color.secondary_ink'))
            this.small('取消归档后会重新出现在面板', 15.4, 11)
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          this.linkButton('取消归档', () => { this.model.archive(todo) })
        }.width('100%').padding({ left: 10, right: 10, top: 9, bottom: 9 }).borderRadius(10).backgroundColor($r('app.color.collaboration_tint'))
      }
      Column({ space: 9 }) {
        this.small(this.model.shared(todo) ? '单独共享' : '个人', 17.8, 11.5)
        if (this.model.shared(todo)) {
          // 设计 .who：margin-top 3。
          Row() { this.small(this.sharingNames(todo), 18.4, 11.5) }.margin({ top: 3 })
        }
        Row({ space: 4 }) {
          this.icon($r('app.media.ic_clock'), 12, $r('app.color.secondary_ink'))
          this.small(creationTime(todo.createdAt), 18.4, 11.5)
        }
        Row({ space: 8 }) {
          // 设计 .h1：letter-spacing -0.03em（20px 时 -0.6）。
          Text(todo.title).fontSize(20).fontWeight(FontWeight.Bold).lineHeight(23).halfLeading(true).letterSpacing(-0.6)
            .fontColor($r('app.color.ink'))
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).flexShrink(1)
          if (todo.titleVersion !== undefined) {
            this.icon(this.model.blocked(todo) ? $r('app.media.ic_lock') : $r('app.media.ic_chevron_right'), 16, $r('app.color.secondary_ink'))
          }
        }.width('100%').constraintSize({ minHeight: 44 }).accessibilityDescription('编辑标题，长按打开更多操作')
          .enabled(todo.titleVersion !== undefined && !this.model.busy)
          .bindContextMenu(this.detailMenu(todo), ResponseType.LongPress)
          .onClick(() => { if (this.model.online && !this.model.blocked(todo)) this.model.editTitle() })
        if (todo.items.length) {
          // 设计 .progress：12.5px/20 的行盒 + 间距 9 + 5 高的轨道。
          Row({ space: 9 }) {
            this.small('已完成 ' + this.model.progress(todo), 20, 12.5)
            Progress({ value: todo.items.filter((item: Item) => item.done).length, total: todo.items.length,
              type: ProgressType.Linear }).style({ strokeWidth: 5 }).layoutWeight(1).color($r('app.color.check')).backgroundColor($r('app.color.line'))
          }.width('100%')
        } else {
          this.small('暂无事项', 20, 12.5)
        }
        this.lockBanner(todo)
        if (!todo.items.length) {
          // 设计 .empty（内联 padding: 36px 0 12px）：进度行下 9 + 上内边距 36，标题落在 220。
          Column() {
            Text('暂无事项').width('100%').textAlign(TextAlign.Center).fontSize(15).lineHeight(24).halfLeading(true).fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.ink'))
          }.width('100%').padding({ top: 36, bottom: 12 })
        }
        if (this.model.draft) {
          this.action('继续本机草稿', () => { this.model.resume() })
        }
      }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: 2 })
      List() {
      ForEach(this.model.orderedItems(todo), (record: Item) => {
        ListItem() {
          Column() {
            Row() {
              this.check(todo, record, DETAIL_CHECK)
              // 设计 .item：内边距 6/0；文本列 14.5px/1.3 + 2 + 12.5px/1.55，行盒 19 + 2 + 19。
              // 单行 44（勾选圈点击区决定）、两行 52、换行 50，加 1vp 下边线后是 45 / 53 / 51。
              Column({ space: 2 }) {
                Text(record.text.split('\n')[0]).fontSize(14.5).fontWeight(FontWeight.Bold).lineHeight(18.85).halfLeading(true)
                  .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
                  .fontColor(record.done ? $r('app.color.secondary_ink') : $r('app.color.ink'))
                  .decoration({ type: record.done ? TextDecorationType.LineThrough : TextDecorationType.None, color: $r('app.color.secondary_ink') })
                if (record.text.includes('\n')) {
                  Text(record.text.split('\n')[1]).fontSize(12.5).lineHeight(19.4).halfLeading(true).fontColor($r('app.color.secondary_ink'))
                    .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                }
              }.layoutWeight(1).padding({ top: 6, bottom: 6 })
              .alignItems(HorizontalAlign.Start).onClick(() => { this.model.start(record) })
              Row() {
                this.icon(this.model.blocked(todo) ? $r('app.media.ic_lock') : $r('app.media.ic_chevron_right'), 14, $r('app.color.secondary_ink'))
              }.height(44).margin({ left: 6 }).onClick(() => { this.model.start(record) })
              if (this.reveal === record.id && this.model.canDelete(record.creatorId) && this.model.online && !this.model.blocked(todo)) {
                this.deleteAction(todo, record)
              }
            }.width('100%').constraintSize({ minHeight: 44 })
            .backgroundColor($r('app.color.paper'))
            if (record.lastRecord) { this.itemHistory(record) }
            Divider().strokeWidth(1).color($r('app.color.line'))
          }.width('100%')
        }.priorityGesture(PanGesture({ direction: PanDirection.Horizontal, distance: 22 })
          .onActionEnd((event: GestureEvent) => { this.reveal = event.offsetX < 0 ? record.id : '' }))
      }, (record: Item) => JSON.stringify(record) + JSON.stringify(todo.lock))
      ListItem() {
        // 设计稿：这两条是滚动区的直接子元素——通栏 342×44 的 .linkbtn（12.5px/620）。
        Column({ space: 9 }) {
          this.linkButton('建错地方了？', () => { this.panel = '建错地方了？' }, false, true)
          if (this.model.canDelete(todo.ownerId) && !this.model.blocked(todo)) {
            this.linkButton('删除整张清单', () => { this.confirmDelete(todo) }, true, true, () => this.model.online)
          }
        }.width('100%').margin({ top: todo.items.length ? 9 : 0 })
      }
    }.width('100%').layoutWeight(1).margin({ top: todo.items.length ? 17 : 9 })
      // 设计 .detail-foot + .phone .detail-foot：通栏 1px 上边线、上 8 左右 16；
      // 按钮是 .ghost（18 的加号 + 5 间距 + 文案，没有「＋」前缀）。
      Column() {
        this.ghost(this.model.blocked(todo) ? '写一条草稿' : '添加事项', () => { this.model.start() }, false, $r('app.media.ic_plus'))
      }.width('calc(100% + 32vp)').margin({ left: -16 }).padding({ top: 8, left: 16, right: 16 })
        .border({ width: { top: 1 }, color: $r('app.color.line') })
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
  @Builder
  detailMenu(todo: Todo) {
    Menu() {
      MenuItem({ content: '编辑标题' }).enabled(this.model.online && !this.model.busy && !this.model.blocked(todo))
        .onClick(() => { this.model.editTitle() })
      if (this.model.canDelete(todo.ownerId)) {
        MenuItem({ content: '删除 Todo' }).enabled(this.model.online && !this.model.busy && !this.model.blocked(todo))
          .contentFontColor($r('app.color.collaboration_danger')).onClick(() => { this.confirmDelete(todo) })
      }
    }
  }
  private confirmDelete(todo: Todo, item?: Item): void {
    this.deletingList = todo.id
    this.deletingItem = item?.id ?? ''
    this.reveal = ''
    this.panel = '永久删除「' + (item ? item.text.split('\n').join(' ') : todo.title) + '」？'
  }

  @Builder
  edit() {
    // 导航在滚动区之外（pageNav）；这里只有清单信息行和正文，页面外层的 12 间距不应漏进来。
    Column({ space: 0 }) {
      // 设计稿 .context > span：图标 14、间距 5；文字节点把图标位置也算进自己的框，和设计的 span 一致。
      Row() {
        Stack({ alignContent: Alignment.Start }) {
          Text(this.model.current()?.title ?? '').fontSize(12).lineHeight(19.2).halfLeading(true).fontColor($r('app.color.secondary_ink'))
            .padding({ left: 19 }).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          this.icon($r('app.media.ic_checklist'), 14, $r('app.color.secondary_ink'))
        }.layoutWeight(1)
        // 设计稿 .tag：10.5px/720（设备上用 Bold）、上下 2 左右 6、圆角 6、gold-fill 底。
        Text(this.model.draft?.lease ? '已锁定 Todo' : (this.model.current()?.lock || this.model.draft?.pending ? '本地草稿' : '新增事项'))
          .fontSize(10.5).fontWeight(FontWeight.Bold).lineHeight(16.8).halfLeading(true).padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .borderRadius(6).fontColor($r('app.color.accent')).backgroundColor($r('app.color.tint'))
      }.width('100%').padding({ top: 9, bottom: 9 }).border({ width: { bottom: 1 }, color: $r('app.color.line') })
      if (this.model.editingTitle()) {
        // 设计 .field + .input：标签 12px/680（设备上 Bold）弱化色、间距 6；
        // 输入框最小高 42、1px input_line 描边、圆角 10、14.5px、paper 底、左右内边距 11。
        Column({ space: 6 }) {
          Text('Todo 标题').fontSize(12).fontWeight(FontWeight.Bold).lineHeight(19.2).halfLeading(true)
            .fontColor($r('app.color.secondary_ink'))
          // 设计稿的标题输入没有 placeholder，maxlength 60。
          TextInput({ text: this.model.editingText }).maxLength(60)
            .height(42).borderRadius(10).fontSize(14.5).padding({ left: 11, right: 11 })
            .placeholderFont({ size: 14.5 })
            .backgroundColor($r('app.color.paper')).fontColor($r('app.color.ink'))
            .border({ width: 1, color: $r('app.color.input_line') })
            .defaultFocus(true).enabled(!this.model.busy && !this.model.draft?.pending)
            .onChange((v: string) => { this.model.changeText(v) })
        }.width('100%').alignItems(HorizontalAlign.Start)
      } else {
        // 设计稿 .writing：通栏（左右各外扩 16 抵掉页面内边距）、14/16/6 内边距、16.5px/1.6，
        // flex:1 占满到底、最小 150（设计节点 TEXTAREA [0,86,374,756]）。
        // 上内边距写 12 而不是设计的 14：TextArea 不参与 halfLeading，26.4 的行盒把 leading 全加在
        // 行上方，字形比 CSS 的 half-leading 模型低约 1.9vp；这里抵掉它，元素框不变。不要改回 14。
        TextArea({ text: this.model.editingText, placeholder: '写下你要做的事…' }).maxLength(1200)
          .width('calc(100% + 32vp)').margin({ left: -16 }).padding({ left: 16, right: 16, top: 12, bottom: 6 })
          .backgroundColor($r('app.color.paper')).fontColor($r('app.color.ink')).fontSize(16.5).lineHeight(26.4)
          // 占位文字有自己的字体（placeholderFont），不写时按 16fp 渲染而不是组件的 16.5。
          .placeholderFont({ size: 16.5 })
          .placeholderColor($r('app.color.secondary_ink')).layoutWeight(1).constraintSize({ minHeight: 150 })
          .defaultFocus(true).enabled(!this.model.busy && !this.model.draft?.pending)
          .onChange((v: string) => { this.model.changeText(v) })
      }
    }.width('100%').alignItems(HorizontalAlign.Start).layoutWeight(1)
    if (this.model.draft?.pending) { this.small('上次保存等待确认，点「完成」重试。') }
    if (this.model.editingText && !this.model.online) {
      this.action('保留草稿并返回', () => { this.model.leaveDraft(false) })
    }
  }
  private cancelEdit(): void {
    const todo = this.model.current()
    const draft = this.model.draft
    if (!todo || !draft) return
    if (draft.pending) { this.model.leaveDraft(false); return }
    const saved = this.model.editingTitle() ? todo.title : todo.items.find((row: Item) => row.id === draft.itemId)?.text ?? ''
    if (saved === this.model.editingText) { this.model.leaveDraft(true); return }
    this.getUIContext().showAlertDialog({ title: '放弃本次修改？', message: '这次输入的内容不会保存。',
      primaryButton: { value: '继续编辑', action: () => {} },
      secondaryButton: { value: '放弃修改', action: () => { this.model.leaveDraft(true) } } })
  }
  @Builder
  reviewConflict() {
    this.action('返回编辑', () => { this.revisingConflict = true })
    this.heading(this.model.editingTitle() ? '标题冲突' : '正文冲突')
    this.notice((this.model.editingTitle() ? '最新标题\n' : '最新正文\n') + this.model.conflict)
    this.notice('本地草稿\n' + this.model.editingText)
    this.action('保留最新版', () => { this.model.leaveDraft(true) })
    this.action('保存我的草稿', () => { this.model.confirmMerge() }, true, () => !!this.model.editingText.trim())
  }
  @Builder
  read(todo: Todo) {
    Column({ space: 0 }) {
      // 设计 readView：锁横幅距导航下沿 4；正文 .read-text 上下内边距 14，
      // 首行 20px/1.4 加粗、下边距 6，其余 16px/1.65；「编辑」只在导航右栏出现。
      this.lockBanner(todo, 4)
      ForEach(todo.items.filter((r: Item) => r.id === this.model.readId), (record: Item) => {
        Column({ space: 0 }) {
          Text(record.text.split('\n')[0]).fontSize(20).lineHeight(28).halfLeading(true).fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.ink')).width('100%').margin({ bottom: 6 })
          if (record.text.includes('\n')) {
            Text(record.text.substring(record.text.indexOf('\n') + 1)).fontSize(16).lineHeight(26.4).halfLeading(true)
              .fontColor($r('app.color.ink')).width('100%')
          }
        }.width('100%').padding({ top: 14, bottom: 14 })
      }, (record: Item) => JSON.stringify(record) + JSON.stringify(todo.lock))
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
  @Builder
  members(todo: Todo) {
    Column({ space: 0 }) {
      this.notice(this.model.shared(todo) ? '只共享这张清单。关系和其他清单不受影响。' : IRREVERSIBLE)
      Divider().strokeWidth(1).color($r('app.color.line'))
      Column({ space: 8 }) {
        this.groupTitle('成员')
        ForEach(todo.members, (user: User) => {
          Row({ space: 9 }) {
            MemberAvatar({ user: user, model: this.model, diameter: 26 })
            if (this.model.isSelf(user)) {
              Text(this.model.memberName(user)).fontSize(12.5).fontWeight(FontWeight.Bold).lineHeight(20).halfLeading(true)
                .fontColor($r('app.color.accent')).layoutWeight(1).height(44)
                .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            } else {
              Text(this.model.memberName(user)).fontSize(12.5).fontWeight(FontWeight.Bold).lineHeight(20).halfLeading(true)
                .fontColor($r('app.color.accent')).layoutWeight(1).height(44)
                .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
                .onClick(() => { this.model.openMemberProfile(user) })
            }
            Text(user.id === todo.ownerId ? '创建者' : '成员').fontSize(11.5).lineHeight(18.4).halfLeading(true)
              .fontColor($r('app.color.secondary_ink'))
            if (user.id !== todo.ownerId && this.model.canDelete(todo.ownerId)) {
              this.linkButton('移除', () => {
                this.getUIContext().showAlertDialog({
                  title: '移除' + this.model.memberName(user) + '？', message: '此成员将失去对此 Todo 的访问权限。',
                  primaryButton: { value: '取消', action: () => {} },
                  secondaryButton: { value: '移除成员', action: () => { this.model.removeMember(user.id) } }
                })
              }, true)
            }
          }.width('100%').constraintSize({ minHeight: 44 })
        }, (user: User) => JSON.stringify(user))
      }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: 12, bottom: 4 })

      if (this.model.canDelete(todo.ownerId)) {
        Column({ space: 8 }) {
          this.groupTitle('定向邀请')
          if (todo.members.length >= 50) {
            this.small('成员已满', 17.8)
          }
          // 输入框直接读 this.inviteUsername：按值传参的 @Builder 不会随状态刷新，
          // 点下面的快捷按钮填入用户名时输入框不会跟着变。
          Column({ space: 6 }) {
            Text('用户名').fontSize(12).fontWeight(FontWeight.Bold).lineHeight(19.2).halfLeading(true).fontColor($r('app.color.secondary_ink'))
            TextInput({ text: this.inviteUsername }).maxLength(40).enabled(!this.model.busy && todo.members.length < 50)
              .accessibilityText('用户名').height(42).borderRadius(10).fontSize(14.5).padding({ left: 11, right: 11 })
              .backgroundColor($r('app.color.paper')).border({ width: 1, color: $r('app.color.input_line') })
              .onChange((value: string) => { this.inviteUsername = value })
          }.width('100%').alignItems(HorizontalAlign.Start)
          // 设计稿 .actions：最近协作人快捷填入用户名（不含已是成员的人）；为空时仍保留上下各 8 的间距。
          Row({ space: 8 }) {
            ForEach(this.model.recent.filter((user: RecentCollaborator) =>
              !todo.members.some((member: User) => member.id === user.id)), (user: RecentCollaborator) => {
              this.mini(this.model.memberName(user), () => { this.inviteUsername = this.model.memberName(user) },
                false, () => todo.members.length < 50)
            }, (user: RecentCollaborator) => user.id)
          }.width('100%')
          this.mini('发送邀请', () => {
            if (!this.inviteUsername.trim()) {
              this.model.error = '请填写用户名'
              return
            }
            this.model.sendInvitation(this.inviteUsername).then(() => { if (!this.model.error) this.inviteUsername = '' })
          }, true, () => !this.model.busy && todo.members.length < 50)
        }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: 12, bottom: 4 })
      }
      // 设计稿 membersView 的两个分组之外，过期邀请按契约（collab-invite-archive-v1 4.4）仍要给创建者展示并可撤回，
      // 三端统一单列「已过期」，不并进「待接受」（并进去会把已失效的邀请标成待接受）。
      this.invitationGroup(todo, 'pending', '待接受')
      this.invitationGroup(todo, 'declined', '已拒绝')
      this.invitationGroup(todo, 'expired', '已过期')
      if (this.model.canDelete(todo.ownerId)) {
        Divider().strokeWidth(1).color($r('app.color.line'))
        // 设计稿 membersView：标题 → qr-wrap → share-row → hint → linkbtn（没有邀请码时不画前两项）。
        Column({ space: 8 }) {
          this.groupTitle('链接邀请')
          if (this.model.code) {
            // 设计 .qr-wrap：内容居中、间距 6、上内边距 6 / 下 2；.qr 白卡 168×168（内边距 10 → 矩阵 148）、
            // 圆角 12、阴影 0 1px 6px #00000016；.qr-cap 10.5px；.code 17px/720、字距 .08em、等宽数字、居中。
            Column({ space: 6 }) {
              Column() {
                QRCode(inviteQrPayload(this.model.code)).width(148).height(148)
                  .color(Color.Black).backgroundColor(Color.White).accessibilityText('协作邀请二维码')
              }.width(168).height(168).padding(10).backgroundColor(Color.White).borderRadius(12)
                .shadow({ radius: this.getUIContext().vp2px(6), color: '#16000000', offsetY: this.getUIContext().vp2px(1) })
              Text('邀请二维码示意图').fontSize(10.5).lineHeight(16.8).halfLeading(true).fontColor($r('app.color.secondary_ink'))
              Text(this.model.code).fontSize(17).fontWeight(FontWeight.Bold).letterSpacing(1.36).lineHeight(27.2).halfLeading(true)
                .fontFeature('"tnum" on').fontColor($r('app.color.ink')).copyOption(CopyOptions.LocalDevice)
            }.width('100%').alignItems(HorizontalAlign.Center).padding({ top: 6, bottom: 2 })
            // 设计 .share-row：两列等宽、间距 8，每列是带 14px 图标的 .mini。
            Row({ space: 8 }) {
              Row() { this.shareButton('分享邀请码', $r('app.media.ic_share'), () => { this.shareCode() }) }.layoutWeight(1)
              Row() {
                this.shareButton('复制邀请码', $r('app.media.ic_copy'), () => {
                  pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.model.code))
                    .then(() => { this.model.notice = '已复制邀请码' }).catch(() => { this.model.error = '复制失败，请长按邀请码复制' })
                })
              }.layoutWeight(1)
            }.width('100%')
          }
          Text('邀请码可使用一次，24 小时内有效。对方在「用邀请码加入」中手输或扫码，核对后点「仅加入这张清单」。')
            .fontSize(11.5).lineHeight(17.8).halfLeading(true).fontColor($r('app.color.secondary_ink'))
          // 两个分支分开写：按值传参的 @Builder 不会随状态刷新，生成码后文案要能换成「生成新的邀请码」。
          if (this.model.code) {
            this.linkButton('生成新的邀请码', () => { this.model.invite() }, false, true)
          } else {
            this.linkButton('生成邀请码', () => { this.model.invite() }, false, true)
          }
        }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: 12, bottom: 4 })
      }
    }.width('100%')
  }
  // 设计 .mini 带图标：44 高、1px line 描边、圆角 10、paper 底、12.5px/620 ink；图标 14 + 间距 5。
  // K3：不用 enabled(false)（系统会再乘 0.4），改为透明度 .55 + 命中拦截 + 点击守卫。
  @Builder
  shareButton(label: string, glyph: Resource, click: () => void) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 5 }) {
        this.icon(glyph, 14, $r('app.color.ink'))
        Text(label).fontSize(12.5).fontWeight(FontWeight.Bold).lineHeight(20).halfLeading(true).fontColor($r('app.color.ink'))
      }
    }.width('100%').height(44).borderRadius(10).padding({ left: 12, right: 12 })
      .backgroundColor($r('app.color.paper')).border({ width: 1, color: $r('app.color.line'), radius: 10 })
      .opacity(this.model.busy ? 0.55 : 1)
      .hitTestBehavior(this.model.busy ? HitTestMode.None : HitTestMode.Default)
      .onClick(() => { if (!this.model.busy) click() })
  }
  private async shareCode(): Promise<void> {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext
    if (!context || !this.model.code) return
    try {
      const data = new systemShare.SharedData({ utd: 'general.plain-text', content: this.model.code })
      await new systemShare.ShareController(data).show(context, {})
    } catch (_) { this.model.notice = '可以长按邀请码复制分享。' }
  }

  private outgoing(todo: Todo, status: string): DirectedInvitation[] {
    // 服务端会把「待接受且已过有效期」的邀请报成 expired；本地也按 expiresAt 兜底算一次，和 Android / iOS 一致。
    return (todo.invites ?? []).filter((entry: DirectedInvitation) => {
      const current = entry.status === 'pending' && entry.expiresAt <= Date.now() ? 'expired' : entry.status
      return current === status
    })
  }

  // 设计稿 membersView 的待接受 / 已拒绝分组：1px 上边线、标题不带人数、头像 26、姓名 14px、右侧 44×44 文字按钮。
  @Builder
  invitationGroup(todo: Todo, status: string, label: string) {
    if (this.outgoing(todo, status).length) {
      Divider().strokeWidth(1).color($r('app.color.line'))
      Column({ space: 8 }) {
        this.groupTitle(label)
        ForEach(this.outgoing(todo, status), (entry: DirectedInvitation) => {
          Row({ space: 9 }) {
            MemberAvatar({ user: entry.invitee, model: this.model, diameter: 26 })
            Text(this.model.memberName(entry.invitee)).fontSize(14).lineHeight(22.4).halfLeading(true).fontColor($r('app.color.ink')).layoutWeight(1)
            if (status !== 'declined') {
              this.linkButton('撤回', () => { this.model.manageInvitation(entry, false) }, true)
            }
            if (status !== 'pending' && this.model.canDelete(todo.ownerId)) {
              this.linkButton('再次邀请', () => { this.model.manageInvitation(entry, true) })
            }
          }.width('100%').constraintSize({ minHeight: 44 })
        }, (entry: DirectedInvitation) => JSON.stringify(entry))
      }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: 12, bottom: 4 })
    }
  }

  private invitationSummary(): string {
    const first = this.model.incoming[0]
    if (!first) return ''
    return this.model.memberName(first.inviter) + '邀请你协作「' + first.todo.title + '」'
  }
  private invitationBanner(): string {
    return this.invitationSummary() +
      (this.model.incoming.length > 1 ? '等 ' + this.model.incoming.length + ' 个邀请' : '')
  }

  // 设计稿 inboxView：.sheet 内边距 6，分组无上边线；整行可点，右侧是 14×18 的尖角。
  @Builder
  inbox() {
    if (this.model.incoming.some((item: IncomingInvitation) => item.id === this.previewId)) {
      ForEach(this.model.incoming.filter((item: IncomingInvitation) => item.id === this.previewId),
        (invitation: IncomingInvitation) => {
          this.invitePreview(invitation.todo.title, this.model.memberName(invitation.inviter), invitation.expiresAt,
            () => { this.previewId = '' }, () => { this.model.respond(invitation, false) })
        }, (invitation: IncomingInvitation) => JSON.stringify(invitation))
    } else {
      Column({ space: 0 }) {
        Column({ space: 8 }) {
          this.groupTitle('收到的邀请', true)
          if (!this.model.incoming.length) {
            Text('暂无邀请').fontSize(12).lineHeight(20.4).halfLeading(true).fontColor($r('app.color.secondary_ink'))
          }
          ForEach(this.model.incoming, (invitation: IncomingInvitation) => {
            Row({ space: 10 }) {
              Row() { this.icon($r('app.media.ic_checklist'), 17, $r('app.color.accent')) }
                .width(30).height(30).justifyContent(FlexAlign.Center).borderRadius(9).backgroundColor($r('app.color.tint'))
              Column() {
                Text(invitation.todo.title).fontSize(16).fontWeight(FontWeight.Bold).lineHeight(23.2).halfLeading(true).fontColor($r('app.color.ink'))
                Text(this.model.memberName(invitation.inviter) + ' · 仅此清单 · 待接受')
                  .fontSize(12).lineHeight(18.6).halfLeading(true).fontColor($r('app.color.secondary_ink')).margin({ top: 3 })
              }.alignItems(HorizontalAlign.Start).layoutWeight(1)
              Image($r('app.media.ic_chevron_right')).width(14).height(18).objectFit(ImageFit.Contain)
                .colorFilter(this.iconTint($r('app.color.secondary_ink'))).accessibilityLevel('no').flexShrink(0)
            }.width('100%').padding({ top: 10, bottom: 10 })
              .accessibilityText(this.model.memberName(invitation.inviter) + '邀请你协作「' + invitation.todo.title + '」')
              .onClick(() => { this.previewId = invitation.id })
          }, (invitation: IncomingInvitation) => JSON.stringify(invitation))
        }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: 12, bottom: 4 }).margin({ top: 6, bottom: 8 })
        this.ghost('用邀请码加入', () => { this.model.openJoin() })
      }.width('100%')
    }
  }

  // 设计稿 recentView：.sheet 内边距 6；提示条上下各 6；分组无上边线；整行可点切换勾选。
  @Builder
  choosePeople() {
    Column({ space: 0 }) {
      this.backBar('最近协作人', '取消', () => { this.model.back() })
      Column({ space: 0 }) {
        this.notice('先选人，再写标题。' + IRREVERSIBLE)
        Column({ space: 8 }) {
          this.groupTitle('当前协作人', true)
          if (!this.model.recent.length) {
            Text('暂无最近协作人。先保存个人清单，再按账号或邀请码邀请。').fontSize(12).lineHeight(20.4).halfLeading(true).fontColor($r('app.color.secondary_ink'))
          }
          ForEach(this.model.visibleRecent(''), (user: RecentCollaborator) => {
            Row({ space: 9 }) {
              MemberAvatar({ user: user, model: this.model, diameter: 26 })
              Text(this.model.memberName(user)).fontSize(14).lineHeight(22.4).halfLeading(true).fontColor($r('app.color.ink')).layoutWeight(1)
              // 设计稿只声明 20×20 和 accent-color；圆角 / 描边 / 对勾取自设计参考图里浏览器原生复选框的渲染：
              // 未选中 1vp #767676 描边 + 白底、圆角 2.3；选中整块 #765014 + 白色对勾。
              // 对勾是实心多边形（短臂楔形、长臂端点平直），顶点为 20×20 方块内的坐标。
              // 勾选状态由行级 onClick 切换，这里只负责画。
              Stack() {
                if (this.model.picked(user)) {
                  Polygon({ width: 20, height: 20 })
                    .points([[5.125, 8.745], [7.89, 11.51], [14.7, 3], [17.33, 5.02], [8.08, 16.33], [2.81, 11.06]])
                    .fill($r('app.color.checkbox_mark'))
                }
              }.width(20).height(20).margin({ left: 4, right: 3 }).borderRadius(2.3)
                .backgroundColor(this.model.picked(user) ? $r('app.color.accent') : $r('app.color.checkbox_fill'))
                .border({ width: 1, color: this.model.picked(user) ? $r('app.color.accent') : $r('app.color.checkbox_ink') })
                .accessibilityText(this.model.memberName(user)).accessibilityChecked(this.model.picked(user))
            }.width('100%').constraintSize({ minHeight: 44 })
              .onClick(() => { this.model.toggleInvitee(user) })
          }, (user: RecentCollaborator) => JSON.stringify(user))
        }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: 12, bottom: 4 }).margin({ bottom: 8 })
        this.ghost('改为仅自己', () => { this.model.invitees = []; this.model.navigate('create') })
      }.padding({ top: 6 })
    }.width('100%')
  }

  @Builder
  memberProfile() {
    // 导航在滚动区之外（pageNav）；这里只有正文，页面外层的 12 间距不应漏进正文。
    Column({ space: 0 }) {
      if (this.model.memberProfile) {
        // 设计稿 .profile-head：上 24 下 16（成员资料没有操作按钮，只有头像）。
        Row() {
          this.avatar(() => this.model.memberProfile?.avatar ?? null, this.model.memberProfile.name, '成员头像')
        }.width('100%').padding({ top: 24, bottom: 16 }).justifyContent(FlexAlign.Center)
          .accessibilityText('刷新资料').onClick(() => { if (!this.model.memberProfileLoading) this.model.loadMemberProfile() })
        Divider().strokeWidth(1).width('100%').color($r('app.color.line'))
        // 设计稿 .group：1px 上边线、上 12 下 4、元素间距 8；两行正文是 15px/1.6。
        Column({ space: 8 }) {
          Text('昵称：' + this.model.memberProfile.name).fontSize(15).lineHeight(24).halfLeading(true).fontColor($r('app.color.ink'))
          Text('性别：' + (this.model.memberProfile.gender ? this.genderLabel(this.model.memberProfile.gender) : '未填写'))
            .fontSize(15).lineHeight(24).halfLeading(true).fontColor($r('app.color.ink'))
        }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: 12, bottom: 4 })
      } else if (this.model.memberProfileError) {
        this.notice(this.model.memberProfileError)
        this.action('刷新资料', () => { this.model.loadMemberProfile() }, false, () => !this.model.memberProfileLoading)
      } else {
        this.small('正在读取成员资料')
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  // Top-of-page feedback on the join page: gold tint, ⓘ icon, the service's own wording.
  // auth 页把它放在「同步服务」分组和主按钮之间（设计 .phone [data-form="auth"] .banner { margin-top: 8px }）。
  @Builder
  banner(marginTop: number = 0) {
    Row({ space: 9 }) {
      this.icon($r('app.media.ic_info'), 18, $r('app.color.accent'))
      Text(this.model.error).fontSize(15).lineHeight(24).halfLeading(true).fontColor($r('app.color.accent')).layoutWeight(1)
    }.width('100%').padding({ top: 9, bottom: 9, left: 10, right: 10 }).borderRadius(10)
      .backgroundColor($r('app.color.collaboration_banner'))
      .margin({ top: marginTop })
  }

  @Builder
  join() {
    Column() {
      if (this.model.error) {
        this.banner()
        Divider().strokeWidth(1).color($r('app.color.line'))
      }
      Column({ space: 8 }) {
        this.groupTitle('邀请码')
        Column({ space: 6 }) {
          Text('输入收到的邀请码').fontSize(12).fontWeight(FontWeight.Bold).lineHeight(19.2).halfLeading(true).fontColor($r('app.color.secondary_ink'))
          TextInput({ text: this.model.joinCode, placeholder: '例如 8A0C2D6E74F190B3', controller: this.joinInput })
            .maxLength(128).height(42).borderRadius(10).fontSize(14.5).padding({ left: 11, right: 11 })
            .placeholderFont({ size: 14.5 })
            .fontColor($r('app.color.ink')).placeholderColor('#757575')
            .backgroundColor($r('app.color.paper')).border({ width: 1, color: $r('app.color.input_line') })
            .accessibilityText('输入收到的邀请码')
            .onChange((value: string) => { this.model.editJoinCode(value) })
        }.width('100%').alignItems(HorizontalAlign.Start)
        Button({ type: ButtonType.Normal }) {
          Row({ space: 5 }) {
            this.icon($r('app.media.ic_camera'), 14, $r('app.color.ink'))
            Text('扫描邀请二维码').fontSize(12.5).fontWeight(FontWeight.Bold).lineHeight(20).halfLeading(true).fontColor($r('app.color.ink'))
          }.alignItems(VerticalAlign.Center)
        }.width('100%').height(44).padding(0).backgroundColor($r('app.color.paper'))
          .border({ width: 1, color: $r('app.color.line'), radius: 10 }).paperDisabled(!this.model.busy)
          .onClick(() => { if (!this.model.busy) this.model.navigate('scan') })
        Text('扫码识别成功后自动回填邀请码，点「查看邀请」核对范围，本人确认后才加入。相机不可用时仍可手动输入。')
          .fontSize(11.5).lineHeight(17.8).halfLeading(true).fontColor($r('app.color.secondary_ink'))
      }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: 12, bottom: 4 })
      Row({ space: 10 }) {
        Row() { this.icon($r('app.media.ic_info'), 16, $r('app.color.accent')) }.margin({ top: 2 })
        Text('已使用、已过期或不属于 TogetherKeep 的邀请码由服务端拒绝，并给出「邀请码无效或已过期」提示。')
          .fontSize(12.5).lineHeight(20).halfLeading(true).layoutWeight(1).fontColor($r('app.color.secondary_ink'))
      }.alignItems(VerticalAlign.Top).width('100%').backgroundColor($r('app.color.collaboration_tint'))
        .border({ width: 1, color: $r('app.color.line'), radius: 12 })
        .padding({ top: 11, bottom: 11, left: 13, right: 13 }).margin({ top: 6 })
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  // 「确认邀请」页：定向邀请与邀请码核对共用同一套布局，不显示成员、事项或操作记录。
  @Builder
  invitePreview(title: string, inviter: string, expiresAt: number, back: () => void, decline: () => void) {
    Column({ space: 0 }) {
      this.backBar('确认邀请', '返回', back)
      Column({ space: 8 }) {
        this.groupTitle('单张清单邀请', true)
        Text(title).fontSize(21).fontWeight(FontWeight.Bold).lineHeight(27.3).halfLeading(true).fontColor($r('app.color.ink'))
        Text('邀请人 ' + inviter).fontSize(15).lineHeight(24).halfLeading(true).fontColor($r('app.color.ink'))
        Text(creationTime(expiresAt) + ' 前有效').fontSize(12).lineHeight(20.4).halfLeading(true).fontColor($r('app.color.secondary_ink'))
        this.notice('只共享这张清单的已有及后续内容，不会建立关系。')
        this.linkButton('拒绝邀请', decline, true, true)
      }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: 12, bottom: 4 }).margin({ top: 6 })
    }.width('100%')
  }

  @Builder
  codePreview() {
    this.invitePreview(this.model.codePreview!.todo.title, this.model.memberName(this.model.codePreview!.inviter),
      this.model.codePreview!.expiresAt, () => { this.model.back() }, () => { this.model.declinePreview() })
  }

  @Builder
  previewPage(join: () => void) {
    Column() {
      Scroll() { this.pageContent() }.width('100%').layoutWeight(1).align(Alignment.Top)
      this.foot('仅加入这张清单', join, () => !this.model.busy)
    }.width('100%').height('100%').backgroundColor($r('app.color.paper'))
  }

  // 设计稿 createView：标题输入 + 共享范围；.sheet 内边距 6，分组 12/4、间距 8，第二组带 1px 上边线。
  @Builder
  createForm() {
    Column({ space: 0 }) {
      this.backBar('新建清单', '取消', () => { this.model.back() })
      // 设计稿 .field { display: grid; gap: 6px }：标签和输入框是同一个 grid 的两个子项，间距 6。
      Column({ space: 6 }) {
        // 设计稿里标签就是 .field 本身（label.field），字号随 .sheet .field 为 13px、墨色常规字重。
        Text('清单标题').fontSize(13).lineHeight(20.8).halfLeading(true).fontColor($r('app.color.ink'))
        TextInput({ text: this.input, placeholder: '例如，周末采购' }).maxLength(60)
          .accessibilityText('清单标题').height(42).borderRadius(10).fontSize(14.5).padding({ left: 11, right: 11 })
          .placeholderFont({ size: 14.5 })
          .fontColor($r('app.color.ink')).placeholderColor('#757575')
          .backgroundColor($r('app.color.paper')).border({ width: 1, color: $r('app.color.input_line') })
          .onChange((value: string) => { this.input = value })
      }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: 12, bottom: 4 }).margin({ top: 6, bottom: 8 })
      Divider().strokeWidth(1).color($r('app.color.line'))
      Column({ space: 8 }) {
        this.groupTitle('共享范围', true)
        Row({ space: 10 }) {
          Row() { this.icon(this.model.invitees.length ? $r('app.media.ic_users') : $r('app.media.ic_lock'), 17, $r('app.color.secondary_ink')) }
            .width(30).height(30).justifyContent(FlexAlign.Center).borderRadius(9).backgroundColor($r('app.color.collaboration_tint'))
          Column() {
            Text(this.model.invitees.length ? '单独共享' : '个人').fontSize(16).fontWeight(FontWeight.Bold).lineHeight(23.2).halfLeading(true).fontColor($r('app.color.ink'))
            Text(this.model.invitees.length ? '逐张邀请，接受后仅共享该张' : '仅自己可见')
              .fontSize(12).lineHeight(18.6).halfLeading(true).fontColor($r('app.color.secondary_ink')).margin({ top: 3 })
          }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        }.width('100%').padding({ top: 10, bottom: 10 })
        if (this.model.invitees.length) {
          // 用 ForEach 按文案重建：按值传参的 @Builder 在分支不变时不会刷新，换了人选提示会停在旧名字上。
          ForEach([this.model.invitees.map((user: User) => this.model.memberName(user)).join('、')], (names: string) => {
            this.notice('将邀请 ' + names + '。' + IRREVERSIBLE)
          }, (names: string) => names)
        }
        Row({ space: 8 }) {
          this.mini('更改范围', () => { this.model.choosePeople() })
          if (this.model.invitees.length) {
            this.mini('更改人选', () => { this.model.choosePeople() })
          }
        }.width('100%')
      }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: 12, bottom: 4 })
    }.width('100%')
  }

  @Builder
  pageContent() {
    Column({ space: this.model.page === 'board' ? 8 :
      (this.model.page === 'members' || this.model.page === 'join' ? 10 : 12) }) {
        if (this.model.page !== 'auth' && !this.model.online) { this.notice('正在连接服务 · 当前显示上次同步内容') }
        if (this.model.error && this.model.page !== 'join' && this.model.page !== 'auth') {
          Row() {
            Text(this.model.error).layoutWeight(1).fontSize(14).lineHeight(22.4).halfLeading(true).fontColor($r('app.color.collaboration_danger'))
            Button('×').width(44).height(44).accessibilityText('关闭错误提示').backgroundColor(Color.Transparent)
              .fontColor($r('app.color.collaboration_danger')).onClick(() => { this.model.error = '' })
          }.width('100%').padding(8).backgroundColor($r('app.color.danger_tint')).borderRadius(10)
        }
        if (this.model.notice) { this.notice(this.model.notice) }
        if (this.model.page === 'auth') { this.auth() }
        else if (this.model.page === 'board') { this.board() }
        else if (this.model.page === 'detail' && this.model.current()) {
          // Rebuild the detail builder when its by-value snapshot changes.
          ForEach([this.model.current()!], (todo: Todo) => { this.detailContent(todo) },
            (todo: Todo) => JSON.stringify(todo))
        }
        else if (this.model.page === 'editor') {
          if (this.model.conflict && !this.revisingConflict) { this.reviewConflict() }
          else { this.edit() }
        }
        else if (this.model.page === 'read' && this.model.current()) {
          // 和 detail / members 一样按快照内容重建，避免同步后只读页还显示旧的标题和正文。
          ForEach([this.model.current()!], (todo: Todo) => { this.read(todo) },
            (todo: Todo) => JSON.stringify(todo))
        }
        else if (this.model.page === 'members' && this.model.current()) {
          ForEach([this.model.current()!], (todo: Todo) => { this.members(todo) },
            (todo: Todo) => JSON.stringify(todo))
        }
        else if (this.model.page === 'member-profile') { this.memberProfile() }
        else if (this.model.page === 'invitations') { this.inbox() }
        else if (this.model.page === 'code-preview' && this.model.codePreview) { this.codePreview() }
        else if (this.model.page === 'choose-people') { this.choosePeople() }
        else if (this.model.page === 'account') {
          this.backbar('个人资料')
          if (!this.model.busy) { this.action('重试读取资料', () => { this.model.openAccount() }) }
        } else if (this.model.page === 'profile') {
          this.profileEditor()
        } else if (this.model.page === 'join') {
          this.join()
        } else if (this.model.page === 'create') {
          this.createForm()
        }
    }.width('100%').height(this.model.page === 'board' || this.model.page === 'detail' || this.model.page === 'editor' ? '100%' : undefined)
      .padding({ left: 16, right: 16, top: this.model.page === 'auth' ? 16 : 0,
        bottom: this.model.page === 'board' || this.model.page === 'detail' || this.model.page === 'editor' ? 0 : 16 })
      .alignItems(HorizontalAlign.Start).backgroundColor($r('app.color.paper'))
  }

  // 新建清单 / 最近协作人共用的提交条：文案随页面和已选人数变化。
  // 不能像其他页那样把文案按值传给 foot —— 按值传参的 @Builder 不会随状态刷新，
  // 从新建清单切到最近协作人时按钮会停在旧文案上，所以这里在按钮内部直接读状态。
  @Builder
  createFoot() {
    Column() {
      Button({ type: ButtonType.Normal }) {
        Text(this.model.page === 'choose-people' ? '完成 · ' + this.model.invitees.length + ' 人' :
          (this.model.invitees.length ? '保存并发出邀请' : '保存为个人清单'))
          .fontSize(14).fontWeight(FontWeight.Bold).lineHeight(22.4).halfLeading(true).fontColor($r('app.color.strong_ink'))
      }
      .width('100%').height(44).borderRadius(13).padding({ left: 10, right: 10 })
      .backgroundColor($r('app.color.action'))
      // K3：不用 enabled(false)（系统会再乘 0.4），改为透明度 .55 + 命中拦截 + 点击守卫。
      .opacity(this.createReady() ? 1 : 0.55)
      .hitTestBehavior(this.createReady() ? HitTestMode.Default : HitTestMode.None)
      .onClick(() => {
        if (!this.createReady()) return
        if (this.model.page === 'choose-people') this.model.navigate('create')
        else this.model.create(this.input)
      })
    }.width('100%').padding({ top: 8, left: 16, right: 16 })
      .border({ width: { top: 1 }, color: $r('app.color.line') })
  }

  private createReady(): boolean {
    if (this.model.busy) return false
    return this.model.page === 'choose-people' ? this.model.invitees.length > 0 : !!this.input.trim()
  }

  build() {
    if (this.model.page === 'scan') {
      InviteScanner({ unavailable: (message: string) => { this.model.scanUnavailable(message) }, finish: (code: string) => {
        if (code) this.model.scanRecognized(code)
        else this.model.navigate('join')
      } })
    } else if (this.fullPagePanel() && (this.model.page === 'board' || this.model.page === 'detail')) {
      // 设计稿 early / wrong 是整页（.nav + .scroll.sheet），不是底部面板：直接铺满内容区，没有遮罩。
      this.actionPanel()
    } else if (this.model.page === 'board' || this.model.page === 'detail') {
      Column() { this.pageContent() }.width('100%').height('100%').bindSheet(!!this.panel, this.actionPanel(), {
        height: SheetSize.FIT_CONTENT, showClose: false, dragBar: false, backgroundColor: Color.Transparent,
        maskColor: '#4214120E', onDisappear: () => { if (!this.fullPagePanel()) this.panel = '' }
      })
    } else if (this.model.page === 'code-preview' && this.model.codePreview) {
      this.previewPage(() => { this.model.joinPreviewed() })
    } else if (this.model.page === 'invitations' &&
      this.model.incoming.some((item: IncomingInvitation) => item.id === this.previewId)) {
      this.previewPage(() => {
        const invitation = this.model.incoming.find((item: IncomingInvitation) => item.id === this.previewId)
        if (invitation) this.model.respond(invitation, true)
      })
    } else if (this.model.page === 'create' || this.model.page === 'choose-people') {
      Column() {
        Scroll() { this.pageContent() }.width('100%').layoutWeight(1).align(Alignment.Top)
        this.createFoot()
      }.width('100%').height('100%').backgroundColor($r('app.color.paper'))
    } else {
      // 设计稿：.nav 在 .scroll 之外。导航条按页面内容宽度（左右各 16）排版再各自外扩 6，
      // 所以单独包一层带内边距的容器；滚动区从 y=46 开始，宽度仍是整屏。
      Column() {
        Column() { this.pageNav() }.width('100%').padding({ left: 16, right: 16 })
        Scroll() { this.pageContent() }.width('100%').layoutWeight(1).align(Alignment.Top)
      }.width('100%').height('100%').backgroundColor($r('app.color.paper'))
    }
  }
}
