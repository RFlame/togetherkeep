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
// The card preview keeps a 44×44 hit area over its 34vp row; the detail row is
// as compact as the iOS reference (38×38 hit area over a 22vp circle).
const CARD_CHECK: CheckMetrics = { visual: 20, hit: 44 }
const DETAIL_CHECK: CheckMetrics = { visual: 22, hit: 44 }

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

const BOARD_CONTROL_GAP = 8

@ComponentV2
struct BoardControls {
  @Require @Param model: TodoListModel
  @Event relation: () => void = () => {}

  build() {
    Column({ space: 8 }) {
      Row() {
        ForEach(['全部', '个人', '关系', '协作', '归档'], (tab: string) => {
          Button(tab === '协作' ? '单独共享' : tab, { type: ButtonType.Normal }).padding(0)
            .layoutWeight(tab === '协作' ? 1.4 : 1).height(44).fontSize(13).borderRadius(9)
            .fontColor(this.model.filter === tab ? $r('app.color.ink') : $r('app.color.collaboration_ink'))
            .backgroundColor(this.model.filter === tab ? $r('app.color.panel') : Color.Transparent)
            .accessibilitySelected(this.model.filter === tab).enabled(!this.model.busy)
            // The 「归档」 filter and the 「归档」 panel action must not share a label.
            .accessibilityText('筛选 ' + (tab === '协作' ? '单独共享' : tab))
            .onClick(() => { if (tab === '关系') this.relation(); else this.model.filter = tab })
        })
      }.padding(3).borderRadius(12).backgroundColor($r('app.color.collaboration_tint'))
        .width('100%')
      if (this.model.todos.length || this.model.filter !== '全部') {
        Row() {
          Button('＋ 建立关系').fontSize(13).padding(0).fontColor($r('app.color.accent'))
            .backgroundColor(Color.Transparent).onClick(() => { this.relation() })
          Blank()
        Row() {
          ForEach(['瀑布流', '列表'], (mode: string) => {
            Button({ type: ButtonType.Normal }) {
              Row({ space: 4 }) {
                Image(mode === '瀑布流' ? $r('app.media.ic_grid') : $r('app.media.ic_list')).width(15).height(15)
                  .fillColor(this.model.cards === (mode === '瀑布流') ? $r('app.color.ink') : $r('app.color.secondary_ink'))
                Text(mode).fontSize(13)
                  .fontColor(this.model.cards === (mode === '瀑布流') ? $r('app.color.ink') : $r('app.color.secondary_ink'))
              }
            }.constraintSize({ minWidth: 44, minHeight: 44 }).padding({ left: 6, right: 6 }).borderRadius(9)
              .accessibilityText(mode)
              .backgroundColor(this.model.cards === (mode === '瀑布流') ? $r('app.color.panel') : Color.Transparent)
              .accessibilitySelected(this.model.cards === (mode === '瀑布流')).enabled(!this.model.busy)
              .onClick(() => { this.model.selectMode(mode === '瀑布流') })
          })
        }.padding(3).borderRadius(12).backgroundColor($r('app.color.collaboration_tint'))
        }.width('100%')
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
  @Local scanFailure: string = ''
  @Local register: boolean = false
  @Local input: string = ''
  @Local peopleQuery: string = ''
  @Local showPicker: boolean = false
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

  aboutToAppear(): void { this.address = this.model.endpoint }

  @Monitor('model.selected', 'model.page')
  resetInviteForm(): void {
    if (this.model.page !== 'board') this.closeBoardMenu()
    if (this.model.page !== 'members') {
      this.inviteUsername = ''
      this.showPicker = false
    }
    if (this.model.page !== 'editor') this.revisingConflict = false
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
      Text(Array.from(name.trim() || '未')[0]).width(72).height(72).borderRadius(36).backgroundColor($r('app.color.secondary_ink'))
        .fontSize(36).fontWeight(FontWeight.Bold).fontColor($r('app.color.panel')).textAlign(TextAlign.Center).accessibilityText(label)
    }
  }

  @Builder
  profileEditor() {
    Row() {
      Button('取消').height(44).backgroundColor(Color.Transparent).fontColor($r('app.color.accent')).fontSize(14)
        .enabled(!this.model.busy).onClick(() => { this.model.cancelProfile() })
      Blank()
      Text('个人资料').fontSize(16).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
      Blank()
      Button('保存').height(44).backgroundColor(Color.Transparent).fontColor($r('app.color.accent')).fontSize(14)
        .enabled(!this.model.busy && !!this.model.profileName.trim() && !this.choosingAvatar)
        .onClick(() => { this.model.saveProfile() })
    }.width('100%')
    Column({ space: 8 }) {
      this.avatar(() => this.model.profileAvatar, this.model.profileName)
      this.outlinedAction('更换头像', () => { this.chooseAvatar() }, () => !this.choosingAvatar)
      if (this.model.profileAvatar) {
        this.action('移除头像', () => { this.model.profileAvatar = null }, false, () => !this.choosingAvatar)
      }
    }.width('100%')
    Divider().color($r('app.color.line'))
    this.field('昵称', this.model.profileName, (name: string) => { this.model.profileName = name }, InputType.Normal, '', 40)
    this.small('性别')
    Row({ space: 6 }) {
      this.genderOption(null)
      this.genderOption('female')
      this.genderOption('male')
      if (this.model.profileGender === 'other') { this.genderOption('other') }
    }.width('100%').padding(3).borderRadius(10).backgroundColor($r('app.color.collaboration_tint'))
  }

  @Builder
  genderOption(gender: Gender) {
    Button(this.genderLabel(gender), { type: ButtonType.Normal }).layoutWeight(1).height(44).fontSize(14)
      .backgroundColor(this.model.profileGender === gender ? $r('app.color.panel') : Color.Transparent)
      .borderRadius(9).fontColor($r('app.color.ink')).onClick(() => { this.model.profileGender = gender })
  }

  @Builder
  action(label: string | (() => string), click: () => void, primary: boolean = false,
    enabled: () => boolean = () => true) {
    Button(typeof label === 'string' ? label : label(), { type: ButtonType.Normal }).borderRadius(10)
      .fontColor(primary ? $r('app.color.strong_ink') : $r('app.color.accent'))
      .backgroundColor(primary ? $r('app.color.action') : $r('app.color.tint'))
      .fontSize(14).fontWeight(FontWeight.Medium).height(44).constraintSize({ minWidth: 44 })
      .padding({ left: 12, right: 12 }).enabled(enabled() && !this.model.busy)
      .onClick(click)
  }

  @Builder
  outlinedAction(label: string, click: () => void, enabled: () => boolean = () => true) {
    Button(label, { type: ButtonType.Normal }).height(44).borderRadius(10)
      .backgroundColor(Color.Transparent).border({ width: 1, color: $r('app.color.line'), radius: 10 })
      .fontColor($r('app.color.accent')).fontSize(14).padding({ left: 12, right: 12 })
      .enabled(enabled() && !this.model.busy).onClick(click)
  }

  @Builder
  heading(value: string) {
    Text(value).fontSize(27).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
      .width('100%').maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis })
  }

  @Builder
  small(value: string) {
    Text(value).fontSize(12).fontColor($r('app.color.secondary_ink'))
  }

  @Builder
  notice(value: string) {
    Text(value).fontSize(14).fontColor($r('app.color.accent')).width('100%').padding(12)
      .backgroundColor($r('app.color.tint')).borderRadius(12)
  }

