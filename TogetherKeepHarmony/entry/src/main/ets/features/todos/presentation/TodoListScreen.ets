import { BusinessError, pasteboard } from '@kit.BasicServicesKit'
import { i18n, intl } from '@kit.LocalizationKit'
import { scanBarcode, scanCore } from '@kit.ScanKit'
import { photoAccessHelper } from '@kit.MediaLibraryKit'
import { vibrator } from '@kit.SensorServiceKit'
import { common } from '@kit.AbilityKit'
import { systemShare } from '@kit.ShareKit'
import { inviteQrPayload, parseInviteQr } from '../domain/InviteQRCode'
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
  const formatter = new intl.DateTimeFormat(i18n.System.getSystemLocale(), { dateStyle: 'short', timeStyle: 'short' })
  return '创建于 ' + formatter.format(new Date(createdAt))
}

const BOARD_CONTROL_GAP = 8

@ComponentV2
struct BoardControls {
  @Require @Param model: TodoListModel
  @Local availableWidth: number = 0
  @Local filterWidth: number = 0
  @Local modeWidth: number = 0

  private wraps(): boolean {
    return this.availableWidth > 0 && this.filterWidth + this.modeWidth + BOARD_CONTROL_GAP > this.availableWidth
  }

  build() {
    Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween }) {
      Row() {
        ForEach(['全部', '个人', '协作', '归档'], (tab: string) => {
          Button(tab, { type: ButtonType.Normal }).padding({ left: 6, right: 6 })
            .constraintSize({ minWidth: 44, minHeight: 44 }).fontSize(14).borderRadius(10)
            .fontColor(this.model.filter === tab ? $r('app.color.collaboration_accent') : $r('app.color.collaboration_ink'))
            .backgroundColor(this.model.filter === tab ? $r('app.color.panel') : Color.Transparent)
            .accessibilitySelected(this.model.filter === tab).enabled(!this.model.busy)
            // The 「归档」 filter and the 「归档」 panel action must not share a label.
            .accessibilityText('筛选 ' + tab)
            .onClick(() => { this.model.filter = tab })
        })
      }.borderRadius(10).backgroundColor($r('app.color.collaboration_tint'))
        .flexShrink(0).onSizeChange((_old: SizeOptions, size: SizeOptions) => { this.filterWidth = Number(size.width) })
      Row() {
        Row() {
          ForEach(['卡片', '列表'], (mode: string) => {
            Button(mode, { type: ButtonType.Normal }).constraintSize({ minWidth: 44, minHeight: 44 })
              .padding({ left: 6, right: 6 }).fontSize(14).borderRadius(10).fontColor($r('app.color.accent'))
              .backgroundColor(this.model.cards === (mode === '卡片') ? $r('app.color.panel') : Color.Transparent)
              .accessibilitySelected(this.model.cards === (mode === '卡片')).enabled(!this.model.busy)
              .onClick(() => { this.model.selectMode(mode === '卡片') })
          })
        }.borderRadius(10).backgroundColor($r('app.color.collaboration_tint'))
          .onSizeChange((_old: SizeOptions, size: SizeOptions) => { this.modeWidth = Number(size.width) })
      }.width(this.wraps() ? '100%' : undefined).justifyContent(FlexAlign.End)
        .padding({ top: this.wraps() ? BOARD_CONTROL_GAP : 0 }).flexShrink(0)
    }.width('100%').onSizeChange((_old: SizeOptions, size: SizeOptions) => { this.availableWidth = Number(size.width) })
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
  @Local register: boolean = false
  @Local input: string = ''
  @Local peopleQuery: string = ''
  @Local inviteUsername: string = ''
  @Local revisingConflict: boolean = false
  @Local scanning: boolean = false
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
    if (this.model.page !== 'members') this.inviteUsername = ''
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
    return '未设置'
  }

  @Builder
  avatar(value: () => string | null, name: string, label: string = '本人头像') {
    if (value()) {
      Image(value() ?? '').width(72).height(72).borderRadius(36).objectFit(ImageFit.Cover).accessibilityText(label)
    } else {
      Text(Array.from(name.trim() || '未')[0]).width(72).height(72).borderRadius(36).backgroundColor($r('app.color.tint'))
        .fontSize(28).fontColor($r('app.color.accent')).textAlign(TextAlign.Center).accessibilityText(label)
    }
  }

  @Builder
  profileEditor() {
    Row() {
      this.action('取消', () => { this.model.cancelProfile() })
      Blank()
      Text('个人资料').fontSize(20).fontColor($r('app.color.ink'))
      Blank()
      this.action('保存', () => { this.model.saveProfile() }, true,
        () => !!this.model.profileName.trim() && !this.choosingAvatar)
    }.width('100%')
    Column({ space: 8 }) {
      this.avatar(() => this.model.profileAvatar, this.model.profileName)
      this.action('选择头像', () => { this.chooseAvatar() }, false, () => !this.choosingAvatar)
      if (this.model.profileAvatar) {
        this.action('移除头像', () => { this.model.profileAvatar = null }, false, () => !this.choosingAvatar)
      }
    }.width('100%')
    this.small('昵称')
    TextInput({ text: this.model.profileName, placeholder: '昵称' })
      .accessibilityText('昵称').enabled(!this.model.busy)
      .onChange((name: string) => { this.model.profileName = name })
    this.small('性别')
    Row({ space: 6 }) {
      this.genderOption(null)
      this.genderOption('male')
      this.genderOption('female')
      this.genderOption('other')
    }
  }

  @Builder
  genderOption(gender: Gender) {
    this.action(this.genderLabel(gender), () => { this.model.profileGender = gender },
      this.model.profileGender === gender)
  }

  private async scanInvitation(): Promise<void> {
    if (this.scanning || this.model.page !== 'join') return
    const context = this.getUIContext().getHostContext()
    if (!context || !canIUse('SystemCapability.Multimedia.Scan.ScanBarcode')) {
      this.model.error = '此设备暂不可扫码，可手动输入邀请码。'
      return
    }
    this.scanning = true
    this.model.error = ''
    try {
      const result = await scanBarcode.startScanForResult(context, { scanTypes: [scanCore.ScanType.QR_CODE] })
      if (this.model.page !== 'join') return
      const code = parseInviteQr(result.originalValue)
      if (code) {
        this.input = code
      } else {
        this.model.error = '请扫描相互记邀请二维码，或手动输入邀请码。'
      }
    } catch (error) {
      if (this.model.page === 'join' && (error as BusinessError).code !== 1000500002) {
        this.model.error = '无法使用扫码，请检查相机访问权限，或手动输入邀请码。'
      }
    } finally {
      this.scanning = false
    }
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

  @Builder
  auth() {
    this.heading('相互记')
    Row({ space: 4 }) {
      this.action('登录', () => { this.register = false; this.model.error = '' }, !this.register)
      this.action('注册', () => { this.register = true; this.model.error = '' }, this.register)
    }
    this.small('账户')
    TextInput({ text: this.name, placeholder: '用户名' }).maxLength(40)
      .onChange((v: string) => { this.name = v })
    TextInput({ text: this.password, placeholder: this.register ? '密码（至少 6 个字符）' : '密码' }).type(InputType.Password).maxLength(128)
      .onChange((v: string) => { this.password = v })
    this.small('同步服务')
    TextInput({ text: this.address, placeholder: '服务地址' })
      .accessibilityText('服务地址').onChange((v: string) => { this.address = v })
    this.action(() => this.model.busy ? '正在连接…' : this.register ? '注册并进入面板' : '登录', () => {
      this.model.auth(this.register, this.name, this.password, this.address).then(() => {
        if (this.model.page !== 'auth') { this.password = ''; this.name = ''; this.register = false }
      })
    }, true, () => !!this.address.trim() && !!this.name.trim() && this.password.length >= (this.register ? 6 : 1))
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
    // The tap that ends a long press opens the panel instead of the detail page.
    if (this.pressedId === todo.id || this.menuId === todo.id) return
    this.model.open(todo.id)
  }

  // One long-press recogniser for cards and rows: arm on recognition, open the
  // panel on release, heal on cancel.
  private pressGesture(todo: Todo): LongPressGestureInterface {
    return LongPressGesture({ duration: 500, repeat: false })
      .onAction(() => { this.arm(todo.id) })
      .onActionEnd(() => { this.releasePress(todo.id) })
      .onActionCancel(() => { this.cancelPress(todo.id) })
  }

  // Passive companion of the same press: a new touch heals leftovers, and the
  // lift or cancel still reaches the press state when the gesture callback does not.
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
    const title = todo.title
    const archive = todo.archivedByMe ? '取消归档' : '归档'
    if (this.model.canDelete(todo.ownerId)) {
      this.getUIContext().showActionSheet({
        title: title,
        // ActionSheetOptions requires `message`; the title alone names the list.
        message: '',
        autoCancel: true,
        confirm: { value: '取消', action: () => { this.closeBoardMenu() } },
        sheets: [
          { title: '协作', action: () => { this.menuMembers(id) } },
          { title: archive, action: () => { this.menuArchive(id) } },
          { title: '删除', action: () => { this.menuDelete(id) } }
        ],
        cancel: () => { this.closeBoardMenu() }
      })
    } else {
      this.getUIContext().showActionSheet({
        title: title,
        // ActionSheetOptions requires `message`; the title alone names the list.
        message: '',
        autoCancel: true,
        confirm: { value: '取消', action: () => { this.closeBoardMenu() } },
        sheets: [
          { title: '协作', action: () => { this.menuMembers(id) } },
          { title: archive, action: () => { this.menuArchive(id) } }
        ],
        cancel: () => { this.closeBoardMenu() }
      })
    }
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
          Text(todo.title).fontSize(16).fontWeight(600).fontColor($r('app.color.ink'))
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
          CollaboratorStack({ todo: todo, model: this.model, diameter: 18, available: this.cardStackWidth() })
        }.width('100%').alignItems(VerticalAlign.Top)
        CreatorLine({ todo: todo, model: this.model, date: creationDate(todo.createdAt) })
        if (this.model.blocked(todo)) {
          this.small('🔒 ' + todo.lock!.name + '正在编辑 · 只读')
        }
        Text(todo.items.length ? this.model.progress(todo) : '0/0').fontSize(12).fontWeight(600).fontFamily('monospace')
          .fontColor($r('app.color.secondary_ink')).width('100%').textAlign(TextAlign.End)
      }.width('100%').alignItems(HorizontalAlign.Start).margin({ bottom: 2 })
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
              Text(record.lastRecord.actorName + ' ' + actionLabel(record.lastRecord))
                .fontSize(12).fontColor(record.lastRecord.action === 'check' ? $r('app.color.check') : $r('app.color.secondary_ink')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            }
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        }.width('100%').height(record.lastRecord ? 44 : 34)
      }, (record: Item) => JSON.stringify(record) + JSON.stringify(todo.lock))
      if (todo.items.length > PREVIEW_LIMIT) {
        Text('查看全部 ' + todo.items.length + ' 项').fontSize(13).fontColor($r('app.color.accent'))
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
    .gesture(this.pressGesture(todo))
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
      this.tile(todo)
      Column({ space: 4 }) {
        Text(todo.title).fontSize(18).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        CreatorLine({ todo: todo, model: this.model, date: creationDate(todo.createdAt) })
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
        left: this.model.isMine(todo) ? 3 : 0, top: this.highlighted(todo) ? 1.5 : 0,
        right: this.highlighted(todo) ? 1.5 : 0, bottom: this.highlighted(todo) ? 1.5 : 0
      },
      color: this.highlighted(todo) || this.model.isMine(todo) ? $r('app.color.accent') : Color.Transparent
    })
    .onClick(() => { this.openDetail(todo) })
    .accessibilityDescription(TODO_MENU_HINT)
    .gesture(this.pressGesture(todo))
    .onTouch((event: TouchEvent) => { this.pressTouch(todo, event) })
  }

  @Builder
  board() {
    Row({ space: 6 }) {
      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.person')).fontSize(18).fontColor([$r('app.color.accent')])
      }.width(44).height(44).backgroundColor($r('app.color.tint')).accessibilityText('账户')
        .bindMenu([
          { value: '个人资料', action: () => { this.avatarRequest++; this.choosingAvatar = false; this.model.openAccount() } },
          { value: '用邀请码加入', action: () => { this.input = ''; this.model.navigate('join') } },
          { value: this.model.endpoint, enabled: false, action: () => {} },
          { value: '退出登录', action: () => { this.confirmLogout() } }
        ])
      Blank()
      this.boardAction(() => '新建 Todo', () => { this.input = ''; this.model.beginCreation() }, true)
      Button(this.model.incoming.length ? '更多 · ' + this.model.incoming.length : '更多', { type: ButtonType.Normal })
        .height(44).fontSize(14).fontColor($r('app.color.accent')).backgroundColor($r('app.color.panel')).borderRadius(10)
        .bindMenu([{ value: '协作邀请' + (this.model.incoming.length ? ' · ' + this.model.incoming.length : ''),
          action: () => { this.model.navigate('invitations') } }])
    }.width('100%')
    if (this.model.incoming.length && this.model.incoming[0].id !== this.hiddenInvite) {
      Row({ space: 8 }) {
        MemberAvatar({ user: this.model.incoming[0].inviter, model: this.model, diameter: 26 })
        Text(this.invitationSummary()).fontSize(14).fontColor($r('app.color.collaboration_accent'))
          .layoutWeight(1).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.model.incoming.length > 1) {
          Text('等 ' + this.model.incoming.length + ' 个邀请')
            .fontSize(13).fontColor($r('app.color.collaboration_accent')).flexShrink(0)
        }
        Button('×').width(44).height(44).fontColor($r('app.color.accent')).backgroundColor(Color.Transparent)
          .accessibilityText('收起邀请提示').onClick(() => { this.hiddenInvite = this.model.incoming[0].id })
      }.width('100%').padding(10).borderRadius(10).backgroundColor($r('app.color.collaboration_banner'))
      .accessibilityText(this.invitationBanner())
      .onClick(() => {
        this.model.navigate('invitations')
      })
    }
    BoardControls({ model: this.model })
    if (!this.model.rows().length) {
      Column() {
        this.small(this.model.filter === '归档' ? '暂无归档的 Todo' : '暂无 Todo')
        if (this.model.filter !== '归档') {
          this.action('创建第一张清单', () => { this.input = ''; this.model.beginCreation() })
        }
      }.width('100%').padding({ top: 44, bottom: 44 }).justifyContent(FlexAlign.Center)
      .borderRadius(16).border({ width: 1, color: $r('app.color.line'), style: BorderStyle.Dashed })
    } else if (this.model.cards) {
      WaterFlow() {
        ForEach(this.model.rows(), (todo: Todo) => {
          FlowItem() { this.card(todo) }
            .width(this.waterfallItemWidth || '100%')
        }, (todo: Todo) => JSON.stringify(todo))
      }.width('100%').layoutWeight(1).columnsTemplate(this.waterfallColumns).columnsGap(WATERFALL_GAP).rowsGap(WATERFALL_GAP)
        .onSizeChange((_old: SizeOptions, current: SizeOptions) => {
          if (typeof current.width === 'number' && current.width > 0) {
            const columns = current.width >= 600 ? 3 : 2
            // A percentage width on the card can resolve against WaterFlow instead of its column.
            this.waterfallItemWidth = (current.width - (columns - 1) * WATERFALL_GAP) / columns
            this.waterfallColumns = '1fr '.repeat(columns).trim()
          }
        })
    } else {
      List({ space: 8 }) {
        ForEach(this.model.rows(), (todo: Todo) => {
          ListItem() { this.listRow(todo) }
            .swipeAction({ end: this.model.canDelete(todo.ownerId) && this.model.online && !this.model.blocked(todo) ?
              this.deleteAction.bind(this, todo) : undefined })
        }, (todo: Todo) => JSON.stringify(todo))
      }.width('100%').layoutWeight(1)
        .onSizeChange((_old: SizeOptions, current: SizeOptions) => {
          if (typeof current.width === 'number' && current.width > 0) this.listWidth = Number(current.width)
        })
    }
  }
  private confirmLogout(): void {
    this.getUIContext().showAlertDialog({
      title: '退出登录？', message: '可以再次登录以查看清单。', primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '退出', action: () => { this.model.logout() } }
    })
  }
  @Builder
  deleteAction(todo: Todo, item?: Item) {
    Button('删除', { type: ButtonType.Normal }).height(48).width(64).borderRadius(10)
      .backgroundColor($r('app.color.danger_tint')).fontColor($r('app.color.collaboration_danger'))
      .enabled(!this.model.busy && this.model.online && !this.model.blocked(todo))
      .onClick(() => { this.confirmDelete(todo, item) })
  }
  @Builder
  boardAction(label: () => string, activate: () => void, primary: boolean = false) {
    Button(label(), { type: ButtonType.Normal })
      .height(44).constraintSize({ minWidth: 44 }).padding({ left: 8, right: 8 }).borderRadius(10)
      .fontSize(13).fontColor(primary ? $r('app.color.collaboration_on_primary') : $r('app.color.collaboration_accent'))
      .backgroundColor(primary ? $r('app.color.collaboration_primary') : $r('app.color.panel'))
      .border({ width: 1, color: primary ? $r('app.color.collaboration_primary') : $r('app.color.line') })
      .enabled(!this.model.busy).onClick(activate)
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
  detailContent(todo: Todo) {
    // 头部间距收紧：详情的事项行才是这一页的主体。
    Column({ space: 6 }) {
      Row() {
        this.action('‹ 面板', () => { this.model.back() })
        Blank()
        this.action('成员 · ' + todo.members.length, () => { this.model.navigate('members') })
        if (todo.titleVersion !== undefined) {
          Button('更多').height(44).fontColor($r('app.color.accent')).backgroundColor($r('app.color.tint'))
            .bindMenu(this.detailMenu(todo))
        }
      }.width('100%')
      Row() {
        Text(todo.title).fontSize(20).fontWeight(FontWeight.Medium).layoutWeight(1).fontColor($r('app.color.ink'))
        if (todo.titleVersion !== undefined) { this.small(this.model.blocked(todo) ? '只读' : '›') }
      }.width('100%').constraintSize({ minHeight: 44 }).accessibilityDescription('编辑标题')
        .enabled(todo.titleVersion !== undefined && this.model.online && !this.model.busy && !this.model.blocked(todo))
        .onClick(() => { this.model.editTitle() })
      if (todo.archivedByMe) {
        Row({ space: 8 }) {
          Text('已归档').fontSize(14).fontWeight(FontWeight.Medium).fontColor($r('app.color.collaboration_accent'))
          this.action('取消归档', () => { this.model.archive(todo) })
        }.width('100%').padding(8).borderRadius(10).backgroundColor($r('app.color.collaboration_tint'))
        .justifyContent(FlexAlign.SpaceBetween)
      }
      this.small(creationTime(todo.createdAt))
      if (todo.items.length) {
        this.small('已完成 ' + this.model.progress(todo))
        Progress({ value: todo.items.filter((item: Item) => item.done).length, total: todo.items.length,
          type: ProgressType.Linear }).width('100%').color($r('app.color.check')).backgroundColor($r('app.color.check_tint'))
      } else { this.small('暂无事项') }
      if (todo.lock) {
        this.notice(todo.lock.mine ? '你正在编辑 · 此 Todo 已锁定' : '🔒 ' + todo.lock.name + '正在编辑 · 此 Todo 当前只读')
      }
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
                Text(record.text.split('\n')[0]).fontSize(15).fontWeight(FontWeight.Medium)
                  .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                  .fontColor(record.done ? $r('app.color.secondary_ink') : $r('app.color.ink'))
                  .decoration({ type: record.done ? TextDecorationType.LineThrough : TextDecorationType.None })
                if (record.text.includes('\n')) {
                  Text(record.text.split('\n')[1]).fontSize(12).fontColor($r('app.color.secondary_ink'))
                    .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                }
              }.layoutWeight(1).constraintSize({ minHeight: 38 }).justifyContent(FlexAlign.Center)
              .alignItems(HorizontalAlign.Start).onClick(() => { this.model.start(record) })
              Text(this.model.blocked(todo) ? '只读' : '›').fontSize(14).fontColor($r('app.color.secondary_ink'))
                .onClick(() => { this.model.start(record) })
            }.padding({ top: 2, bottom: 2, left: 8, right: 8 }).width('100%').constraintSize({ minHeight: 38 })
            .backgroundColor($r('app.color.panel'))
            if (record.lastRecord) { this.itemHistory(record) }
          }.width('100%')
        }.swipeAction({ end: this.model.canDelete(record.creatorId) && this.model.online && !this.model.blocked(todo) ?
          this.deleteAction.bind(this, todo, record) : undefined })
      }, (record: Item) => JSON.stringify(record) + JSON.stringify(todo.lock))
    }.width('100%').layoutWeight(1).divider({ strokeWidth: 1, color: $r('app.color.line') })
    Button(this.model.blocked(todo) ? '＋ 写一条草稿' : '＋ 添加事项', { type: ButtonType.Normal })
      .width('100%').height(44).borderRadius(10).backgroundColor($r('app.color.action')).fontColor($r('app.color.strong_ink'))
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
    this.getUIContext().showAlertDialog({
      title: item ? '删除此事项？' : '删除此 Todo？',
      message: item ? item.text.split('\n')[0] : '删除后协作成员会同时失去这条 Todo，不可恢复',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '删除', action: () => { this.model.delete(todo, item) } }
    })
  }

  @Builder
  edit() {
    Row() {
      this.action('取消', () => { this.cancelEdit() })
      Blank()
      Text(this.model.editingTitle() ? '编辑标题' : (this.model.draft?.itemId ? '编辑事项' : '添加事项'))
        .fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
      Blank()
      this.action('完成', () => {
        this.revisingConflict = false
        if (!this.model.conflict) this.model.save()
      }, true, () => !!this.model.editingText.trim())
    }.width('100%')
    this.small((this.model.current()?.title ?? '') + (this.model.draft?.lease ? '  ·  已锁定 Todo' : '  ·  本机草稿'))
    if (this.model.editingTitle()) {
      TextInput({ text: this.model.editingText, placeholder: 'Todo 标题' }).maxLength(120)
        .defaultFocus(true).enabled(!this.model.busy && !this.model.draft?.pending)
        .onChange((v: string) => { this.model.changeText(v) })
    } else {
      TextArea({ text: this.model.editingText, placeholder: '写下你要做的事…' })
        .backgroundColor($r('app.color.paper')).fontColor($r('app.color.ink')).fontSize(18).height(270)
        .defaultFocus(true).enabled(!this.model.busy && !this.model.draft?.pending)
        .onChange((v: string) => { this.model.changeText(v) })
    }
    if (this.model.draft?.pending) { this.small('上次保存等待确认，点「完成」重试。') }
    this.action('保留草稿并返回', () => { this.model.leaveDraft(false) })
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
    this.backbar('事项详情')
    if (this.model.blocked(todo)) { this.notice(todo.lock!.name + '正在编辑 · 只读') }
    ForEach(todo.items.filter((r: Item) => r.id === this.model.readId), (record: Item) => {
      Text(record.text).fontSize(18).fontColor($r('app.color.ink')).width('100%')
      if (!this.model.blocked(todo)) { this.action('编辑', () => { this.model.start(record) }) }
    }, (record: Item) => JSON.stringify(record) + JSON.stringify(todo.lock))
  }
  @Builder
  members(todo: Todo) {
    Row() {
      Text('协作成员').fontSize(20).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
      Blank()
      this.action('完成', () => { this.model.back() })
    }.width('100%')
    this.heading(todo.title)
    this.small('已加入 · ' + todo.members.length + ' 人')
    ForEach(todo.members, (user: User) => {
      Row() {
        MemberAvatar({ user: user, model: this.model, diameter: 32 })
        if (this.model.isSelf(user)) {
          Text(this.model.memberName(user)).fontSize(16).fontColor($r('app.color.ink'))
        } else {
          this.action(this.model.memberName(user), () => { this.model.openMemberProfile(user) })
        }
        Blank()
        if (user.id === todo.ownerId) { this.small('创建者') }
        else if (this.model.canDelete(todo.ownerId)) {
          this.action('移除', () => {
            this.getUIContext().showAlertDialog({
              title: '移除' + this.model.memberName(user) + '？', message: '此成员将失去对此 Todo 的访问权限。',
              primaryButton: { value: '取消', action: () => {} },
              secondaryButton: { value: '移除成员', action: () => { this.model.removeMember(user.id) } }
            })
          })
        }
      }.width('100%').constraintSize({ minHeight: 44 })
    }, (user: User) => JSON.stringify(user))
    this.invitationGroup(todo, 'pending', '待确认')
    this.invitationGroup(todo, 'declined', '已拒绝')
    this.invitationGroup(todo, 'expired', '已过期')
    if (this.model.canDelete(todo.ownerId)) {
      if (todo.members.length >= 50) {
        this.small('成员已满')
      }
      this.small('定向邀请')
      TextInput({ text: this.inviteUsername, placeholder: '用户名' }).maxLength(40)
        .enabled(!this.model.busy && todo.members.length < 50).onChange((value: string) => { this.inviteUsername = value })
      this.action('发送邀请', () => {
        this.model.sendInvitation(this.inviteUsername).then(() => { if (!this.model.error) this.inviteUsername = '' })
      }, false, () => !!this.inviteUsername.trim() && todo.members.length < 50)
      this.action('选择协作人', () => { this.peopleQuery = ''; this.model.choosePeople(true) },
        false, () => todo.members.length < 50)
      this.small('链接邀请')
      this.action(this.model.code ? '生成新的邀请码' : '生成邀请码', () => { this.model.invite() }, true, () => todo.members.length < 50)
      if (this.model.code) {
        Column() {
          QRCode(inviteQrPayload(this.model.code)).width(168).height(168)
            .color(Color.Black).backgroundColor(Color.White).accessibilityText('协作邀请二维码')
        }.padding(28).backgroundColor(Color.White)
        this.small('让对方在面板点「加入协作」扫码，或长按复制下方邀请码。邀请 24 小时内有效。')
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
            this.action('撤回邀请', () => { this.model.manageInvitation(entry, false) })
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
    this.backbar('协作邀请')
    if (!this.model.incoming.length) { this.small('暂无协作邀请') }
    ForEach(this.model.incoming, (invitation: IncomingInvitation) => {
      Row({ space: 8 }) {
        MemberAvatar({ user: invitation.inviter, model: this.model, diameter: 32 })
        Column({ space: 4 }) {
          Text(invitation.todo.title).fontColor($r('app.color.ink'))
          this.small(this.model.memberName(invitation.inviter) + ' 邀请你协作')
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        this.action('拒绝', () => { this.model.respond(invitation, false) })
        this.action('接受', () => { this.model.respond(invitation, true) }, true)
      }.width('100%').padding(12).backgroundColor($r('app.color.panel')).borderRadius(12)
    }, (invitation: IncomingInvitation) => JSON.stringify(invitation))
  }

  @Builder
  choosePeople() {
    if (this.model.page === 'choose-people') {
      Row() {
        this.action('取消', () => { this.model.back() })
        Blank()
        Text('最近协作人').fontSize(20).fontColor($r('app.color.ink'))
        Blank()
        this.action(() => '完成 · ' + this.model.invitees.length + ' 人', () => { this.model.navigate('create') }, true)
      }.width('100%')
    } else {
      Row() {
        Text('选择协作人').fontSize(20).fontColor($r('app.color.ink'))
        Blank()
        this.action('完成', () => { this.model.back() })
      }.width('100%')
    }
    TextInput({ text: this.peopleQuery, placeholder: '按名字搜索' })
      .onChange((query: string) => { this.peopleQuery = query })
    if (!this.model.recent.length) {
      this.small('还没有协作过的人，可以先创建，再到详情邀请')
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
          Checkbox({ name: user.id }).select(this.model.picked(user))
            .accessibilityText(this.model.memberName(user))
            .onChange((picked: boolean) => {
              if (picked !== this.model.picked(user)) this.model.toggleInvitee(user)
            })
        }
      }.width('100%').padding(8).backgroundColor($r('app.color.panel')).borderRadius(12)
      .onClick(() => { if (this.model.page === 'choose-people') this.model.toggleInvitee(user) })
    }, (user: RecentCollaborator) => JSON.stringify(user))
  }

  @Builder
  memberProfile() {
    this.backbar('成员资料')
    if (this.model.memberProfile) {
      this.heading(this.model.memberProfile.name)
      this.avatar(() => this.model.memberProfile?.avatar ?? null, this.model.memberProfile.name, '成员头像')
      this.small('性别 · ' + this.genderLabel(this.model.memberProfile.gender))
    } else if (this.model.memberProfileError) {
      this.notice(this.model.memberProfileError)
    } else {
      this.small('正在读取成员资料')
    }
    this.action('刷新资料', () => { this.model.loadMemberProfile() }, false, () => !this.model.memberProfileLoading)
  }

  @Builder
  pageContent() {
    Column({ space: 12 }) {
        if (this.model.page !== 'auth' && !this.model.online) { this.notice('正在连接服务 · 当前显示上次同步内容') }
        if (this.model.error) {
          Row() {
            Text(this.model.error).layoutWeight(1).fontSize(14).fontColor($r('app.color.collaboration_danger'))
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
          Row() {
            this.action('取消', () => { this.model.back() })
            Blank()
            Text(this.model.page === 'join' ? '加入协作' : '新建 Todo').fontSize(20).fontColor($r('app.color.ink'))
            Blank()
            this.action(this.model.page === 'join' ? '确认加入' : '创建', () => {
              this.model.createOrJoin(this.input, this.model.page === 'join')
            }, true, () => !!this.input.trim() && !this.scanning)
          }.width('100%')
          if (this.model.page === 'join') {
            this.action('扫描邀请二维码', () => { this.scanInvitation() }, false, () => !this.scanning)
          }
          TextInput({ text: this.input, placeholder: this.model.page === 'join' ? '邀请码' : 'Todo 标题' })
            .defaultFocus(this.model.page === 'create').onChange((v: string) => { this.input = v })
          if (this.model.page === 'create') {
            this.small('邀请协作（可选）')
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
              this.small('暂不邀请，创建后可在详情邀请协作')
            }
            this.action('最近协作人', () => { this.peopleQuery = ''; this.model.choosePeople() })
          }
        }
    }.width('100%').height(this.model.page === 'board' || this.model.page === 'detail' ? '100%' : undefined)
      .padding(16).alignItems(HorizontalAlign.Start).backgroundColor($r('app.color.paper'))
  }

  build() {
    if (this.model.page === 'board' || this.model.page === 'detail') {
      this.pageContent()
    } else {
      Scroll() { this.pageContent() }
        .width('100%').height('100%').align(Alignment.Top).backgroundColor($r('app.color.paper'))
    }
  }
}
