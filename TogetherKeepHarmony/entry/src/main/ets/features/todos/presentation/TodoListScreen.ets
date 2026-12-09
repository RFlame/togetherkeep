import { BusinessError } from '@kit.BasicServicesKit'
import { i18n, intl } from '@kit.LocalizationKit'
import { scanBarcode, scanCore } from '@kit.ScanKit'
import { photoAccessHelper } from '@kit.MediaLibraryKit'
import { vibrator } from '@kit.SensorServiceKit'
import { inviteQrPayload, parseInviteQr } from '../domain/InviteQRCode'
import { DirectedInvitation, Gender, IncomingInvitation, Item, RecentCollaborator, Todo, User } from '../domain/TodoRepository'
import { TodoListModel } from './TodoListModel'
import { loadAvatarImage } from './AvatarImage'
import { CollaborationLine, MemberAvatar } from './CollaborationLine'

const WATERFALL_GAP = 10
const TODO_MENU_HINT = '长按打开菜单'

function creationTime(createdAt: number | null | undefined): string {
  if (typeof createdAt !== 'number' || !Number.isFinite(createdAt)) return '创建时间未知'
  const formatter = new intl.DateTimeFormat(i18n.System.getSystemLocale(), { dateStyle: 'short', timeStyle: 'short' })
  return '创建于 ' + formatter.format(new Date(createdAt))
}

@ComponentV2
export struct TodoListScreen {
  @Local waterfallColumns: string = '1fr'
  @Local waterfallItemWidth: number = 0
  @Require @Param model: TodoListModel
  @Local name: string = ''
  @Local password: string = ''
  @Local address: string = ''
  @Local register: boolean = false
  @Local input: string = ''
  @Local peopleQuery: string = ''
  @Local scanning: boolean = false
  @Local choosingAvatar: boolean = false
  private avatarRequest: number = 0

  aboutToAppear(): void { this.address = this.model.endpoint }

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
  avatar(value: () => string | null, label: string = '本人头像') {
    if (value()) {
      Image(value() ?? '').width(72).height(72).borderRadius(36).objectFit(ImageFit.Cover).accessibilityText(label)
    } else {
      Text('暂无头像').width(72).height(72).borderRadius(36).backgroundColor($r('app.color.tint'))
        .fontSize(13).fontColor($r('app.color.secondary_ink')).textAlign(TextAlign.Center)
    }
  }