  @Builder
  backbar(title: string) {
    Row({ space: 12 }) {
      this.action('‹ 返回', () => { this.model.back() })
      Text(title).fontSize(17).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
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

  @Builder
  centeredBar(title: string, back: string, submit: string = '') {
    Stack({ alignContent: Alignment.Start }) {
      Text(title).width('100%').textAlign(TextAlign.Center).fontSize(14).fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.ink'))
      Row() {
        Button(back).fontSize(13).fontWeight(FontWeight.Bold).height(44).padding(0)
          .constraintSize({ minWidth: 44 }).backgroundColor(Color.Transparent).fontColor($r('app.color.accent'))
          .onClick(() => { this.model.back() })
        Blank()
        if (submit) {
          Button(submit).fontSize(13).fontWeight(FontWeight.Bold).height(44).padding(0)
            .backgroundColor(Color.Transparent).fontColor(this.input.trim() ? $r('app.color.accent') : $r('app.color.secondary_ink'))
            .enabled(!this.model.busy && !!this.input.trim()).onClick(() => { this.model.createOrJoin(this.input, true) })
        }
      }.width('100%')
    }.width('100%')
  }

  @Builder
  field(label: string, value: string, change: (v: string) => void, type: InputType = InputType.Normal,
    hint: string = '', limit: number = 2048, enabled: boolean = true) {
    Column({ space: 4 }) {
      Text(label).fontSize(12).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
      TextInput({ text: value, placeholder: hint }).type(type).showPasswordIcon(false).maxLength(limit).enabled(enabled)
        .accessibilityText(label).height(44).borderRadius(10).fontSize(14).padding({ left: 12, right: 12 })
        .backgroundColor($r('app.color.panel')).border({ width: 1, color: $r('app.color.line') })
        .onFocus(() => { if (this.model.page === 'members') this.showPicker = true })
        .onChange(change)
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  authGroupTitle(label: string) {
    Text(label).fontSize(12).fontWeight(FontWeight.Bold).fontColor($r('app.color.secondary_ink'))
      .constraintSize({ minHeight: 18.5 }).margin({ top: 12, bottom: 8 })
  }

  @Builder
  authField(label: string, value: string, change: (v: string) => void, type: InputType, limit: number) {
    Text(label).fontSize(12).fontWeight(FontWeight.Bold).fontColor($r('app.color.secondary_ink'))
      .constraintSize({ minHeight: 19 }).margin({ bottom: 6 })
    TextInput({ text: value }).type(type).showPasswordIcon(false).maxLength(limit).accessibilityText(label)
      .height(42).responseRegion({ x: 0, y: -1, width: '100%', height: 44 })
      .borderRadius(10).fontSize(14).padding({ left: 12, right: 12 })
      .backgroundColor($r('app.color.paper')).border({ width: 1, color: $r('app.color.line') })
      .onChange(change)
  }

  @Builder
  auth() {
    Text('相互记').fontSize(27).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink')).constraintSize({ minHeight: 51 })
    Row({ space: 2 }) {
      ForEach(['登录', '注册'], (label: string, index: number) => {
        Button(label, { type: ButtonType.Normal }).height(44).layoutWeight(1).borderRadius(9)
          .fontSize(14).fontColor(this.register === (index === 1) ? $r('app.color.ink') : $r('app.color.secondary_ink'))
          .backgroundColor(this.register === (index === 1) ? $r('app.color.panel') : Color.Transparent)
          .accessibilitySelected(this.register === (index === 1)).enabled(!this.model.busy)
          .onClick(() => { this.register = index === 1; this.model.error = '' })
      })
    }.padding(3).width('100%').borderRadius(12).backgroundColor($r('app.color.collaboration_tint'))
    this.authGroupTitle('账户')
    this.authField('用户名', this.name, (v: string) => { this.name = v }, InputType.Normal, 40)
    Blank().height(8)
    if (this.register) {
      this.authField('密码（至少 6 个字符）', this.password, (v: string) => { this.password = v }, InputType.Password, 128)
    } else {
      this.authField('密码', this.password, (v: string) => { this.password = v }, InputType.Password, 128)
    }
    Divider().strokeWidth(1).color($r('app.color.line')).margin({ top: 4 })
    this.authGroupTitle('同步服务')
    this.authField('服务地址', this.address, (v: string) => { this.address = v }, InputType.Normal, 2048)
    Button(this.model.busy ? '正在连接…' : this.register ? '注册并进入面板' : '登录',
      { type: ButtonType.Normal }).width('100%').height(44).borderRadius(10).margin({ top: 12 })
      .fontSize(14).fontColor($r('app.color.paper')).backgroundColor($r('app.color.accent'))
      .enabled(!this.model.busy).fontWeight(FontWeight.Bold)
      .onClick(() => {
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
  }

  @Builder
  check(todo: Todo, record: Item, metrics: CheckMetrics) {
    Row() {
      Text(record.done ? '✓' : '').width(metrics.visual).height(metrics.visual).borderRadius(metrics.visual / 2)
        .border({ width: 1, color: record.done ? $r('app.color.check') : $r('app.color.secondary_ink') })
        .backgroundColor(record.done ? $r('app.color.check_tint') : Color.Transparent)
        .fontSize(Math.round(metrics.visual * 0.7)).fontColor($r('app.color.check')).textAlign(TextAlign.Center)
    }.width(metrics.hit).height(metrics.hit).justifyContent(FlexAlign.Center)
    .opacity(this.model.blocked(todo) ? 0.6 : 1)
    .enabled(!this.model.blocked(todo) && this.model.online && !this.model.busy)
    .accessibilityText((record.done ? '取消完成：' : '完成：') + record.text.split('\n')[0])
    .onClick(() => {
      // The tap that ends a long press opens the panel instead of toggling the item.
      if (this.highlighted(todo)) return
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
  // in-place long-press highlight, `menuId` keeps it while the panel is up.
  private highlighted(todo: Todo): boolean {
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

  @Builder
  panelAction(label: string, icon: Resource, run: () => void, danger: boolean = false) {
    Divider().color($r('app.color.line'))
    Button({ type: ButtonType.Normal }) {
      Row({ space: 10 }) {
        this.icon(icon, 17, danger ? $r('app.color.collaboration_danger') : $r('app.color.secondary_ink'))
        Text(label).fontSize(15).fontColor(danger ? $r('app.color.collaboration_danger') : $r('app.color.ink'))
        Blank()
        if (danger && label === '删除') { this.small('永久删除') }
      }.width('100%')
    }.height(48).width('100%').backgroundColor(Color.Transparent)
      .padding({ left: 16, right: 16 }).enabled(!this.model.busy).onClick(run)
  }

  @Builder
  boardMenuActions(todo: Todo | undefined) {
    if (todo) {
      Text(todo.title + ' · 更多操作').fontSize(12).fontWeight(FontWeight.Bold)
        .width('100%').maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        .fontColor($r('app.color.secondary_ink')).padding({ left: 16, right: 16, top: 11, bottom: 9 })
      this.panelAction('协作', $r('app.media.ic_users'), () => { this.menuMembers(todo.id) })
      this.panelAction(todo.archivedByMe ? '取消归档' : '归档', $r('app.media.ic_archive'), () => { this.menuArchive(todo.id) })
      if (this.model.canDelete(todo.ownerId) && !this.model.blocked(todo)) {
        this.panelAction('删除', $r('app.media.ic_trash'), () => { this.menuDelete(todo.id) }, true)
      }
    }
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

  @Builder
  boardMenu() {
    Column() {
      this.boardMenuActions(this.model.find(this.menuId))
      Divider().color($r('app.color.line'))
      Button('取消').height(48).width('100%').fontSize(16).fontColor($r('app.color.ink'))
        .backgroundColor(Color.Transparent).onClick(() => { this.closeBoardMenu() })
    }.width('calc(100% - 32vp)').borderRadius(16).clip(true).backgroundColor($r('app.color.panel'))
      .shadow({ radius: 28, color: '#331A150C', offsetY: 12 })
      .margin({ left: 16, right: 16, bottom: this.menuBottom() })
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
      Column({ space: 4 }) {
        Row({ space: 6 }) {
          Text(todo.title).fontSize(16).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
          CollaboratorStack({ todo: todo, model: this.model, diameter: 18, available: this.cardStackWidth() })
        }.width('100%').alignItems(VerticalAlign.Top).margin({ bottom: 4 })
        CreatorLine({ todo: todo, model: this.model, date: creationDate(todo.createdAt) })
        if (todo.members.length > 1) { this.small(this.scopeNames(todo)) }
        if (this.model.blocked(todo)) {
          this.small('🔒 ' + todo.lock!.name + '正在编辑 · 只读')
        }
        Text(todo.items.length ? this.model.progress(todo) : '0/0').fontSize(12).fontWeight(600).fontFamily('monospace')
          .fontColor($r('app.color.secondary_ink')).width('100%').textAlign(TextAlign.End)
      }.width('100%').alignItems(HorizontalAlign.Start).margin({ bottom: 5 })
      Divider().color($r('app.color.line'))
      if (!todo.items.length) {
        Row() { this.small('暂无事项') }.padding({ top: 8, bottom: 8 })
      }
      ForEach(this.model.previewItems(todo), (record: Item) => {
        Row() {
          // The hit area stays 44×44 and overflows the 34vp row; where two
          // rows overlap the lower one wins.
          this.check(todo, record, CARD_CHECK)
          Column() {
            Text(record.text.split('\n')[0]).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              .fontSize(15).fontColor(record.done ? $r('app.color.secondary_ink') : $r('app.color.ink'))
              .decoration({ type: record.done ? TextDecorationType.LineThrough : TextDecorationType.None })
            if (record.lastRecord) {
              Text((this.model.isSelf(this.actor(record.lastRecord)) ? '我' : record.lastRecord.actorName) + ' ' + actionLabel(record.lastRecord))
                .fontSize(12).fontColor(record.lastRecord.action === 'check' ? $r('app.color.check') : $r('app.color.secondary_ink')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            }
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        }.width('100%').height(record.lastRecord ? 44 : 34)
      }, (record: Item) => JSON.stringify(record) + JSON.stringify(todo.lock))
      if (todo.items.length > PREVIEW_LIMIT) {
        Text('查看全部 ' + todo.items.length + ' 项').fontSize(13).fontWeight(FontWeight.Bold).fontColor($r('app.color.accent'))
          .height(34).onClick(() => { this.openDetail(todo) })
      }
    }.width(this.waterfallItemWidth || '100%').padding(CARD_PADDING).alignItems(HorizontalAlign.Start)
    .backgroundColor(this.highlighted(todo) ? $r('app.color.collaboration_tint') : $r('app.color.panel'))
    .borderRadius(14)
    // 本人创建的清单用强调色描边区分；颜色之外还有创建者行的「我」。
    .border({
      width: this.highlighted(todo) ? 2 : (this.model.isMine(todo) ? 1.5 : 1),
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
    SymbolGlyph(todo.members.length > 1 ? $r('sys.symbol.person_2') : $r('sys.symbol.checkmark'))
      .fontSize(16).fontColor([$r('app.color.accent')]).padding(4).borderRadius(6)
      .backgroundColor(todo.members.length > 1 ? $r('app.color.tint') : $r('app.color.collaboration_tint'))
      .accessibilityText(todo.members.length > 1 ? '协作清单' : '个人清单')
  }
  @Builder
  listRow(todo: Todo) {
    Row({ space: 12 }) {
      if (this.reveal !== todo.id) { this.tile(todo) }
      Column({ space: 4 }) {
        Text(todo.title).fontSize(18).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        CreatorLine({ todo: todo, model: this.model, date: creationDate(todo.createdAt) })
        if (todo.members.length > 1) { this.small(this.scopeNames(todo)) }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Column({ space: 4 }) {
        CollaboratorStack({ todo: todo, model: this.model, diameter: 18, available: this.rowStackWidth() })
        this.small(this.model.progress(todo))
        if (todo.items.length && todo.items.every((item: Item) => item.done)) { this.small('已完成') }
      }.alignItems(HorizontalAlign.End).flexShrink(0)
    }.padding(14).width('100%')
    .backgroundColor(this.highlighted(todo) ? $r('app.color.collaboration_tint') : $r('app.color.panel'))
    .borderRadius(12)
    // 本人创建的清单用左侧竖条区分；颜色之外还有创建者行的「我」。
    .border({
      width: {
        left: this.model.isMine(todo) && this.reveal !== todo.id ? 3 : 0, top: this.highlighted(todo) ? 1.5 : 0,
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

  private groupRows(shared: boolean): Todo[] {
    return this.model.rows().filter((row: Todo) => (row.members.length > 1) === shared)
  }

  private createList(shared: boolean): void {
    this.input = ''
    this.peopleQuery = ''
    this.model.beginCreation()
    if (shared) this.model.choosePeople()
  }

  @Builder
  boardGroup(shared: boolean) {
    if (this.groupRows(shared).length || this.model.filter === '全部') {
      Row({ space: 10 }) {
        this.icon(shared ? $r('app.media.ic_users') : $r('app.media.ic_lock'), 18, $r('app.color.secondary_ink'))
        Column() {
          Text(shared ? '单独共享' : '个人').fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
          this.small(shared ? '逐张邀请，接受后仅共享该张' : '仅自己可见')
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        if (this.model.filter !== '归档') {
          this.action('＋', () => { this.createList(shared) })
        }
      }.width('100%').margin({ top: 8 })
      if (!this.groupRows(shared).length) {
        this.small('暂无未归档清单')
      } else if (this.model.cards) {
        WaterFlow() {
          ForEach(this.groupRows(shared), (todo: Todo) => {
            FlowItem() { this.card(todo) }.width(this.waterfallItemWidth || '100%')
          }, (todo: Todo) => JSON.stringify(todo))
        }.width('100%').columnsTemplate(this.waterfallColumns).columnsGap(WATERFALL_GAP).rowsGap(WATERFALL_GAP)
      } else {
        ForEach(this.groupRows(shared), (todo: Todo) => {
          Row() {
            Column() { this.listRow(todo) }.layoutWeight(1)
            if (this.reveal === todo.id && this.model.canDelete(todo.ownerId) && this.model.online && !this.model.blocked(todo)) {
              this.deleteAction(todo)
            }
          }.width('100%').priorityGesture(PanGesture({ direction: PanDirection.Horizontal, distance: 22 })
            .onActionEnd((event: GestureEvent) => { this.reveal = event.offsetX < 0 && this.model.canDelete(todo.ownerId) && this.model.online && !this.model.blocked(todo) ? todo.id : '' }))
        }, (todo: Todo) => JSON.stringify(todo))
      }
    }
  }

  @Builder
  board() {
    Row() {
      Button({ type: ButtonType.Circle }) {
        Text(this.model.username.slice(0, 1)).fontColor($r('app.color.paper')).fontWeight(FontWeight.Bold)
      }.width(30).height(30).padding(0).backgroundColor($r('app.color.secondary_ink')).accessibilityText('账户')
        .onClick(() => { this.panel = '账户' })
      Blank()
      Text('相互记').fontWeight(FontWeight.Bold).fontSize(15).fontColor($r('app.color.ink')).margin({ left: 58 })
      Blank()
      Button() { this.icon($r('app.media.ic_users'), 18, $r('app.color.accent')) }.width(44).height(44)
        .backgroundColor(Color.Transparent).padding(0).accessibilityText('建立关系').onClick(() => { this.panel = '统一切换前' })
      Stack({ alignContent: Alignment.TopEnd }) {
        Button() { this.icon($r('app.media.ic_more'), 20, $r('app.color.accent')) }
          .width(44).height(44).padding(0).backgroundColor(Color.Transparent)
          .fontColor($r('app.color.accent')).accessibilityText('更多')
        if (this.model.incoming.length) {
          Text(this.model.incoming.length.toString()).fontSize(11).padding({ left: 5, right: 5 })
            .height(16).borderRadius(8).backgroundColor($r('app.color.accent')).fontColor($r('app.color.paper'))
        }
      }.onClick(() => { this.panel = '更多' })
    }.width('100%')
    BoardControls({ model: this.model, relation: () => { this.panel = '统一切换前' } })
      .bindSheet(this.menuId !== '', this.boardMenu(), {
        height: SheetSize.FIT_CONTENT, showClose: false, dragBar: false,
        backgroundColor: Color.Transparent, maskColor: '#4214120E', onDisappear: () => { this.closeBoardMenu() }
      })
    if (this.model.incoming.length && this.model.incoming[0].id !== this.hiddenInvite) {
      Row({ space: 8 }) {
        this.icon($r('app.media.ic_users'), 16, $r('app.color.collaboration_accent'))
        Text(this.model.incoming.length + ' 份邀请待确认').fontSize(13).fontWeight(FontWeight.Bold).fontColor($r('app.color.collaboration_accent'))
          .layoutWeight(1).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })

        Button('×').width(44).height(44).fontSize(22).padding(0).fontColor($r('app.color.accent')).backgroundColor(Color.Transparent)
          .accessibilityText('收起邀请提示').onClick(() => { this.hiddenInvite = this.model.incoming[0].id })
      }.width('100%').padding({ left: 12, right: 4, top: 2, bottom: 2 }).borderRadius(10).backgroundColor($r('app.color.collaboration_banner'))
      .accessibilityText(this.invitationBanner())
      .onClick(() => {
        this.previewId = ''
        this.model.navigate('invitations')
      })
    }
    if (!this.model.todos.length && this.model.filter === '全部') {
      Column({ space: 18 }) {
        this.icon($r('app.media.ic_checklist'), 28, $r('app.color.secondary_ink'))
        Text('先记一件自己的事').fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
        Button('新建个人清单', { type: ButtonType.Normal }).height(44).width('100%').borderRadius(10)
          .backgroundColor($r('app.color.action')).fontColor($r('app.color.strong_ink')).onClick(() => { this.createList(false) })
        Button('建立关系').backgroundColor(Color.Transparent).fontColor($r('app.color.accent'))
          .onClick(() => { this.panel = '统一切换前' })
      }.width('100%').padding({ top: 44, left: 12, right: 12 })
    } else {
      Scroll() {
        Column({ space: 10 }) {
          if (!this.model.rows().length) {
            this.small(this.model.filter === '归档' ? '暂无归档清单' : '暂无清单')
          } else {
            if (this.groupRows(false).length) {
              this.boardGroup(false)
              this.boardGroup(true)
            } else {
              this.boardGroup(true)
              this.boardGroup(false)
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
      Button('＋ 新建清单 · 默认个人', { type: ButtonType.Normal }).width('100%').height(44).borderRadius(10)
          .backgroundColor($r('app.color.action')).fontColor($r('app.color.strong_ink'))
        .enabled(!this.model.busy).onClick(() => { this.createList(false) })
    }
  }

  @Builder
  actionPanel() {
    if (this.panel === '统一切换前' || this.panel === '建错地方了？') {
      Column() {
        Stack({ alignContent: Alignment.Start }) {
          Text(this.panel).width('100%').textAlign(TextAlign.Center).fontSize(16).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
          Button('‹ 返回').height(44).backgroundColor(Color.Transparent).fontColor($r('app.color.accent')).onClick(() => { this.panel = '' })
        }.height(46).width('100%')
        Scroll() {
          Column({ space: 14 }) {
            if (this.panel === '统一切换前') {
              Text('当前版本').fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
              this.notice('关系协作将在统一切换后开放。')
              this.small('仍可按原规则使用个人与协作清单。旧邀请码仍按原期限有效，暂不更改分类或权限。')
              Text('提前安装的设备').fontWeight(FontWeight.Bold).fontColor($r('app.color.ink')).margin({ top: 12 })
              this.small('请留意原安装渠道的切换时间。切换后旧页面上的确认失效，请联网核对后重新操作。')
            } else if (this.model.current()) {
              this.rebuildActions(this.model.current()!)
            }
          }.width('100%').alignItems(HorizontalAlign.Start).padding(16)
        }.width('100%').layoutWeight(1).align(Alignment.Top)
      }.width('100%').height('100%').backgroundColor($r('app.color.paper'))
    } else {
      Column({ space: this.panel.startsWith('永久删除') ? 0 : 6 }) {
        Text(this.panel === '账户' ? '账户与加入协作' : this.panel).fontSize(14).fontWeight(FontWeight.Bold).width('100%').padding(12).fontColor($r('app.color.ink'))
        if (this.panel === '账户') {
          this.panelAction('个人资料', $r('app.media.ic_users'), () => { this.panel = ''; this.avatarRequest++; this.choosingAvatar = false; this.model.openAccount() })
          this.panelAction('用邀请码加入', $r('app.media.ic_plus'), () => { this.panel = ''; this.input = ''; this.scanFailure = ''; this.model.navigate('join') })
          Row({ space: 8 }) {
            this.icon($r('app.media.ic_info'), 17, $r('app.color.secondary_ink'))
            Text('服务地址').fontSize(15).fontColor($r('app.color.ink'))
            Text(this.model.endpoint).layoutWeight(1).textAlign(TextAlign.End).fontSize(12).fontColor($r('app.color.secondary_ink'))
          }.width('100%').padding({ left: 16, right: 16 }).constraintSize({ minHeight: 40 })
          this.panelAction('退出登录', $r('app.media.ic_close'), () => { this.panel = '退出登录？' }, true)
        } else if (this.panel === '退出登录？') {
          this.small('重新登录后可以继续查看你的清单。')
          this.panelAction('退出登录', $r('app.media.ic_close'), () => { this.panel = ''; this.model.logout() }, true)
        } else if (this.panel === '更多') {
          this.panelAction('协作邀请', $r('app.media.ic_users'), () => { this.panel = ''; this.previewId = ''; this.model.navigate('invitations') })
        } else if (this.panel.startsWith('永久删除')) {
          Text((this.deletingItem ? '这条事项及其操作记录' : '整张清单、全部事项及操作记录') +
            '将对所有成员永久删除，归档中也会消失，无法恢复。').fontSize(14).fontColor($r('app.color.secondary_ink')).padding(12)
          this.panelAction('确认永久删除', $r('app.media.ic_trash'), () => { this.applyDelete() }, true)
        }
        Divider().color($r('app.color.line'))
        Button('取消').height(48).width('100%').fontColor($r('app.color.ink')).backgroundColor(Color.Transparent)
          .onClick(() => { this.panel = '' })
      }.width('calc(100% - 32vp)').borderRadius(16).backgroundColor($r('app.color.panel'))
        .margin({ left: 16, right: 16, bottom: this.menuBottom() })
    }
  }

  @Builder
  rebuildActions(todo: Todo) {
    Column({ space: 12 }) {
      Text(todo.title).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor($r('app.color.ink'))
      this.notice('请在正确位置手动新建空清单，原件、成员和历史保留在原处。')
      Button('手动新建空清单', { type: ButtonType.Normal }).width('100%').height(44).borderRadius(10)
        .backgroundColor($r('app.color.action')).fontColor($r('app.color.strong_ink')).enabled(!this.model.busy)
        .onClick(() => { this.panel = ''; this.createList(false) })
      this.small('删除原件对所有成员生效，无法收回别人已看过的内容。')
    }.width('100%').alignItems(HorizontalAlign.Start)
    if (this.model.canDelete(todo.ownerId) && this.model.online && !this.model.blocked(todo)) {
      Button('另行删除原件', { type: ButtonType.Normal }).width('100%').height(44)
        .backgroundColor(Color.Transparent).border({ width: 1, color: $r('app.color.line'), radius: 10 })
        .fontSize(14).fontColor($r('app.color.collaboration_danger')).enabled(!this.model.busy)
        .onClick(() => { this.confirmDelete(todo) })
    }
  }

  private applyDelete(): void {
    const todo = this.model.find(this.deletingList)
    const item = todo?.items.find((candidate: Item) => candidate.id === this.deletingItem)
    this.panel = ''
    if (!todo || (this.deletingItem && !item) || this.model.blocked(todo) || this.model.busy || !this.model.online) return
    if (this.model.canDelete(item ? item.creatorId : todo.ownerId)) this.model.delete(todo, item)
  }
  @Builder
  deleteAction(todo: Todo, item?: Item) {
    Button('删除', { type: ButtonType.Normal }).height(item ? 52 : 64).width(64).borderRadius(0)
      .backgroundColor($r('app.color.danger_tint')).fontColor($r('app.color.collaboration_danger'))
      .enabled(!this.model.busy && this.model.online && !this.model.blocked(todo))
      .onClick(() => { this.confirmDelete(todo, item) })
  }
  private actor(record: CheckRecord): User {
    return { id: record.actorId, name: record.actorName }
  }

  @Builder
  itemHistory(item: Item) {
    Column() {
      Column() {
        ForEach(this.model.recordRows(item), (entry: CheckRecord) => {
          Row({ space: 4 }) {
            MemberAvatar({ user: this.actor(entry), model: this.model, diameter: 16 })
            Text() {
              Span(entry.actorName + (this.model.isSelf(this.actor(entry)) ? '（我）' : '') + ' ')
              Span(actionLabel(entry)).fontColor(entry.action === 'check' ? $r('app.color.check') : $r('app.color.secondary_ink'))
              Span(' · ' + recordTime(entry.at))
            }.layoutWeight(1).fontSize(12).fontColor($r('app.color.secondary_ink'))
          }.width('100%').constraintSize({ minHeight: 22 }).accessibilityGroup(true)
        }, (entry: CheckRecord) => JSON.stringify(entry))
        if ((item.recordCount ?? 0) > 1) {
          Button(this.model.historyLabel(item)).height(44).fontSize(12)
            .backgroundColor(Color.Transparent).fontColor($r('app.color.accent'))
            .enabled(!this.model.history(item)?.loading)
            .onClick(() => { this.model.toggleHistory(item) })
        }
      }.alignItems(HorizontalAlign.Start).width('100%').padding({ left: 9 })
        .border({ width: { left: 1.5 }, color: $r('app.color.line') })
    }.alignItems(HorizontalAlign.Start).width('100%').padding({ left: 60, right: 8, bottom: 4 })
  }

  @Builder
  lockBanner(todo: Todo) {
    if (todo.lock && !todo.lock.mine) {
      Row({ space: 8 }) {
        this.icon($r('app.media.ic_lock'), 18, $r('app.color.accent'))
        Column({ space: 2 }) {
          Text(todo.lock.name + '正在编辑').fontSize(13).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            .fontWeight(FontWeight.Bold).fontColor($r('app.color.accent'))
          Text(this.model.page === 'read' ? '当前只读，锁释放后可编辑' : '保存或取消后，你可以修改事项')
            .fontSize(11).lineHeight(15).fontColor($r('app.color.accent'))
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        Text('只读').fontSize(11).fontWeight(FontWeight.Bold).alignSelf(ItemAlign.Start).padding({ left: 6, right: 6, top: 2, bottom: 2 }).borderRadius(6).backgroundColor($r('app.color.panel'))
          .fontColor($r('app.color.accent'))
      }.padding(10).width('100%').borderRadius(10).backgroundColor($r('app.color.tint'))
    } else if (todo.lock) {
      this.notice('你正在编辑 · 此 Todo 已锁定')
    }
  }

  @Builder
  detailContent(todo: Todo) {
    Column({ space: 9 }) {
      Row() {
        Row() {
          Button() {
            Row({ space: 3 }) {
              this.icon($r('app.media.ic_chevron_left'), 16, $r('app.color.accent'))
              Text('面板').fontSize(13).fontColor($r('app.color.accent')).fontWeight(FontWeight.Bold)
            }
          }.height(44).padding(0).backgroundColor(Color.Transparent).accessibilityText('‹ 面板')
            .onClick(() => { this.model.back() })
        }.width(86)
        Text(todo.title).layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          .fontSize(14).fontWeight(FontWeight.Bold).textAlign(TextAlign.Center).fontColor($r('app.color.ink'))
        Row() {
          Button() {
            Row({ space: 4 }) {
              this.icon($r('app.media.ic_users'), 16, $r('app.color.accent'))
              Text('成员 · ' + todo.members.length).fontSize(13).fontWeight(FontWeight.Bold).fontColor($r('app.color.accent'))
            }
          }.height(44).padding(0).backgroundColor(Color.Transparent)
            .onClick(() => { this.model.navigate('members') })
        }.width(86).justifyContent(FlexAlign.End)
      }.width('100%')
      if (todo.archivedByMe) {
        Row({ space: 8 }) {
          this.icon($r('app.media.ic_archive'), 18, $r('app.color.secondary_ink'))
          Column({ space: 2 }) {
            Text('已归档').fontSize(14).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
            this.small('取消归档后会重新出现在面板')
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          Button('取消归档').height(44).padding(0).fontSize(13).fontWeight(FontWeight.Bold)
            .backgroundColor(Color.Transparent).fontColor($r('app.color.accent'))
            .enabled(!this.model.busy).onClick(() => { this.model.archive(todo) })
        }.width('100%').padding({ left: 10, right: 10, top: 6, bottom: 6 }).borderRadius(10).backgroundColor($r('app.color.collaboration_tint'))
      }
      this.small(todo.members.length > 1 ? '单独共享' : '个人')
      if (todo.members.length > 1) { this.small(this.scopeNames(todo)) }
      Row({ space: 4 }) {
        this.icon($r('app.media.ic_clock'), 12, $r('app.color.secondary_ink'))
        this.small(creationTime(todo.createdAt))
      }.margin({ bottom: 4 })
      Row({ space: 6 }) {
        Text(todo.title).fontSize(20).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).flexShrink(1)
        if (todo.titleVersion !== undefined) {
          this.icon(this.model.blocked(todo) ? $r('app.media.ic_lock') : $r('app.media.ic_chevron_right'), 14, $r('app.color.secondary_ink'))
        }
      }.width('100%').constraintSize({ minHeight: 44 }).accessibilityDescription('编辑标题，长按打开更多操作')
        .enabled(todo.titleVersion !== undefined && !this.model.busy)
        .bindContextMenu(this.detailMenu(todo), ResponseType.LongPress)
        .onClick(() => { if (this.model.online && !this.model.blocked(todo)) this.model.editTitle() })
      if (todo.items.length) {
        Row({ space: 12 }) {
          this.small('已完成 ' + this.model.progress(todo))
          Progress({ value: todo.items.filter((item: Item) => item.done).length, total: todo.items.length,
            type: ProgressType.Linear }).layoutWeight(1).color($r('app.color.check')).backgroundColor($r('app.color.line'))
        }.width('100%')
      } else {
        this.small('暂无事项')
        Text('暂无事项').width('100%').textAlign(TextAlign.Center).fontSize(16).fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.ink')).margin({ top: 41, bottom: 12 })
      }
      this.lockBanner(todo)
      if (this.model.draft) {
        this.action('继续本机草稿', () => { this.model.resume() })
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
    List() {
      ForEach(this.model.orderedItems(todo), (record: Item) => {
        ListItem() {
          Column() {
            Row({ space: 8 }) {
              this.check(todo, record, DETAIL_CHECK)
              Column({ space: 2 }) {
                Text(record.text.split('\n')[0]).fontSize(15).fontWeight(FontWeight.Bold)
                  .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
                  .fontColor(record.done ? $r('app.color.secondary_ink') : $r('app.color.ink'))
                  .decoration({ type: record.done ? TextDecorationType.LineThrough : TextDecorationType.None })
                if (record.text.includes('\n')) {
                  Text(record.text.split('\n')[1]).fontSize(12).fontColor($r('app.color.secondary_ink'))
                    .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                }
              }.layoutWeight(1).constraintSize({ minHeight: 38 }).justifyContent(FlexAlign.Center)
              .alignItems(HorizontalAlign.Start).onClick(() => { this.model.start(record) })
              Row() {
                this.icon(this.model.blocked(todo) ? $r('app.media.ic_lock') : $r('app.media.ic_chevron_right'), 14, $r('app.color.secondary_ink'))
              }.height(44).onClick(() => { this.model.start(record) })
              if (this.reveal === record.id && this.model.canDelete(record.creatorId) && this.model.online && !this.model.blocked(todo)) {
                this.deleteAction(todo, record)
              }
            }.padding({ top: record.text.includes('\n') ? 4 : 0, bottom: record.text.includes('\n') ? 4 : 0 }).width('100%').constraintSize({ minHeight: 44 })
            .backgroundColor($r('app.color.paper'))
            if (record.lastRecord) { this.itemHistory(record) }
            Divider().color($r('app.color.line'))
          }.width('100%')
        }.priorityGesture(PanGesture({ direction: PanDirection.Horizontal, distance: 22 })
          .onActionEnd((event: GestureEvent) => { this.reveal = event.offsetX < 0 ? record.id : '' }))
      }, (record: Item) => JSON.stringify(record) + JSON.stringify(todo.lock))
      ListItem() {
        Column() {
          Button('建错地方了？').fontColor($r('app.color.accent')).backgroundColor(Color.Transparent)
            .height(44).onClick(() => { this.panel = '建错地方了？' })
          if (this.model.canDelete(todo.ownerId) && !this.model.blocked(todo)) {
            Button('删除整张清单').fontColor($r('app.color.collaboration_danger')).backgroundColor(Color.Transparent)
              .height(44).enabled(this.model.online && !this.model.busy).onClick(() => { this.confirmDelete(todo) })
          }
        }.width('100%')
      }
    }.width('100%').layoutWeight(1)
    Button(this.model.blocked(todo) ? '＋ 写一条草稿' : '＋ 添加事项', { type: ButtonType.Normal })
      .width('100%').height(44).borderRadius(10).backgroundColor($r('app.color.collaboration_tint')).fontColor($r('app.color.ink'))
      .enabled(!this.model.busy).onClick(() => { this.model.start() })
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
    this.panel = '永久删除「' + (item ? item.text.split('\n')[0] : todo.title) + '」？'
  }

  @Builder
  edit() {
    Row() {
      Button('取消').fontColor($r('app.color.accent')).height(44).backgroundColor(Color.Transparent)
        .enabled(!this.model.busy).onClick(() => { this.cancelEdit() })
      Blank()
      Text(this.model.editingTitle() ? '编辑标题' : (this.model.draft?.itemId ? '编辑事项' : '添加事项'))
        .fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
      Blank()
      Button('完成').fontColor($r('app.color.accent')).height(44).backgroundColor(Color.Transparent)
        .enabled(!this.model.busy && !!this.model.editingText.trim()).onClick(() => {
          this.revisingConflict = false
          if (!this.model.conflict) this.model.save()
        })
    }.width('100%')
    Row() {
      this.icon($r('app.media.ic_checklist'), 16, $r('app.color.secondary_ink'))
      Text(this.model.current()?.title ?? '').fontSize(12).fontColor($r('app.color.secondary_ink'))
        .layoutWeight(1).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).margin({ left: 6, right: 6 })
      Text(this.model.draft?.lease ? '已锁定 Todo' : (this.model.current()?.lock || this.model.draft?.pending ? '本地草稿' : '新增事项'))
        .fontSize(12).padding(6).borderRadius(8).fontColor($r('app.color.accent')).backgroundColor($r('app.color.tint'))
    }.width('100%')
    if (this.model.editingTitle()) {
      this.small('Todo 标题')
      TextInput({ text: this.model.editingText, placeholder: 'Todo 标题' }).maxLength(120)
        .height(44).borderRadius(10).backgroundColor($r('app.color.panel')).fontColor($r('app.color.ink'))
        .border({ width: 1, color: $r('app.color.line') })
        .defaultFocus(true).enabled(!this.model.busy && !this.model.draft?.pending)
        .onChange((v: string) => { this.model.changeText(v) })
    } else {
      TextArea({ text: this.model.editingText, placeholder: '写下你要做的事…' })
        .backgroundColor($r('app.color.paper')).fontColor($r('app.color.ink')).fontSize(18).height(270)
        .defaultFocus(true).enabled(!this.model.busy && !this.model.draft?.pending)
        .onChange((v: string) => { this.model.changeText(v) })
    }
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
    this.centeredBar('事项详情', '‹ 返回')
    this.lockBanner(todo)
    ForEach(todo.items.filter((r: Item) => r.id === this.model.readId), (record: Item) => {
      Text(record.text.split('\n')[0]).fontSize(20).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink')).width('100%')
      if (record.text.includes('\n')) {
        Text(record.text.substring(record.text.indexOf('\n') + 1)).fontSize(16).fontColor($r('app.color.ink')).width('100%')
      }
      if (!this.model.blocked(todo)) { this.action('编辑', () => { this.model.start(record) }) }
    }, (record: Item) => JSON.stringify(record) + JSON.stringify(todo.lock))
  }
  @Builder
  members(todo: Todo) {
    Stack({ alignContent: Alignment.End }) {
      Text('清单成员').fontSize(15).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
        .width('100%').textAlign(TextAlign.Center)
      Button('完成').fontSize(14).height(44).backgroundColor(Color.Transparent).fontColor($r('app.color.accent'))
        .onClick(() => { this.model.back() })
    }.width('100%')
    this.notice(todo.members.length > 1 ? '只共享这张清单。关系和其他清单不受影响。' : '发出邀请后，对方接受才能看到这张清单。')
    Text('成员').fontSize(12).fontWeight(FontWeight.Bold).fontColor($r('app.color.secondary_ink')).margin({ top: 4 })
    ForEach(todo.members, (user: User) => {
      Row({ space: 8 }) {
        MemberAvatar({ user: user, model: this.model, diameter: 26 })
        if (this.model.isSelf(user)) {
          Text(this.model.memberName(user)).fontSize(13).fontWeight(FontWeight.Bold).fontColor($r('app.color.accent')).layoutWeight(1)
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        } else {
          Text(this.model.memberName(user)).fontSize(13).fontWeight(FontWeight.Bold).fontColor($r('app.color.accent')).layoutWeight(1)
            .height(44).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            .onClick(() => { this.model.openMemberProfile(user) })
        }
        this.small(user.id === todo.ownerId ? '创建者' : '成员')
        if (user.id !== todo.ownerId && this.model.canDelete(todo.ownerId)) {
          Button('移除').height(44).fontSize(14).backgroundColor(Color.Transparent)
            .fontColor($r('app.color.collaboration_danger')).enabled(!this.model.busy).onClick(() => {
            this.getUIContext().showAlertDialog({
              title: '移除' + this.model.memberName(user) + '？', message: '此成员将失去对此 Todo 的访问权限。',
              primaryButton: { value: '取消', action: () => {} },
              secondaryButton: { value: '移除成员', action: () => { this.model.removeMember(user.id) } }
            })
          })
        }
      }.width('100%').constraintSize({ minHeight: 44 })
    }, (user: User) => JSON.stringify(user))

    if (this.model.canDelete(todo.ownerId)) {
      if (todo.members.length >= 50) {
        this.small('成员已满')
      }
      Text('定向邀请').fontSize(12).fontWeight(FontWeight.Bold).fontColor($r('app.color.secondary_ink')).margin({ top: 8 })
      this.field('用户名', this.inviteUsername, (value: string) => { this.inviteUsername = value },
        InputType.Normal, '', 40, !this.model.busy && todo.members.length < 50)
      Button('发送邀请', { type: ButtonType.Normal }).height(44).width('100%').fontSize(13).fontWeight(FontWeight.Bold)
        .backgroundColor($r('app.color.paper')).fontColor($r('app.color.ink'))
        .border({ width: 1, color: $r('app.color.line'), radius: 10 })
        .enabled(!this.model.busy && todo.members.length < 50)
        .onClick(() => {
          if (!this.inviteUsername.trim()) {
            this.model.error = '请填写用户名'
            return
          }
          this.model.sendInvitation(this.inviteUsername).then(() => { if (!this.model.error) this.inviteUsername = '' })
        })
      if (this.showPicker) {
        this.action('选择协作人', () => { this.peopleQuery = ''; this.model.choosePeople(true) },
          false, () => todo.members.length < 50)
      }
    }
    this.invitationGroup(todo, 'pending', '待接受')
    this.invitationGroup(todo, 'declined', '已拒绝')
    this.invitationGroup(todo, 'expired', '已过期')
    if (this.model.canDelete(todo.ownerId)) {
      Divider().color($r('app.color.line'))
      Text('链接邀请').fontSize(12).fontWeight(FontWeight.Bold).fontColor($r('app.color.secondary_ink'))
      Text('邀请码可使用一次，24 小时内有效。对方在「用邀请码加入」中输入或扫码后核对，再点「确认加入」。')
        .fontSize(12).lineHeight(18).fontColor($r('app.color.secondary_ink'))
      Button(this.model.code ? '生成新的邀请码' : '生成邀请码').fontSize(14).fontWeight(FontWeight.Bold)
        .backgroundColor(Color.Transparent).fontColor($r('app.color.accent')).height(44).width('100%')
        .enabled(!this.model.busy && todo.members.length < 50).onClick(() => { this.model.invite() })
      if (this.model.code) {
        Column() {
          QRCode(inviteQrPayload(this.model.code)).width(168).height(168)
            .color(Color.Black).backgroundColor(Color.White).accessibilityText('协作邀请二维码')
        }.padding(28).backgroundColor(Color.White)
        Text(this.model.code).fontSize(22).fontColor($r('app.color.accent')).copyOption(CopyOptions.LocalDevice)
        this.action('分享邀请码', () => { this.shareCode() })
        this.action('复制邀请码', () => {
          pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.model.code))
            .then(() => { this.model.notice = '已复制邀请码' }).catch(() => { this.model.error = '复制失败，请长按邀请码复制' })
        })
      }
    }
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
    return (todo.invites ?? []).filter((entry: DirectedInvitation) => {
      const current = entry.status === 'pending' && entry.expiresAt <= Date.now() ? 'expired' : entry.status
      return current === status
    })
  }

  @Builder
  invitationGroup(todo: Todo, status: string, label: string) {
    if (this.outgoing(todo, status).length) {
      this.small(label + ' · ' + this.outgoing(todo, status).length + ' 人')
      ForEach(this.outgoing(todo, status), (entry: DirectedInvitation) => {
        Row({ space: 8 }) {
          MemberAvatar({ user: entry.invitee, model: this.model, diameter: 32 })
          Text(this.model.memberName(entry.invitee)).layoutWeight(1).fontColor($r('app.color.ink'))
          if (status !== 'declined') {
            Button('撤回').height(44).backgroundColor(Color.Transparent).fontColor($r('app.color.collaboration_danger'))
              .enabled(!this.model.busy).onClick(() => { this.model.manageInvitation(entry, false) })
          }
          if (status !== 'pending' && this.model.canDelete(todo.ownerId)) {
            this.action('再次邀请', () => { this.model.manageInvitation(entry, true) }, false, () => todo.members.length < 50)
          }
        }.width('100%')
      }, (entry: DirectedInvitation) => JSON.stringify(entry))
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

  @Builder
  inbox() {
    if (this.model.incoming.some((item: IncomingInvitation) => item.id === this.previewId)) {
      ForEach(this.model.incoming.filter((item: IncomingInvitation) => item.id === this.previewId),
        (invitation: IncomingInvitation) => {
          Stack({ alignContent: Alignment.Start }) {
            Button('返回').fontColor($r('app.color.accent')).backgroundColor(Color.Transparent)
              .onClick(() => { this.previewId = '' })
            Text('确认邀请').width('100%').textAlign(TextAlign.Center).hitTestBehavior(HitTestMode.None)
              .fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
          }.width('100%')
          this.small('单张清单邀请')
          Text(invitation.todo.title).fontSize(20).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
          Text('邀请人 ' + this.model.memberName(invitation.inviter)).fontColor($r('app.color.ink'))
          this.small(creationTime(invitation.expiresAt) + ' 前有效')
          this.notice('只共享这张清单的已有及后续内容，不会建立关系。')
          Button('拒绝邀请').width('100%').height(44).backgroundColor(Color.Transparent).fontColor($r('app.color.collaboration_danger'))
            .enabled(!this.model.busy).onClick(() => { this.model.respond(invitation, false) })
        }, (invitation: IncomingInvitation) => JSON.stringify(invitation))
    } else {
      this.centeredBar('协作邀请', '返回')
      this.small('收到的邀请')
      if (!this.model.incoming.length) { this.small('暂无邀请') }
      ForEach(this.model.incoming, (invitation: IncomingInvitation) => {
        Row({ space: 8 }) {
          Row() { this.icon($r('app.media.ic_checklist'), 17, $r('app.color.accent')) }
            .width(32).height(32).justifyContent(FlexAlign.Center).borderRadius(9).backgroundColor($r('app.color.tint'))
          Column({ space: 4 }) {
            Text(invitation.todo.title).fontColor($r('app.color.ink'))
            this.small(this.model.memberName(invitation.inviter) + ' · 仅此清单 · 待接受')
          }.alignItems(HorizontalAlign.Start).layoutWeight(1)
          this.small('›')
        }.width('100%').padding(12).backgroundColor($r('app.color.panel')).borderRadius(12)
        .onClick(() => { this.previewId = invitation.id })
      }, (invitation: IncomingInvitation) => JSON.stringify(invitation))
      Button('用邀请码加入', { type: ButtonType.Normal }).width('100%').height(44).borderRadius(10)
        .backgroundColor($r('app.color.collaboration_tint')).fontColor($r('app.color.ink'))
        .onClick(() => { this.input = ''; this.scanFailure = ''; this.model.navigate('join') })
    }
  }

  @Builder
  choosePeople() {
    if (this.model.page === 'choose-people') {
      Row() {
        this.action('取消', () => { this.model.back() })
        Blank()
        Text('最近协作人').fontSize(20).fontColor($r('app.color.ink'))
        Blank()
        Blank().width(52)
      }.width('100%')
    } else {
      Row() {
        Text('选择协作人').fontSize(20).fontColor($r('app.color.ink'))
        Blank()
        this.action('完成', () => { this.model.back() })
      }.width('100%')
    }
    if (this.model.page === 'choose-people') {
      this.notice('先选人，再写标题。只共享这张清单。对方接受邀请后可见。')
      this.small('当前协作人')
    }
    if (this.model.recent.length > 20 || this.model.page === 'member-pick') {
      TextInput({ text: this.peopleQuery, placeholder: '按名字搜索' }).onChange((query: string) => { this.peopleQuery = query })
    }
    if (!this.model.recent.length) {
      this.small('暂无最近协作人。先保存个人清单，再按账号或邀请码邀请。')
    } else if (!this.model.visibleRecent(this.peopleQuery).length) {
      this.small('暂无匹配的协作人')
    }
    ForEach(this.model.visibleRecent(this.peopleQuery), (user: RecentCollaborator) => {
      Row({ space: 8 }) {
        MemberAvatar({ user: user, model: this.model, diameter: 32 })
        Text(this.model.memberName(user)).layoutWeight(1).fontColor($r('app.color.ink'))
        if (this.model.page === 'member-pick') {
          this.action('邀请', () => { this.model.sendInvitation(user) })
        } else {
          Checkbox({ name: user.id }).select(this.model.picked(user)).selectedColor($r('app.color.accent')).shape(CheckBoxShape.ROUNDED_SQUARE)
            .accessibilityText(this.model.memberName(user))
            .onChange((picked: boolean) => {
              if (picked !== this.model.picked(user)) this.model.toggleInvitee(user)
            })
        }
      }.width('100%').padding(8).backgroundColor($r('app.color.panel')).borderRadius(12)
      .onClick(() => { if (this.model.page === 'choose-people') this.model.toggleInvitee(user) })
    }, (user: RecentCollaborator) => JSON.stringify(user))
    if (this.model.page === 'choose-people') {
      Button('改为仅自己', { type: ButtonType.Normal }).width('100%').height(44).borderRadius(10)
        .backgroundColor($r('app.color.collaboration_tint')).fontColor($r('app.color.ink'))
        .onClick(() => { this.model.invitees = []; this.model.navigate('create') })
    }
  }

  @Builder
  memberProfile() {
    this.centeredBar('成员资料', '返回')
    if (this.model.memberProfile) {
      Row() {
        this.avatar(() => this.model.memberProfile?.avatar ?? null, this.model.memberProfile.name, '成员头像')
      }.width('100%').padding({ top: 14, bottom: 4 }).justifyContent(FlexAlign.Center)
        .accessibilityText('刷新资料').onClick(() => { if (!this.model.memberProfileLoading) this.model.loadMemberProfile() })
      Divider().color($r('app.color.line'))
      Divider().color($r('app.color.line'))
      Text('昵称：' + this.model.memberProfile.name).fontSize(16).fontColor($r('app.color.ink'))
      Text('性别：' + (this.model.memberProfile.gender ? this.genderLabel(this.model.memberProfile.gender) : '未填写'))
        .fontSize(16).fontColor($r('app.color.ink'))
    } else if (this.model.memberProfileError) {
      this.notice(this.model.memberProfileError)
      this.action('刷新资料', () => { this.model.loadMemberProfile() }, false, () => !this.model.memberProfileLoading)
    } else {
      this.small('正在读取成员资料')
    }
  }

  @Builder
  pageContent() {
    Column({ space: this.model.page === 'board' ? 8 :
      (this.model.page === 'members' || this.model.page === 'join' ? 10 : 12) }) {
        if (this.model.page !== 'auth' && !this.model.online) { this.notice('正在连接服务 · 当前显示上次同步内容') }
        if (this.model.error && this.model.page !== 'join') {
          Row() {
            Text(this.model.error).layoutWeight(1).fontSize(14).fontColor($r('app.color.collaboration_danger'))
            Button('×').width(44).height(44).accessibilityText('关闭错误提示').backgroundColor(Color.Transparent)
              .fontColor($r('app.color.collaboration_danger')).onClick(() => { this.model.error = '' })
          }.width('100%').padding(8).backgroundColor($r('app.color.danger_tint')).borderRadius(10)
        }
        if (this.model.notice) { this.notice(this.model.notice) }
        if (this.model.page === 'auth') {
          Column() { this.auth() }.width('100%').alignItems(HorizontalAlign.Start)
        }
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
        else if (this.model.page === 'read' && this.model.current()) { this.read(this.model.current()!) }
        else if (this.model.page === 'members' && this.model.current()) {
          ForEach([this.model.current()!], (todo: Todo) => { this.members(todo) },
            (todo: Todo) => JSON.stringify(todo))
        }
        else if (this.model.page === 'member-profile') { this.memberProfile() }
        else if (this.model.page === 'invitations') { this.inbox() }
        else if (this.model.page === 'choose-people' || this.model.page === 'member-pick') { this.choosePeople() }
        else if (this.model.page === 'account') {
          this.backbar('个人资料')
          if (!this.model.busy) { this.action('重试读取资料', () => { this.model.openAccount() }) }
        } else if (this.model.page === 'profile') {
          this.profileEditor()
        } else if (this.model.page === 'create' || this.model.page === 'join') {
          if (this.model.page === 'join') {
            this.centeredBar('加入协作', '取消', '确认加入')
            if (this.model.error || this.scanFailure) { this.notice(this.model.error || this.scanFailure) }
            Text('邀请码').fontSize(12).fontWeight(FontWeight.Bold).fontColor($r('app.color.secondary_ink')).margin({ top: 6 })
            this.field('输入收到的邀请码', this.input, (v: string) => { this.input = v }, InputType.Normal, '例如 8A0C2D6E74F190B3')
            Button({ type: ButtonType.Normal }) {
              Row({ space: 5 }) {
                this.icon($r('app.media.ic_camera'), 16, $r('app.color.ink'))
                Text('扫描邀请二维码').fontSize(13).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
              }
            }.width('100%').height(44).backgroundColor(Color.Transparent)
              .border({ width: 1, color: $r('app.color.line'), radius: 10 }).enabled(!this.model.busy)
              .onClick(() => { this.scanFailure = ''; this.model.navigate('scan') })
            Text('扫码识别成功后自动回填邀请码，点右上角「确认加入」才提交。相机不可用时仍可手动输入。')
              .fontSize(12).lineHeight(18).fontColor($r('app.color.secondary_ink'))
            Row({ space: 9 }) {
              this.icon($r('app.media.ic_info'), 17, $r('app.color.accent'))
              Text('已使用、已过期或不属于 TogetherKeep 的邀请码由服务端拒绝，并给出「邀请码无效或已过期」提示。')
                .fontSize(12.5).lineHeight(19).layoutWeight(1).fontColor($r('app.color.secondary_ink'))
            }.alignItems(VerticalAlign.Top).width('100%').backgroundColor($r('app.color.collaboration_tint'))
              .border({ width: 1, color: $r('app.color.line'), radius: 10 }).padding(12)
          } else {
            this.centeredBar('新建清单', '取消')
            this.field('清单标题', this.input, (value: string) => { this.input = value }, InputType.Normal, '例如，周末采购', 120)
            Divider().color($r('app.color.line'))
            this.small('共享范围')
            Row({ space: 8 }) {
              this.icon(this.model.invitees.length ? $r('app.media.ic_users') : $r('app.media.ic_lock'), 18, $r('app.color.secondary_ink'))
              Text(this.model.invitees.length ? '单独共享' : '个人').fontSize(16).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
            }
            if (this.model.invitees.length) {
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(this.model.invitees, (user: User) => {
                  Row({ space: 4 }) {
                    MemberAvatar({ user: user, model: this.model })
                    this.action(this.model.memberName(user) + ' ×', () => { this.model.toggleInvitee(user) })
                  }.padding(4)
                }, (user: User) => user.id)
              }.width('100%')
            } else {
              this.small('仅自己可见')
            }
            this.outlinedAction('更改范围', () => { this.peopleQuery = ''; this.model.choosePeople() })
          }
        }
    }.width('100%').height(this.model.page === 'board' || this.model.page === 'detail' ? '100%' : undefined)
      .padding({ left: 16, right: 16, top: this.model.page === 'auth' ? 16 : 0,
        bottom: this.model.page === 'detail' ? 0 : 16 }).alignItems(HorizontalAlign.Start).backgroundColor($r('app.color.paper'))
  }

  build() {
    if (this.model.page === 'scan') {
      InviteScanner({ unavailable: (message: string) => {
        if (this.model.page === 'scan') { this.scanFailure = message; this.model.navigate('join') }
      }, finish: (code: string) => {
        if (this.model.page !== 'scan') return
        if (code) this.input = code
        this.model.navigate('join')
      } })
    } else if (this.model.page === 'board' || this.model.page === 'detail') {
      Column() { this.pageContent() }.width('100%').height('100%').bindSheet(!!this.panel, this.actionPanel(), {
        height: this.panel === '统一切换前' || this.panel === '建错地方了？' ? SheetSize.LARGE : SheetSize.FIT_CONTENT,
        showClose: false, dragBar: false, backgroundColor: Color.Transparent,
        maskColor: '#4214120E', onDisappear: () => { this.panel = '' }
      })
    } else if (this.model.page === 'invitations' &&
      this.model.incoming.some((item: IncomingInvitation) => item.id === this.previewId)) {
      Column() {
        Scroll() { this.pageContent() }.width('100%').layoutWeight(1).align(Alignment.Top)
        ForEach(this.model.incoming.filter((item: IncomingInvitation) => item.id === this.previewId),
          (invitation: IncomingInvitation) => {
            Button('仅加入这张清单', { type: ButtonType.Normal }).width('calc(100% - 32vp)').height(44).margin({ bottom: 10 }).borderRadius(10)
              .backgroundColor($r('app.color.action')).fontColor($r('app.color.strong_ink')).enabled(!this.model.busy)
              .onClick(() => { this.model.respond(invitation, true) })
          }, (invitation: IncomingInvitation) => JSON.stringify(invitation))
      }.width('100%').height('100%').backgroundColor($r('app.color.paper'))
    } else if (this.model.page === 'create' || this.model.page === 'choose-people') {
      Column() {
        Scroll() { this.pageContent() }.width('100%').layoutWeight(1).align(Alignment.Top)
        Button(this.model.page === 'choose-people' ? '完成 · ' + this.model.invitees.length + ' 人' :
          (this.model.invitees.length ? '保存并邀请 ' + this.model.invitees.length + ' 人' : '保存为个人清单'), { type: ButtonType.Normal })
          .height(44).width('calc(100% - 32vp)').borderRadius(10).margin({ bottom: 10 })
          .backgroundColor($r('app.color.action')).fontColor($r('app.color.strong_ink'))
          .enabled(!this.model.busy && (this.model.page === 'choose-people' ? this.model.invitees.length > 0 : !!this.input.trim()))
          .onClick(() => {
            if (this.model.page === 'choose-people') this.model.navigate('create')
            else this.model.createOrJoin(this.input, false)
          })
      }.width('100%').height('100%').backgroundColor($r('app.color.paper'))
    } else {
      Scroll() { this.pageContent() }
        .width('100%').height('100%').align(Alignment.Top).backgroundColor($r('app.color.paper'))
    }
  }
}
