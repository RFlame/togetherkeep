import { BusinessError } from '@kit.BasicServicesKit'
import { i18n, intl } from '@kit.LocalizationKit'
import { scanBarcode, scanCore } from '@kit.ScanKit'
import { photoAccessHelper } from '@kit.MediaLibraryKit'
import { fileIo as fs } from '@kit.CoreFileKit'
import { util } from '@kit.ArkTS'
import { inviteQrPayload, parseInviteQr } from '../domain/InviteQRCode'
import { Gender, Item, Todo, User } from '../domain/TodoRepository'
import { TodoListModel } from './TodoListModel'

const WATERFALL_GAP = 10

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
  @Local scanning: boolean = false
  @Local choosingAvatar: boolean = false

  aboutToAppear(): void { this.address = this.model.endpoint }

  private async chooseAvatar(): Promise<void> {
    if (this.choosingAvatar || this.model.busy) return
    this.choosingAvatar = true
    this.model.error = ''
    try {
      const picker = new photoAccessHelper.PhotoViewPicker()
      const result = await picker.select({
        MIMEType: photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE, maxSelectNumber: 1
      })
      if (this.model.page !== 'profile' || !result.photoUris.length) return
      const file = fs.openSync(result.photoUris[0], fs.OpenMode.READ_ONLY)
      try {
        const maxSize = 256 * 1024
        const data = new ArrayBuffer(maxSize + 1)
        let size = 0
        while (size <= maxSize) {
          const chunk = new ArrayBuffer(data.byteLength - size)
          const read = fs.readSync(file.fd, chunk)
          if (read === 0) break
          new Uint8Array(data, size, read).set(new Uint8Array(chunk, 0, read))
          size += read
        }
        if (size > maxSize) throw new Error('头像大小不能超过 256 KiB')
        const bytes = new Uint8Array(data, 0, size)
        const png = size >= 8 && bytes[0] === 137 && bytes[1] === 80 && bytes[2] === 78 && bytes[3] === 71 &&
          bytes[4] === 13 && bytes[5] === 10 && bytes[6] === 26 && bytes[7] === 10
        const jpeg = size >= 3 && bytes[0] === 255 && bytes[1] === 216 && bytes[2] === 255
        if (!png && !jpeg) throw new Error('请选择 JPEG 或 PNG 图片')
        this.model.profileAvatar = 'data:image/' + (png ? 'png' : 'jpeg') + ';base64,' +
          new util.Base64Helper().encodeToStringSync(bytes)
      } finally {
        fs.closeSync(file)
      }
    } catch (error) {
      if (this.model.page === 'profile') this.model.error = (error as Error).message || '无法读取所选图片'
    } finally {
      this.choosingAvatar = false
    }
  }

  private genderLabel(gender: Gender): string {
    if (gender === 'male') return '男'
    if (gender === 'female') return '女'
    if (gender === 'other') return '其他'
    return '未设置'
  }

  @Builder
  avatar(value: string | null, label: string = '本人头像') {
    if (value) {
      Image(value).width(72).height(72).borderRadius(36).objectFit(ImageFit.Cover).accessibilityText(label)
    } else {
      Text('暂无头像').width(72).height(72).borderRadius(36).backgroundColor($r('app.color.tint'))
        .fontSize(13).fontColor($r('app.color.secondary_ink')).textAlign(TextAlign.Center)
    }
  }

  @Builder
  profileEditor() {
    this.backbar('编辑个人资料')
    Row({ space: 8 }) {
      this.avatar(this.model.profileAvatar)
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
  card(todo: Todo) {
    Column({ space: 3 }) {
      Column({ space: 4 }) {
        Row() {
          Text(todo.members.length > 1 ? '协作' : '个人').fontSize(12).fontColor($r('app.color.accent'))
          Blank()
          this.small(this.model.progress(todo) + ' ›')
        }.width('100%')
        Text(todo.title).fontSize(18).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.model.blocked(todo)) {
          this.small(todo.lock!.name + '正在编辑 · 只读')
        }
        if (this.model.collaborators(todo)) {
          this.small('协作人 · ' + this.model.collaborators(todo))
        }
        this.small(creationTime(todo.createdAt))
      }.width('100%').alignItems(HorizontalAlign.Start).padding({ bottom: 6 })
      .onClick(() => { this.model.open(todo.id) })
      ForEach(todo.items.slice(0,3), (record: Item) => {
        Divider().color($r('app.color.line'))
        this.check(todo, record, true)
      }, (record: Item) => JSON.stringify(record) + JSON.stringify(todo.lock))
      if (todo.items.length > 3) {
        Text('查看全部 ' + todo.items.length + ' 项 ›').fontSize(13).fontColor($r('app.color.accent'))
          .height(40).onClick(() => { this.model.open(todo.id) })
      }
    }.width(this.waterfallItemWidth || '100%').padding(12).alignItems(HorizontalAlign.Start)
    .backgroundColor($r('app.color.panel')).borderRadius(15).border({ width: 1, color: $r('app.color.line') })
  }
  @Builder
  listRow(todo: Todo) {
    Row({ space: 12 }) {
      Column({ space: 4 }) {
        Text(todo.title).fontSize(18).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
        this.small(todo.members.length > 1 ? '协作 · ' + todo.members.length + ' 人' : '仅自己')
        this.small(creationTime(todo.createdAt))
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      this.small(this.model.progress(todo) + ' ›')
    }.padding(14).width('100%').backgroundColor($r('app.color.panel')).borderRadius(12)
    .onClick(() => { this.model.open(todo.id) })
  }

  @Builder
  board() {
    Row({ space: 6 }) {
      ForEach(['全部', '个人', '协作'], (tab: string) => {
        Button(tab).height(38).fontSize(14).fontColor($r('app.color.ink'))
          .backgroundColor(this.model.filter === tab ? $r('app.color.action') : $r('app.color.tint'))
          .onClick(() => { this.model.filter = tab })
      })
      Blank()
      this.action(this.model.cards ? '列表视图' : '卡片视图', () => { this.model.selectMode(!this.model.cards) })
    }.width('100%')
    if (!this.model.rows().length) {
      this.small('暂无 Todo')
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
    Row({ space: 8 }) {
      this.action('加入协作', () => { this.input = ''; this.model.navigate('join') })
      this.action('账号', () => { this.model.openAccount() })
      Blank()
      this.action('＋ 新建', () => { this.input = ''; this.model.navigate('create') }, true)
    }.width('100%')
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
      this.action(todo.members.length > 1 ? '成员' : '邀请协作', () => { this.model.navigate('members') })
    }.width('100%')
    this.heading(todo.title)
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
    ForEach(todo.items, (record: Item) => {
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
      message: item ? item.text.split('\n')[0] : '此 Todo、其中的事项和协作邀请将一并删除。',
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
    ForEach(todo.members, (user: User) => {
      Row() {
        if (this.model.isSelf(user)) {
          Text(this.model.memberName(user)).fontSize(16).fontColor($r('app.color.ink'))
        } else {
          this.action(this.model.memberName(user), () => { this.model.openMemberProfile(user) })
        }
        Blank()
        if (user.id === todo.ownerId) { this.small('创建者') }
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
    if (this.model.owner(todo)) {
      this.action('生成邀请码', () => { this.model.invite() }, true)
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

  @Builder
  memberProfile() {
    this.backbar('成员资料')
    if (this.model.memberProfile) {
      this.heading(this.model.memberProfile.name)
      this.avatar(this.model.memberProfile.avatar ?? null, '成员头像')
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
        if (this.model.error) { this.notice(this.model.error) }
        if (this.model.page === 'auth') { this.auth() }
        else if (this.model.page === 'board') { this.board() }
        else if (this.model.page === 'detail' && this.model.current()) { this.detail(this.model.current()!) }
        else if (this.model.page === 'editor') { this.edit() }
        else if (this.model.page === 'read' && this.model.current()) { this.read(this.model.current()!) }
        else if (this.model.page === 'members' && this.model.current()) {
          ForEach([this.model.current()!], (todo: Todo) => { this.members(todo) },
            (todo: Todo) => JSON.stringify(todo))
        }
        else if (this.model.page === 'member-profile') { this.memberProfile() }
        else if (this.model.page === 'account') {
          this.backbar('账号')
          this.avatar(this.model.profile?.avatar ?? null)
          this.heading(this.model.username)
          if (this.model.profile) {
            this.small('性别 · ' + this.genderLabel(this.model.profile.gender))
            this.action('编辑个人资料', () => { this.model.editProfile() }, true)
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