  @Builder
  profileEditor() {
    this.backbar('编辑个人资料')
    Row({ space: 8 }) {
      this.avatar(() => this.model.profileAvatar)
      this.action('选择头像', () => { this.chooseAvatar() }, false, () => !this.choosingAvatar)
      if (this.model.profileAvatar) {
        this.action('移除头像', () => { this.model.profileAvatar = null }, false, () => !this.choosingAvatar)
      }
    }
    this.small('姓名')
    TextInput({ text: this.model.profileName, placeholder: '姓名' })
      .accessibilityText('姓名').enabled(!this.model.busy)
      .onChange((name: string) => { this.model.profileName = name })
    this.small('性别')
    Row({ space: 6 }) {
      this.genderOption(null)
      this.genderOption('male')
      this.genderOption('female')
      this.genderOption('other')
    }
    Row({ space: 8 }) {
      this.action('取消', () => { this.model.cancelProfile() }, false, () => !this.choosingAvatar)
      this.action('保存', () => { this.model.saveProfile() }, true,
        () => !!this.model.profileName.trim() && !this.choosingAvatar)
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
        this.model.error = '请扫描 TogetherKeep 邀请二维码，或手动输入邀请码。'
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
    Button(typeof label === 'string' ? label : label(), { type: ButtonType.Capsule })
      .fontColor(primary ? $r('app.color.strong_ink') : $r('app.color.accent'))
      .backgroundColor(primary ? $r('app.color.action') : $r('app.color.tint'))
      .fontSize(14).fontWeight(FontWeight.Medium).height(40).constraintSize({ minWidth: 44 })
      .padding({ left: 12, right: 12 }).enabled(enabled() && !this.model.busy)
      .onClick(click)
  }

  @Builder
  heading(value: string) {
    Text(value).fontSize(31).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
      .width('100%').maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis })
  }

  @Builder
  small(value: string) {
    Text(value).fontSize(13).fontColor($r('app.color.secondary_ink'))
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
    if (this.register) { this.heading('创建账号') }
    else { this.heading('登录一起记') }
    TextInput({ text: this.address, placeholder: '服务地址，如 http://192.168.1.2:8787' })
      .accessibilityText('服务地址').onChange((v: string) => { this.address = v })
    TextInput({ text: this.name, placeholder: '用户名' }).maxLength(40)
      .onChange((v: string) => { this.name = v })
    TextInput({ text: this.password, placeholder: '密码（至少 6 位）' }).type(InputType.Password).maxLength(128)
      .onChange((v: string) => { this.password = v })
    this.action(() => this.register ? '注册并登录' : '登录', () => {
      this.model.auth(this.register, this.name, this.password, this.address).then(() => {
        if (this.model.page !== 'auth') this.password = ''
      })
    }, true, () => !!this.name.trim() && this.password.length >= 6)
    this.action(() => this.register ? '已有账号，去登录' : '创建新账号', () => {
      this.model.error = ''
      this.register = !this.register
    })
  }

  @Builder
  check(todo: Todo, record: Item, preview: boolean) {
    Row({ space: 7 }) {
      Text(record.done ? '✓' : '').width(20).height(20).borderRadius(10)
        .border({ width: 1, color: record.done ? $r('app.color.check') : $r('app.color.secondary_ink') })
        .backgroundColor(record.done ? $r('app.color.check_tint') : Color.Transparent)
        .fontSize(14).fontColor($r('app.color.check')).textAlign(TextAlign.Center)
      if (preview) {
        Text(record.text.split('\n')[0]).layoutWeight(1).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          .fontSize(14).fontColor(record.done ? $r('app.color.secondary_ink') : $r('app.color.ink'))
          .decoration({ type: record.done ? TextDecorationType.LineThrough : TextDecorationType.None })
      }
    }.width(preview ? '100%' : 44).constraintSize({ minHeight: 44 })
    .justifyContent(preview ? FlexAlign.Start : FlexAlign.Center)
    .opacity(this.model.blocked(todo) ? 0.6 : 1)
    .enabled(!this.model.blocked(todo) && this.model.online && !this.model.busy)
    .accessibilityText((record.done ? '取消完成 ' : '完成 ') + record.text.split('\n')[0])
    .onClick(() => { this.model.check(todo, record) })
  }
  @Builder
  todoMenu(todo: Todo) {
    Menu() {
      MenuItem({ content: '协作' }).onClick(() => { this.model.openMembers(todo) })
      MenuItem({ content: todo.archivedByMe ? '取消归档' : '归档' })
        .onClick(() => { this.model.archive(todo) })
      if (this.model.owner(todo)) {
        MenuItem({ content: '删除' }).contentFontColor($r('app.color.collaboration_danger'))
          .onClick(() => { this.confirmDelete(todo) })
      }
    }.accessibilityText('Todo 操作')
  }

  private menuFeedback(): void {
    try {
      vibrator.startVibration({ type: 'time', duration: 25 }, { usage: 'touch' }).catch(() => {})
    } catch (_) {
      // The menu remains available on devices that lack a vibrator.
    }
  }

  @Builder
  card(todo: Todo) {
    Column({ space: 3 }) {
      Column({ space: 4 }) {
        Row() {
          Blank()
          this.small(this.model.progress(todo) + ' ›')
        }.width('100%')
        Text(todo.title).fontSize(18).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        CollaborationLine({ todo: todo, model: this.model })
        if (this.model.blocked(todo)) {
          this.small(todo.lock!.name + '正在编辑 · 只读')
        }
        this.small(creationTime(todo.createdAt))
      }.width('100%').alignItems(HorizontalAlign.Start).padding({ bottom: 6 })
      .onClick(() => { this.model.open(todo.id) })
      .accessibilityDescription(TODO_MENU_HINT)
      ForEach(this.model.previewItems(todo), (record: Item) => {
        Divider().color($r('app.color.line'))
        this.check(todo, record, true)
      }, (record: Item) => JSON.stringify(record) + JSON.stringify(todo.lock))
      if (todo.items.length > 3) {
        Text('查看全部 ' + todo.items.length + ' 项 ›').fontSize(13).fontColor($r('app.color.accent'))
          .height(40).onClick(() => { this.model.open(todo.id) })
      }
    }.width(this.waterfallItemWidth || '100%').padding(12).alignItems(HorizontalAlign.Start)
    .backgroundColor($r('app.color.panel')).borderRadius(15).border({ width: 1, color: $r('app.color.line') })
    .bindContextMenu(this.todoMenu(todo), ResponseType.LongPress, {
      preview: MenuPreviewMode.IMAGE, previewBorderRadius: 15, onAppear: () => { this.menuFeedback() }
    })
  }
  @Builder
  listRow(todo: Todo) {
    Row({ space: 12 }) {
      Column({ space: 4 }) {
        Text(todo.title).fontSize(18).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
        CollaborationLine({ todo: todo, model: this.model, diameter: 16 })
        this.small(creationTime(todo.createdAt))
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      this.small(this.model.progress(todo) + ' ›')
    }.padding(14).width('100%').backgroundColor($r('app.color.panel')).borderRadius(12)
    .onClick(() => { this.model.open(todo.id) })
    .accessibilityDescription(TODO_MENU_HINT)
    .bindContextMenu(this.todoMenu(todo), ResponseType.LongPress, {
      preview: MenuPreviewMode.IMAGE, previewBorderRadius: 12, onAppear: () => { this.menuFeedback() }
    })
  }

  @Builder
  board() {
    Row({ space: 6 }) {
      Text('我的 Todo').fontSize(22).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
        .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      this.boardAction(() => this.model.cards ? '列表' : '卡片', () => { this.model.selectMode(!this.model.cards) })
      this.boardAction(() => '更多', () => { this.model.navigate('more') })
      this.boardAction(() => '＋ 新建', () => { this.input = ''; this.model.beginCreation() }, true)
    }.width('100%')
    if (this.model.incoming.length) {
      Row({ space: 8 }) {
        MemberAvatar({ user: this.model.incoming[0].inviter, model: this.model, diameter: 26 })
        Text(this.invitationSummary()).fontSize(14).fontColor($r('app.color.collaboration_accent'))
          .layoutWeight(1).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.model.incoming.length > 1) {
          Text('等 ' + this.model.incoming.length + ' 个邀请')
            .fontSize(13).fontColor($r('app.color.collaboration_accent')).flexShrink(0)
        }
        Text('›').fontColor($r('app.color.collaboration_accent'))
      }.width('100%').padding(10).borderRadius(10).backgroundColor($r('app.color.collaboration_banner'))
      .accessibilityGroup(true).accessibilityText(this.invitationBanner())
      .onClick(() => {
        if (this.model.incoming.length === 1) this.model.openInvitation(this.model.incoming[0])
        else this.model.navigate('invitations')
      })
    }
    Row({ space: 6 }) {
      ForEach(['全部', '个人', '协作', '归档'], (tab: string) => {
        Button(tab, { type: ButtonType.Normal }).layoutWeight(1).height(38).fontSize(14).borderRadius(10)
          .fontColor(this.model.filter === tab ? $r('app.color.collaboration_accent') : $r('app.color.collaboration_ink'))
          .backgroundColor(this.model.filter === tab ? $r('app.color.panel') : Color.Transparent)
          .accessibilitySelected(this.model.filter === tab)
          .enabled(!this.model.busy)
          .onClick(() => { this.model.filter = tab })
      })
    }.width('100%').padding(4).borderRadius(13).backgroundColor($r('app.color.collaboration_tint'))
    if (!this.model.rows().length) {
      Column() {
        this.small(this.model.filter === '归档' ? '暂无归档的 Todo' : '暂无 Todo')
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
            const columns = Math.max(1, Math.floor((current.width + WATERFALL_GAP) / 155))
            // A percentage width on the card can resolve against WaterFlow instead of its column.
            this.waterfallItemWidth = (current.width - (columns - 1) * WATERFALL_GAP) / columns
            this.waterfallColumns = '1fr '.repeat(columns).trim()
          }
        })
    } else {
      List({ space: 8 }) {
        ForEach(this.model.rows(), (todo: Todo) => {
          ListItem() { this.listRow(todo) }
        }, (todo: Todo) => JSON.stringify(todo))
      }.width('100%').layoutWeight(1)
    }
  }
  @Builder
  boardAction(label: () => string, activate: () => void, primary: boolean = false) {
    Button(label(), { type: ButtonType.Normal })
      .height(40).constraintSize({ minWidth: 44 }).padding({ left: 8, right: 8 }).borderRadius(10)
      .fontSize(13).fontColor(primary ? $r('app.color.collaboration_on_primary') : $r('app.color.collaboration_accent'))
      .backgroundColor(primary ? $r('app.color.collaboration_primary') : $r('app.color.panel'))
      .border({ width: 1, color: primary ? $r('app.color.collaboration_primary') : $r('app.color.line') })
      .enabled(!this.model.busy).onClick(activate)
  }
  @Builder
  detail(todo: Todo) {
    // Builder arguments are passed by value. Render the latest snapshot for this identity.
    ForEach(this.model.todos.filter((current: Todo) => current.id === todo.id), (current: Todo) => {
      this.detailContent(current)
    }, (current: Todo) => JSON.stringify(current))
  }
  @Builder
  detailContent(todo: Todo) {
    Row() {
      this.action('‹ 面板', () => { this.model.back() })
      Blank()
      this.action('成员 · ' + todo.members.length, () => { this.model.navigate('members') })
    }.width('100%')
    this.heading(todo.title)
    if (todo.archivedByMe) {
      Row({ space: 8 }) {
        Text('已归档').fontSize(14).fontWeight(FontWeight.Medium).fontColor($r('app.color.collaboration_accent'))
        this.action('取消归档', () => { this.model.archive(todo) })
      }.width('100%').padding(8).borderRadius(10).backgroundColor($r('app.color.collaboration_tint'))
      .justifyContent(FlexAlign.SpaceBetween)
    }
    this.small(creationTime(todo.createdAt))
    this.small(todo.items.length ? '已完成 ' + this.model.progress(todo) : '暂无事项')
    if (todo.lock) {
      this.notice(todo.lock.mine ? '你正在编辑 · 此 Todo 已锁定' : todo.lock.name + '正在编辑 · 此 Todo 当前只读')
    }
    if (todo.titleVersion !== undefined) {
      Row({ space: 8 }) {
        this.action('编辑标题', () => { this.model.editTitle() }, false, () => this.model.online)
        if (this.model.owner(todo)) {
          this.action('删除 Todo', () => { this.confirmDelete(todo) }, false,
            () => this.model.online && !this.model.blocked(todo))
        }
      }
    }
    if (this.model.draft) {
      this.action('继续本机草稿', () => { this.model.resume() })
    }
    ForEach(this.model.orderedItems(todo), (record: Item) => {
      Row({ space: 8 }) {
        this.check(todo, record, false)
        Column({ space: 4 }) {
          Text(record.text.split('\n')[0]).fontSize(17).fontWeight(FontWeight.Medium)
            .fontColor(record.done ? $r('app.color.secondary_ink') : $r('app.color.ink'))
            .decoration({ type: record.done ? TextDecorationType.LineThrough : TextDecorationType.None })
          if (record.text.includes('\n')) { this.small(record.text.split('\n')[1]) }
          this.small(creationTime(record.createdAt))
        }.layoutWeight(1).alignItems(HorizontalAlign.Start).onClick(() => { this.model.start(record) })
        Text(this.model.blocked(todo) ? '只读' : '›').fontSize(14).fontColor($r('app.color.secondary_ink'))
          .onClick(() => { this.model.start(record) })
        if (this.model.canDelete(record.creatorId)) {
          this.action('删除', () => { this.confirmDelete(todo, record) }, false,
            () => this.model.online && !this.model.blocked(todo))
        }
      }.width('100%').constraintSize({ minHeight: 48 })
      Divider().color($r('app.color.line'))
    }, (record: Item) => JSON.stringify(record) + JSON.stringify(todo.lock))
    this.action(this.model.blocked(todo) ? '＋ 写一条草稿' : '＋ 添加事项', () => { this.model.start() }, true)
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
      this.action('取消', () => { this.model.leaveDraft(true) })
      Blank()
      Text(this.model.editingTitle() ? '编辑标题' : (this.model.draft?.itemId ? '编辑事项' : '添加事项'))
        .fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
      Blank()
      this.action('完成', () => { this.model.save() }, true, () => !!this.model.editingText.trim() && !this.model.conflict)
    }.width('100%')
    this.small((this.model.current()?.title ?? '') + (this.model.draft?.lease ? '  ·  已锁定 Todo' : '  ·  本机草稿'))
    if (this.model.conflict) {
      this.notice('最新内容\n' + this.model.conflict)
      this.action('确认保存合并后的草稿', () => { this.model.confirmMerge() }, true, () => !!this.model.editingText.trim())
    }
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
    this.backbar('协作成员')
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
        if (user.id === this.model.creator(todo).id) { this.small('创建者') }
        else if (this.model.owner(todo)) {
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
    if (this.model.owner(todo)) {
      if (todo.members.length >= 50) {
        this.small('成员已满')
      }
      this.action('选择协作人', () => { this.peopleQuery = ''; this.model.choosePeople(true) },
        false, () => todo.members.length < 50)
      this.action('生成邀请码', () => { this.model.invite() }, true, () => todo.members.length < 50)
      if (this.model.code) {
        Column() {
          QRCode(inviteQrPayload(this.model.code)).width(168).height(168)
            .color(Color.Black).backgroundColor(Color.White).accessibilityText('协作邀请二维码')
        }.padding(28).backgroundColor(Color.White)
        this.small('让对方在面板点「加入协作」扫码，或长按复制下方邀请码。邀请 24 小时内有效。')
        Text(this.model.code).fontSize(22).fontColor($r('app.color.accent')).copyOption(CopyOptions.LocalDevice)
      }
    }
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
          if (status === 'pending' || this.model.owner(todo)) {
            this.action(status === 'pending' ? '撤回邀请' : '再次邀请', () => {
              this.model.manageInvitation(entry, status !== 'pending')
            }, false, () => status === 'pending' || todo.members.length < 50)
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
          this.small(this.model.memberName(invitation.inviter) + ' · ' + creationTime(invitation.createdAt))
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        this.small('›')
      }.width('100%').padding(12).backgroundColor($r('app.color.panel')).borderRadius(12)
      .onClick(() => { this.model.openInvitation(invitation) })
    }, (invitation: IncomingInvitation) => JSON.stringify(invitation))
  }

  @Builder
  invitation() {
    this.backbar('邀请详情')
    if (this.model.currentInvitation()) {
      this.heading(this.model.currentInvitation()!.todo.title)
      this.small('邀请人 ' + this.model.memberName(this.model.currentInvitation()!.inviter))
      Row({ space: 8 }) {
        this.action('拒绝', () => { this.model.respond(false) })
        this.action('接受', () => { this.model.respond(true) }, true)
      }
    } else {
      this.small('邀请已失效')
    }
  }

  @Builder
  choosePeople() {
    this.backbar('选择协作人')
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
    }, (user: RecentCollaborator) => JSON.stringify(user))
    if (this.model.page === 'choose-people') {
      this.action(() => '完成 · ' + this.model.invitees.length + ' 人', () => { this.model.navigate('create') }, true)
    }
  }

  @Builder
  memberProfile() {
    this.backbar('成员资料')
    if (this.model.memberProfile) {
      this.heading(this.model.memberProfile.name)
      this.avatar(() => this.model.memberProfile?.avatar ?? null, '成员头像')
      this.small('性别 · ' + this.genderLabel(this.model.memberProfile.gender))
    } else if (this.model.memberProfileError) {
      this.notice(this.model.memberProfileError)
    } else {
      this.small('正在读取成员资料')
    }
    this.action('刷新资料', () => { this.model.loadMemberProfile() }, false, () => !this.model.memberProfileLoading)
  }

  @Builder
  invitationInboxEntry() {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 8 }) {
        Text('协作邀请').layoutWeight(1).fontSize(14).fontColor($r('app.color.collaboration_accent'))
        if (this.model.incoming.length > 0) {
          Text(this.model.incoming.length.toString()).fontSize(13).fontColor($r('app.color.collaboration_accent'))
        }
      }.width('100%')
    }.width('100%').height(44).padding({ left: 12, right: 12 })
    .backgroundColor($r('app.color.panel')).border({ width: 1, color: $r('app.color.line'), radius: 10 })
    .enabled(!this.model.busy).onClick(() => { this.model.navigate('invitations') })
  }

  @Builder
  pageContent() {
    Column({ space: 12 }) {
        if (this.model.page !== 'auth' && !this.model.online) { this.notice('正在连接服务 · 当前显示上次同步内容') }
        if (this.model.error) { this.notice(this.model.error) }
        if (this.model.notice) { this.notice(this.model.notice) }
        if (this.model.page === 'auth') { this.auth() }
        else if (this.model.page === 'board') { this.board() }
        else if (this.model.page === 'detail' && this.model.current()) {
          // Rebuild the detail builder when its by-value snapshot changes.
          ForEach([this.model.current()!], (todo: Todo) => { this.detail(todo) },
            (todo: Todo) => JSON.stringify(todo))
        }
        else if (this.model.page === 'editor') { this.edit() }
        else if (this.model.page === 'read' && this.model.current()) { this.read(this.model.current()!) }
        else if (this.model.page === 'members' && this.model.current()) {
          ForEach([this.model.current()!], (todo: Todo) => { this.members(todo) },
            (todo: Todo) => JSON.stringify(todo))
        }
        else if (this.model.page === 'member-profile') { this.memberProfile() }
        else if (this.model.page === 'more') {
          this.backbar('更多')
          this.invitationInboxEntry()
          this.action('加入协作', () => { this.input = ''; this.model.navigate('join') })
          this.action('账号', () => { this.model.openAccount() })
        }
        else if (this.model.page === 'invitations') { this.inbox() }
        else if (this.model.page === 'invitation') { this.invitation() }
        else if (this.model.page === 'choose-people' || this.model.page === 'member-pick') { this.choosePeople() }
        else if (this.model.page === 'account') {
          this.backbar('账号')
          this.avatar(() => this.model.profile?.avatar ?? null)
          this.heading(this.model.username)
          if (this.model.profile) {
            this.small('性别 · ' + this.genderLabel(this.model.profile.gender))
            this.action('编辑个人资料', () => {
              this.avatarRequest++
              this.choosingAvatar = false
              this.model.editProfile()
            }, true)
          } else if (!this.model.busy) {
            this.action('重试读取资料', () => { this.model.loadProfile() })
          }
          this.small(this.model.endpoint)
          this.action('退出登录', () => { this.model.logout() })
        } else if (this.model.page === 'profile') {
          this.profileEditor()
        } else if (this.model.page === 'create' || this.model.page === 'join') {
          this.backbar(this.model.page === 'join' ? '加入协作' : '新建 Todo')
          if (this.model.page === 'join') {
            this.action('扫描邀请二维码', () => { this.scanInvitation() }, false, () => !this.scanning)
          }
          TextInput({ text: this.input, placeholder: this.model.page === 'join' ? '邀请码' : 'Todo 标题' })
            .defaultFocus(this.model.page === 'create').onChange((v: string) => { this.input = v })
          if (this.model.page === 'create') {
            this.small('协作人')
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
            this.action('选择协作人', () => { this.peopleQuery = ''; this.model.choosePeople() })
          }
          this.action(this.model.page === 'join' ? '确认加入' : '创建', () => {
            this.model.createOrJoin(this.input, this.model.page === 'join')
          }, true, () => !!this.input.trim() && !this.scanning)
        }
    }.width('100%').height(this.model.page === 'board' ? '100%' : undefined)
      .padding(16).alignItems(HorizontalAlign.Start).backgroundColor($r('app.color.paper'))
  }

  build() {
    if (this.model.page === 'board') {
      this.pageContent()
    } else {
      Scroll() { this.pageContent() }
        .width('100%').height('100%').align(Alignment.Top).backgroundColor($r('app.color.paper'))
    }
  }
}
