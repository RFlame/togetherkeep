import { util } from '@kit.ArkTS'
import { CheckRecord, Acquired, Created, Draft, Invitation, Item, Payload, ServiceError, TITLE_DRAFT_KEY, Todo, TodoRepository, User } from '../domain/TodoRepository'
import { Gender, Profile, ProfileUpdate } from '../domain/TodoRepository'
import { CreatedWithInvitations, DirectedInvitation, IncomingInvitation, InvitePreview, RecentCollaborator } from '../domain/TodoRepository'

interface TodoCreation { title: string; requestId: string; recipients: string }

// Cards preview at most this many items; 「查看全部」 appears beyond it.
export const PREVIEW_LIMIT: number = 3

interface History {
  request: number
  itemId: string
  count: number
  rows: CheckRecord[]
  loading: boolean
  failed: boolean
}

export function actionLabel(record: CheckRecord): string {
  return record.action === 'check' ? '勾选' : record.action === 'uncheck' ? '取消勾选' : '操作'
}

export function recordTime(at: number, now: Date = new Date()): string {
  const date = new Date(at)
  const clock = String(date.getHours()).padStart(2, '0') + ':' + String(date.getMinutes()).padStart(2, '0')
  const day = String(date.getMonth() + 1).padStart(2, '0') + '-' + String(date.getDate()).padStart(2, '0')
  if (date.getFullYear() !== now.getFullYear()) return date.getFullYear() + '-' + day + ' ' + clock
  return (date.getMonth() === now.getMonth() && date.getDate() === now.getDate() ? '今天' : day) + ' ' + clock
}

@ObservedV2
export class TodoListModel {
  @Trace page: string = 'auth'
  @Trace todos: Todo[] = []
  @Trace selected: string = ''
  @Trace filter: string = '全部'
  @Trace cards: boolean = true
  @Trace endpoint: string = ''
  @Trace username: string = ''
  @Trace profile: Profile | undefined = undefined
  @Trace profileName: string = ''
  @Trace profileAvatar: string | null = null
  @Trace profileGender: Gender = null
  @Trace memberProfile: Profile | undefined = undefined
  @Trace memberProfileError: string = ''
  @Trace memberProfileLoading: boolean = false
  @Trace online: boolean = false
  @Trace busy: boolean = false
  @Trace error: string = ''
  @Trace notice: string = ''
  @Trace recent: RecentCollaborator[] = []
  @Trace invitees: User[] = []
  @Trace incoming: IncomingInvitation[] = []
  @Trace private histories: History[] = []
  private historySequence: number = 0
  @Trace draft: Draft | undefined = undefined
  @Trace editingText: string = ''
  @Trace conflict: string = ''
  @Trace readId: string = ''
  @Trace code: string = ''
  /** 「用邀请码加入」输入框的内容；扫码只回填，不提交。 */
  @Trace joinCode: string = ''
  /** `POST /invites/preview` 的回执，只在「确认邀请」页有效。 */
  @Trace codePreview: InvitePreview | undefined = undefined
  @Trace toast: string = ''
  @Trace toastId: number = 0
  private previewedCode: string = ''
  /** 屏幕本地的整页浮层（early / wrong）抢先处理返回键的通道；未设置时 back() 行为不变。 */
  backHandler: (() => boolean) | null = null
  private readonly repo: TodoRepository
  private timer: number = -1
  private refreshing: boolean = false
  private reviewedVersion: number = 0
  private renewalAt: number = 0
  private revision: number = 0
  private cacheJSON: string = ''
  private pendingCreation: TodoCreation | undefined = undefined
  private memberId: string = ''
  private memberProfileRequest: number = 0
  private originalInvitees: User[] = []

  constructor(repository: TodoRepository) {
    this.repo = repository
    this.endpoint = repository.endpoint
    this.cards = repository.viewMode() !== 'list'
    if (repository.session) this.enterSession()
  }

  private enterSession(): void {
    this.username = this.repo.session!.user.name ?? ''
    this.todos = this.repo.loadCache()
    this.cacheJSON = JSON.stringify(this.todos)
    this.page = 'board'
    this.selected = ''
    this.online = false
    this.draft = undefined
    this.conflict = ''
  }
  history(item: Item): History | undefined {
    return this.histories.find((state: History) => state.itemId === item.id)
  }
  recordRows(item: Item): CheckRecord[] {
    const rows = this.history(item)?.rows
    return rows && rows.length ? rows : item.lastRecord ? [item.lastRecord] : []
  }
  historyLabel(item: Item): string {
    const state = this.history(item)
    if (!state) return '还有 ' + ((item.recordCount ?? 0) - 1) + ' 条 · 展开'
    return state.loading ? '加载中…' : state.failed ? '加载失败 · 重试' : '收起'
  }
  async toggleHistory(item: Item): Promise<void> {
    const state = this.history(item)
    if (state && !state.failed) {
      this.histories = this.histories.filter((entry: History) => entry.itemId !== item.id)
    } else if ((item.recordCount ?? 0) > 1) {
      await this.loadHistory(item)
    }
  }
  private async loadHistory(item: Item): Promise<void> {
    const attempt: History = { request: ++this.historySequence, itemId: item.id, count: item.recordCount ?? 0, loading: true, failed: false, rows: [] }
    this.histories = this.histories.filter((entry: History) => entry.itemId !== item.id).concat([attempt])
    let rows: CheckRecord[] = []
    let failed = false
    try {
      rows = (await this.repo.getRecords(this.selected, item.id)).slice().reverse()
    } catch (e) {
      if (this.history(item)?.request !== attempt.request) return
      if ((e as ServiceError).status === 401) { this.report(e as Error); return }
      failed = true
    }
    if (this.history(item)?.request !== attempt.request) return
    const result: History = { request: attempt.request, itemId: item.id, count: attempt.count, rows: rows, loading: false, failed: failed }
    this.histories = this.histories.map((entry: History) => entry.request === attempt.request ? result : entry)
  }
  private syncHistory(previous?: Todo): void {
    if (!this.histories.length) return
    const current = this.current()
    if (!current) { this.histories = []; return }
    const membersChanged = JSON.stringify(previous?.members) !== JSON.stringify(current.members)
    this.histories = this.histories.filter((state: History) =>
      current.items.some((item: Item) => item.id === state.itemId && (item.recordCount ?? 0) > 1))
    this.histories.forEach((state: History) => {
      const item = current.items.find((row: Item) => row.id === state.itemId)
      const before = previous?.items.find((row: Item) => row.id === state.itemId)
      if (item && (membersChanged || state.count !== item.recordCount ||
        JSON.stringify(before?.lastRecord) !== JSON.stringify(item.lastRecord))) this.loadHistory(item)
    })
  }
  private path(id: string, action: string): string { return '/todos/' + encodeURIComponent(id) + '/' + action }
  current(): Todo | undefined { return this.todos.find((t: Todo) => t.id === this.selected) }
  isSelf(user: User): boolean { return user.id === this.repo.session?.user.id }
  blocked(t: Todo): boolean { return t.lock !== null && !t.lock.mine }
  rows(): Todo[] {
    const visible = this.todos.filter((t: Todo) => this.filter === '归档' ? t.archivedByMe === true :
      !t.archivedByMe && (this.filter === '全部' || this.category(t) === this.filter))
    return completedLast(visible, (t: Todo) => t.items.length > 0 && t.items.every((i: Item) => i.done))
  }
  orderedItems(todo: Todo): Item[] { return completedLast(todo.items, (item: Item) => item.done) }
  previewItems(todo: Todo): Item[] { return this.orderedItems(todo).slice(0, PREVIEW_LIMIT) }
  progress(t: Todo): string { return t.items.length ? t.items.filter((i: Item) => i.done).length + '/' + t.items.length : '暂无事项' }
  canDelete(creator?: string | null): boolean { return !!creator && creator === this.repo.session?.user.id }
  memberName(user: User): string { return user.name?.trim() || '未命名成员' }
  /** 清单是否处于单独共享范围；服务端给了 `scopeKind` 就以它为准，否则按成员数回落。 */
  shared(todo: Todo): boolean { return todo.scopeKind ? todo.scopeKind === 'standalone' : todo.members.length > 1 }
  private category(todo: Todo): string { return this.shared(todo) ? '协作' : '个人' }
  find(id: string): Todo | undefined { return this.todos.find((t: Todo) => t.id === id) }
  /** 清单创建者的账号 id；`ownerId` 缺失或为空时回落到契约里的 `creator`。 */
  creatorId(todo: Todo): string | undefined {
    if (todo.ownerId) return todo.ownerId
    return todo.creator?.id
  }
  /** 创建者成员；两者都缺失时没有头像与名字。 */
  ownerMember(todo: Todo): User | undefined {
    return todo.creator ?? todo.members.find((user: User) => user.id === todo.ownerId)
  }
  /** 清单是否由当前登录账号创建；创建者缺失时按他人处理。 */
  isMine(todo: Todo): boolean {
    const account = this.repo.session?.user.id
    const creator = this.creatorId(todo)
    return !!account && !!creator && creator === account
  }
  /** 创建者行显示的名字：本人显示「我」，创建者缺失时显示「创建者」。 */
  creatorName(todo: Todo): string {
    if (this.isMine(todo)) return '我'
    const owner = this.ownerMember(todo)
    return owner ? this.memberName(owner) : '创建者'
  }
  avatarFile(user: User): Promise<string> {
    return this.repo.avatarFile ? this.repo.avatarFile(user) : Promise.resolve('')
  }
  /** 协作者：除清单创建者以外的成员；与 iOS 一致按 `ownerId` 判定，缺失时用契约里的 `creator`。 */
  collaborators(todo: Todo): User[] {
    return todo.members.filter((member: User) => member.id !== (todo.ownerId ?? todo.creator?.id))
  }
  collaboratorLabel(todo: Todo): string {
    return '协作成员：' + this.collaborators(todo).map((member: User) => this.memberName(member)).join('、') +
      '，共 ' + todo.members.length + ' 人'
  }
  beginCreation(): void {
    if (this.busy) return
    this.invitees = []
    this.pendingCreation = undefined
    this.navigate('create')
  }
  visibleRecent(query: string): RecentCollaborator[] {
    const search = query.trim().toLowerCase()
    const matches = this.recent.filter((user: RecentCollaborator) => this.memberName(user).toLowerCase().includes(search))
    return search ? matches : matches.slice(0, 20)
  }
  async choosePeople(): Promise<void> {
    if (this.busy) return
    this.originalInvitees = this.invitees.slice()
    this.navigate('choose-people')
    this.recent = []
    await this.run(async () => {
      if (!this.repo.getRecentCollaborators) return
      try { this.recent = this.sortedRecent(await this.repo.getRecentCollaborators()) }
      catch (e) { throw this.collaborationError(e as Error) }
    })
  }
  /** 最近协作人：按最近协作时间倒序，去掉自己与重复账号，最多 20 人。 */
  private sortedRecent(result: RecentCollaborator[]): RecentCollaborator[] {
    const seen = new Set<string>()
    return result.slice().sort((first: RecentCollaborator, second: RecentCollaborator) =>
      (second.lastCollaboratedAt ?? 0) - (first.lastCollaboratedAt ?? 0)).filter((user: RecentCollaborator) => {
      if (this.isSelf(user) || seen.has(user.id)) return false
      seen.add(user.id)
      return true
    }).slice(0, 20)
  }
  /** 成员页「定向邀请」的快捷填入：静默读取最近协作人，失败或已离开成员页时不做任何提示。 */
  private async loadRecent(): Promise<void> {
    if (!this.repo.getRecentCollaborators || !this.repo.session) return
    const selected = this.selected
    try {
      const result = await this.repo.getRecentCollaborators()
      if (!this.repo.session || this.page !== 'members' || this.selected !== selected) return
      this.recent = this.sortedRecent(result)
    } catch (_) { /* 快捷填入只是辅助，读取失败时保持为空 */ }
  }
  picked(user: User): boolean { return this.invitees.some((selected: User) => selected.id === user.id) }
  toggleInvitee(user: User): void {
    if (this.busy) return
    if (this.picked(user)) this.invitees = this.invitees.filter((selected: User) => selected.id !== user.id)
    else this.invitees = this.invitees.concat(user)
  }
  async respond(invitation: IncomingInvitation, accept: boolean): Promise<void> {
    await this.run(async () => {
      if (!this.repo.respondToInvitation || invitation.expiresAt <= Date.now()) {
        throw new Error('操作失败，请重试')
      }
      try { await this.repo.respondToInvitation(invitation.id, accept) }
      catch (e) { throw this.collaborationError(e as Error) }
      this.incoming = this.incoming.filter((entry: IncomingInvitation) => entry.id !== invitation.id)
      this.page = accept ? 'board' : 'invitations'
      if (accept) this.filter = '协作'
      await this.refresh()
      // 设计稿 decline-invite：回到「协作邀请」页并提示「已拒绝邀请」。
      if (!accept) this.showToast('已拒绝邀请')
      if (accept && this.todos.some((todo: Todo) => todo.id === invitation.todo.id)) {
        this.selected = invitation.todo.id
        this.draft = this.repo.draft(this.selected)
        this.page = 'detail'
      }
    })
  }
  async manageInvitation(invitation: DirectedInvitation, resend: boolean): Promise<void> {
    await this.run(async () => {
      const todo = this.current()
      if (!todo || (resend && !this.canDelete(todo.ownerId))) return
      if (resend && todo.members.length >= 50) throw new Error('成员已满')
      if (!this.repo.manageInvitation) throw new Error('操作失败，请重试')
      try { await this.repo.manageInvitation(this.selected, invitation, resend) }
      catch (e) { throw this.collaborationError(e as Error) }
      await this.refresh()
    })
  }
  async sendInvitation(user: User | string): Promise<void> {
    await this.run(async () => {
      const todo = this.current()
      if (!todo || !this.canDelete(todo.ownerId)) return
      if (todo.members.length >= 50) throw new Error('成员已满')
      if (!this.repo.sendInvitation) throw new Error('操作失败，请重试')
      try { await this.repo.sendInvitation(todo.id, typeof user === 'string' ? user.trim() : user.id, typeof user === 'string') }
      catch (e) { throw this.collaborationError(e as Error) }
      this.page = 'members'
      this.notice = '已发送 1 个邀请，对方确认后加入'
      await this.refresh()
    })
  }
  private collaborationError(e: Error): Error {
    if (e instanceof ServiceError) {
      if (e.status === 401) return e
      const message = e.code === 'members_full' ? '成员已满' :
        (e.code === 'invalid_invitee' ? '部分协作人不可用' : '操作失败，请重试')
      return new ServiceError(e.status, message, e.code)
    }
    return new Error('操作失败，请重试')
  }
  openMembers(todo: Todo): void {
    if (this.busy) return
    this.open(todo.id)
    this.navigate('members')
    this.loadRecent()
  }
  async archive(todo: Todo): Promise<void> {
    await this.run(async () => {
      const origin = this.filter
      let archived = false
      try {
        if (!this.repo.setArchived) throw new Error()
        archived = (await this.repo.setArchived(todo.id, !todo.archivedByMe)).archivedByMe === true
      } catch (e) { throw this.collaborationError(e as Error) }
      // The service already holds the new state, so a list that is gone locally
      // must not skip the origin, the filter restore, the notice or the refresh.
      this.todos = this.todos.map((current: Todo) => current.id === todo.id ?
        this.copyTodo(current, current.items, archived, archived ? Date.now() : null) : current)
      this.cacheJSON = ''
      if (archived) {
        try { this.repo.setArchiveOrigin?.(todo.id, origin) } catch (_) {}
      } else {
        // Unarchive from a card/list long-press or the detail page must leave the archive tab.
        let previous = ''
        try { previous = this.repo.archiveOrigin?.(todo.id) ?? '' } catch (_) {}
        const current = this.find(todo.id)
        const known = previous === '全部' || previous === '个人' || previous === '协作'
        // Never treat 归档 itself (or an unknown/empty origin) as a destination tab.
        this.filter = known && current && (previous === '全部' || previous === this.category(current)) ? previous : '全部'
        try { this.repo.setArchiveOrigin?.(todo.id, '') } catch (_) {}
        if (this.selected === todo.id) {
          this.histories = []
          this.selected = ''
          this.draft = undefined
          this.page = 'board'
        }
      }
      this.notice = archived ? '已归档' : '已取消归档'
      await this.refresh()
    })
  }
  private copyTodo(todo: Todo, items: Item[], archived?: boolean, archivedAt?: number | null): Todo {
    return {
      id: todo.id, title: todo.title, ownerId: todo.ownerId, creator: todo.creator, members: todo.members,
      items: items, lock: todo.lock, createdAt: todo.createdAt, titleVersion: todo.titleVersion, invites: todo.invites,
      scopeKind: todo.scopeKind,
      archivedByMe: archived ?? todo.archivedByMe,
      archivedAt: archivedAt === undefined ? todo.archivedAt : archivedAt
    }
  }
  editingTitle(): boolean { return this.draft?.itemId === TITLE_DRAFT_KEY }
  selectMode(cards: boolean): void {
    this.cards = cards
    try { this.repo.setViewMode(cards ? 'cards' : 'list') } catch (e) { this.report(e as Error) }
  }
  navigate(page: string): void {
    if (this.busy) return
    if (this.page === 'member-profile') this.leaveMemberProfile()
    if (page === 'board') this.histories = []
    if (page !== 'code-preview') this.clearPreview()
    this.page = page
    this.error = ''
    this.code = ''
    this.notice = ''
  }
  private clearPreview(): void {
    this.codePreview = undefined
    this.previewedCode = ''
  }
  /** 与 Android / iOS 的输入框一致：去掉所有空白并转大写（服务端只转大写）。 */
  private normalizeCode(input: string): string { return input.replace(/\s/g, '').toUpperCase() }
  /** 输入框每次变化：写入规范化后的邀请码，并清除上一次的错误提示。 */
  editJoinCode(input: string): void {
    const code = this.normalizeCode(input)
    // 先写原始值再写规范化值：只多敲了空格时规范化结果与上次相同，状态不变化，
    // 输入框就不会被重设；先写原始值保证它一定按规范化后的文本重绘。
    this.joinCode = input
    this.joinCode = code
    this.error = ''
  }
  private showToast(message: string): void {
    this.toast = message
    this.toastId++
  }
  /** 从面板或收件箱进入加入页：清空上一次的邀请码与提示。 */
  openJoin(): void {
    if (this.busy) return
    this.joinCode = ''
    this.clearPreview()
    this.navigate('join')
  }
  /** 「查看邀请」：只读核对邀请码，成功后进入「确认邀请」页，不消耗邀请码。 */
  async previewInvite(): Promise<void> {
    if (this.page !== 'join' || this.busy) return
    const code = this.normalizeCode(this.joinCode)
    if (!code) return
    await this.run(async () => {
      if (!this.repo.previewInvite) throw new Error('当前服务尚不支持核对邀请码')
      let preview: InvitePreview
      try { preview = await this.repo.previewInvite(code) }
      catch (e) {
        this.clearPreview()
        throw e as Error
      }
      if (!this.repo.session) return
      this.codePreview = preview
      this.previewedCode = code
      this.page = 'code-preview'
    })
  }
  /** 「仅加入这张清单」：提交已核对的邀请码；失败回到加入页并显示服务端文案。 */
  async joinPreviewed(): Promise<void> {
    if (this.page !== 'code-preview' || !this.codePreview || this.busy) return
    const code = this.previewedCode
    await this.run(async () => {
      let result: Created
      try { result = await this.repo.post<Created>('/join', { code: code }) }
      catch (e) {
        this.clearPreview()
        this.page = 'join'
        throw e as Error
      }
      // 先刷新再清预览：刷新期间确认邀请页留在屏幕上（按钮禁用），不会出现空白页。
      await this.refresh()
      const todo = this.repo.session ? this.todos.find((t: Todo) => t.id === result.id) : undefined
      this.clearPreview()
      if (!this.repo.session) return
      this.filter = '全部'
      this.histories = []
      this.selected = todo ? todo.id : ''
      this.draft = todo ? this.repo.draft(todo.id) : undefined
      this.page = todo ? 'detail' : 'board'
      // 已加入但列表里还没出现（刷新失败）：回到面板并说明，而不是无声地停在面板上。
      if (!todo) this.notice = '已加入清单，正在同步最新内容'
    })
  }
  /** 「拒绝邀请」：不发请求，清掉预览数据，回到「协作邀请」页。 */
  declinePreview(): void {
    if (this.page !== 'code-preview' || this.busy) return
    this.clearPreview()
    this.joinCode = ''
    this.page = 'invitations'
    this.error = ''
    this.notice = ''
    this.showToast('已拒绝邀请')
  }
  /** 扫码识别成功：只回填邀请码，由本人点「查看邀请」核对后才可能加入。 */
  scanRecognized(code: string): void {
    if (this.page !== 'scan') return
    this.joinCode = code
    this.clearPreview()
    this.page = 'join'
    this.error = ''
    this.notice = ''
    this.showToast('已识别邀请码，请核对共享范围')
  }
  /** 相机不可用：回到加入页手动输入，保留具体原因（没有相机 / 未授权 / 启动失败）。 */
  scanUnavailable(message: string = '当前设备没有可用相机，请手动输入邀请码。'): void {
    if (this.page !== 'scan') return
    this.clearPreview()
    this.page = 'join'
    this.error = message
    this.notice = ''
  }
  open(id: string): void {
    if (this.busy) return
    if (this.page === 'member-profile') this.leaveMemberProfile()
    this.histories = []
    this.selected = id
    this.page = 'detail'
    this.error = ''
    this.notice = ''
    this.draft = undefined
    try { this.draft = this.repo.draft(id) } catch (e) { this.report(e as Error) }
  }
  foreground(value: boolean): void {
    if (this.timer >= 0) clearInterval(this.timer)
    this.timer = -1
    if (value) {
      this.timer = setInterval(() => this.tick(), 2000)
      this.tick()
    } else {
      if (this.page === 'scan') this.navigate('join')
      this.clearMemberProfile()
    }
  }
  private report(e: Error): void {
    if (e instanceof ServiceError) {
      this.error = e.message
      if (e.status === 401 && this.repo.session) {
        this.clearSession()
        this.error = '请重新登录'
      }
    } else {
      this.error = e.message || '连接失败，请检查服务地址和网络'
    }
  }
  private clearSession(): void {
    this.revision++
    this.pendingCreation = undefined
    this.clearPreview()
    this.joinCode = ''
    this.filter = '全部'
    this.notice = ''
    this.recent = []
    this.invitees = []
    this.incoming = []
    this.originalInvitees = []
    this.leaveMemberProfile()
    this.histories = []
    this.repo.forgetSession()
    this.profile = undefined
    this.clearProfileDraft()
    this.page = 'auth'
    this.todos = []
    this.draft = undefined
    this.selected = ''
    this.editingText = ''
    this.conflict = ''
    this.online = false
  }
  private async run(work: () => Promise<void>): Promise<void> {
    if (this.busy) return
    this.busy = true
    this.revision++
    this.error = ''
    this.notice = ''
    try { await work() } catch (e) { this.report(e as Error) } finally { this.busy = false }
  }
  private async refresh(): Promise<void> {
    if (!this.repo.session) return
    const revision = ++this.revision
    try {
      const snapshot = await this.repo.getState()
      if (revision !== this.revision) return
      this.online = true
      this.incoming = (snapshot.incomingInvitations ?? this.incoming).filter(
        (invitation: IncomingInvitation) => invitation.expiresAt > Date.now())
      const next = JSON.stringify(snapshot.todos)
      if (next !== this.cacheJSON) {
        const previous = this.current()
        this.todos = snapshot.todos
        this.syncHistory(previous)
        try {
          this.repo.storeCache(snapshot.todos)
          this.cacheJSON = next
        } catch (e) { this.report(e as Error) }
      }
      if (this.selected && !this.current()) {
        this.selected = ''
        this.draft = undefined
        this.editingText = ''
        this.conflict = ''
        if (this.page !== 'member-profile') {
          this.page = 'board'
          this.error = '此 Todo 已删除或无法访问'
        }
      }
      if (this.page === 'member-profile') {
        // A fresh snapshot can revoke access while a previously authorized reply is in flight.
        const shared = snapshot.todos.some((todo: Todo) =>
          todo.members.some((user: User) => user.id === this.memberId))
        if (!shared) {
          this.clearMemberProfile('资料不存在')
        } else if (this.timer >= 0 && !this.memberProfile && !this.memberProfileError && !this.memberProfileLoading) {
          this.loadMemberProfile()
        }
      }
    } catch (e) {
      if (revision !== this.revision) return
      this.online = false
      if (this.page === 'member-profile') this.clearMemberProfile('无法读取资料，请重试')
      if ((e as ServiceError).status === 401) this.report(e as Error)
    }
  }
  private async tick(): Promise<void> {
    if (this.busy || this.refreshing || !this.repo.session) return
    this.refreshing = true
    try {
      const d = this.draft
      if (this.page === 'editor' && d && d.lease && !d.pending && Date.now() >= this.renewalAt) {
        const revision = this.revision
        try {
          await this.repo.post<Object>(this.path(d.todoId, 'renew'), { lease: d.lease })
          this.renewalAt = Date.now() + 20000
        } catch (e) {
          if (this.revision === revision && (e as ServiceError).status === 401) throw e as Error
          if (this.revision === revision && this.draft === d && (e as ServiceError).status >= 400) {
            d.lease = ''
            this.repo.storeDraft(d)
            this.error = '编辑锁已失效。草稿已保留，保存时将重新核对版本。'
          }
        }
      }
      if (!this.busy) await this.refresh()
    } catch (e) { this.report(e as Error) } finally { this.refreshing = false }
  }
  async auth(register: boolean, name: string, password: string, endpoint: string): Promise<void> {
    await this.run(async () => {
      if (!name.trim() || !password) throw new Error('请输入用户名和密码')
      this.repo.setEndpoint(endpoint)
      await this.repo.authenticate(register, name.trim(), password)
      this.endpoint = this.repo.endpoint
      this.enterSession()
      await this.refresh()
    })
  }
  async logout(): Promise<void> {
    await this.run(async () => {
      try { await this.repo.post<Object>('/logout', {}) } finally { this.clearSession() }
    })
  }
  async openAccount(): Promise<void> {
    if (this.busy) return
    this.navigate('account')
    await this.loadProfile()
    if (this.page === 'account' && !this.error) this.editProfile()
  }
  async loadProfile(): Promise<void> {
    await this.run(async () => {
      this.applyProfile((await this.repo.getProfile()).user)
    })
  }
  async openMemberProfile(user: User): Promise<void> {
    if (this.busy || !this.repo.session || this.isSelf(user)) return
    this.navigate('member-profile')
    this.memberId = user.id
    await this.loadMemberProfile()
  }
  private clearMemberProfile(message: string = ''): void {
    this.memberProfileRequest++
    this.memberProfile = undefined
    this.memberProfileError = message
    this.memberProfileLoading = false
  }
  private leaveMemberProfile(): void {
    this.clearMemberProfile()
    this.memberId = ''
  }
  async loadMemberProfile(): Promise<void> {
    const session = this.repo.session
    const userId = this.memberId
    if (this.page !== 'member-profile' || !session || !userId || this.memberProfileLoading) return
    const request = ++this.memberProfileRequest
    this.memberProfileLoading = true
    this.memberProfileError = ''
    try {
      const result = await this.repo.getMemberProfile(userId)
      if (request !== this.memberProfileRequest || session !== this.repo.session) return
      if (result.user.id !== userId) throw new Error('资料与所选成员不匹配')
      this.memberProfile = result.user
    } catch (e) {
      if (request !== this.memberProfileRequest || session !== this.repo.session) return
      const error = e as Error
      this.clearMemberProfile(error.message || '无法读取资料，请重试')
      if ((e as ServiceError).status === 401) this.report(e as Error)
    } finally {
      if (request === this.memberProfileRequest) this.memberProfileLoading = false
    }
  }
  private applyProfile(profile: Profile): void {
    if (profile.id !== this.repo.session?.user.id) throw new Error('资料与当前账号不匹配')
    this.profile = profile
    this.username = profile.name
  }
  editProfile(): void {
    if (this.busy || !this.profile) return
    this.profileName = this.profile.name
    this.profileAvatar = this.profile.avatar ?? null
    this.profileGender = this.profile.gender ?? null
    this.navigate('profile')
  }
  private clearProfileDraft(): void {
    this.profileName = ''
    this.profileAvatar = null
    this.profileGender = null
  }
  cancelProfile(): void {
    if (this.busy) return
    this.clearProfileDraft()
    this.navigate('board')
  }
  async saveProfile(): Promise<void> {
    await this.run(async () => {
      const original = this.profile
      if (this.page !== 'profile' || !original) return
      const name = this.profileName.trim()
      if (!name) throw new Error('请输入姓名')
      const update: ProfileUpdate = {}
      if (name !== original.name) update.name = name
      if (this.profileAvatar !== (original.avatar ?? null)) update.avatar = this.profileAvatar
      if (this.profileGender !== (original.gender ?? null)) update.gender = this.profileGender
      if (Object.keys(update).length > 0) {
        this.applyProfile((await this.repo.updateProfile(update)).user)
        await this.refresh()
        if (!this.repo.session) return
      }
      this.clearProfileDraft()
        this.page = 'board'
    })
  }
  async create(input: string): Promise<void> {
    await this.run(async () => {
      const value = input.trim()
      if (!value) throw new Error('请输入 Todo 标题')
      const result = await this.createTodo(value)
      await this.refresh()
      if (!this.repo.session) return
      const todo = this.todos.find((t: Todo) => t.id === result.id)
      this.filter = '全部'
      this.histories = []
      this.selected = todo ? todo.id : ''
      this.draft = todo ? this.repo.draft(todo.id) : undefined
      this.page = todo ? 'detail' : 'board'
      if (this.page === 'board') this.selected = ''
    })
  }
  private async createTodo(title: string): Promise<Created> {
    const pending = this.pendingCreation
    const ids = this.invitees.map((user: User) => user.id).sort()
    const recipients = JSON.stringify(ids)
    const creation: TodoCreation = pending && pending.title === title && pending.recipients === recipients ?
      pending : { title: title, requestId: util.generateRandomUUID(), recipients: recipients }
    this.pendingCreation = creation
    let result: Created
    if (ids.length) {
      if (!this.repo.createWithInvitations) throw new Error('操作失败，请重试')
      let created: CreatedWithInvitations
      try { created = await this.repo.createWithInvitations(title, creation.requestId, ids) }
      catch (e) { throw this.collaborationError(e as Error) }
      this.notice = '已发送 ' + created.invites.length + ' 个邀请，对方确认后加入'
      result = created
    } else {
      result = await this.repo.post<Created>('/todos', { title: title, requestId: creation.requestId })
    }
    this.pendingCreation = undefined
    this.invitees = []
    return result
  }
  async invite(): Promise<void> {
    await this.run(async () => {
      this.code = (await this.repo.post<Invitation>(this.path(this.selected, 'invite'), {})).code
      // The first code classifies the list as standalone for good; sync now so
      // the members notice switches at once instead of on the next tick.
      await this.refresh()
    })
  }
  async removeMember(id: string): Promise<void> {
    await this.run(async () => {
      await this.repo.post<Object>(this.path(this.selected, 'remove-member'), { userId: id })
      // Losing my own membership ends my archive origin for that list.
      if (id === this.repo.session?.user.id) {
        try { this.repo.setArchiveOrigin?.(this.selected, '') } catch (_) {}
      }
      await this.refresh()
    })
  }
  async delete(todo: Todo, item?: Item): Promise<void> {
    if (!this.canDelete(item ? item.creatorId : todo.ownerId)) return
    await this.run(async () => {
      const action = item ? 'delete-item' : 'delete'
      const body: Payload = { requestId: action + ':' + todo.id + ':' + (item?.id ?? ''), itemId: item?.id }
      try { await this.repo.post<Object>(this.path(todo.id, action), body) }
      catch (e) {
        if (!item) throw this.collaborationError(e as Error)
        await this.refresh()
        throw e as Error
      }
      if (item) {
        this.histories = this.histories.filter((state: History) => state.itemId !== item.id)
        this.todos = this.todos.map((current: Todo) => {
          if (current.id !== todo.id) return current
          return this.copyTodo(current, current.items.filter((row: Item) => row.id !== item.id))
        })
      } else {
        this.histories = []
        this.todos = this.todos.filter((current: Todo) => current.id !== todo.id)
        try { this.repo.setArchiveOrigin?.(todo.id, '') } catch (_) {}
        this.selected = ''
        this.page = 'board'
      }
      this.repo.storeCache(this.todos)
      this.cacheJSON = JSON.stringify(this.todos)
      if (!item || this.draft?.itemId === item.id) {
        this.repo.discardDraft(todo.id)
        this.draft = undefined
      }
      if (!item) this.repo.discardDraft(todo.id, true)
      await this.refresh()
    })
  }
  async check(todo: Todo, item: Item): Promise<void> {
    if (this.blocked(todo)) return
    await this.run(async () => {
      const previous = this.todos
      const checked: Item = { id: item.id, text: item.text, version: item.version, done: !item.done,
        creatorId: item.creatorId, createdAt: item.createdAt, lastRecord: item.lastRecord, recordCount: item.recordCount }
      this.todos = previous.map((current: Todo) => current.id !== todo.id ? current :
        this.copyTodo(current, current.items.map((row: Item) => row.id === checked.id ? checked : row)))
      this.cacheJSON = ''
      try { await this.repo.post<Object>(this.path(todo.id,'check'), { itemId: item.id, done: checked.done }) }
      catch (error) { this.todos = previous; throw error as Error }
      finally { await this.refresh() }
    })
  }
  private applyAcquired(todo: Todo): void {
    this.todos = this.todos.map((current: Todo) => current.id === todo.id ? todo : current)
    this.cacheJSON = ''
    this.renewalAt = Date.now() + 20000
  }
  private writeDraft(d: Draft): void {
    this.repo.storeDraft(d)
    this.draft = d
  }
  private enterDraft(d: Draft): void {
    this.writeDraft(d)
    this.editingText = d.text
    this.conflict = ''
    this.page = 'editor'
  }
  async editTitle(): Promise<void> {
    await this.run(async () => {
      const todo = this.current()
      if (!todo) return
      const saved = this.repo.draft(todo.id, true)
      if (saved?.pending) {
        this.enterDraft(saved)
        return
      }
      const acquired = await this.acquire(todo.id, true)
      const version = acquired.todo.titleVersion!
      const draft: Draft = saved ?? { todoId: todo.id, itemId: TITLE_DRAFT_KEY, text: acquired.todo.title,
        version: version, lease: '', requestId: util.generateRandomUUID(), pending: false }
      draft.lease = acquired.lease
      try { this.enterDraft(draft) } catch (e) { await this.unlock(draft.todoId, draft.lease); throw e as Error }
      this.reviewVersion(draft, acquired.todo.title, version)
    })
  }
  private async acquire(id: string, forTitle: boolean = false): Promise<Acquired> {
    try {
      const acquired = await this.repo.post<Acquired>(this.path(id, 'lock'), {})
      this.applyAcquired(acquired.todo)
      if (forTitle && typeof acquired.todo.titleVersion !== 'number') {
        await this.unlock(id, acquired.lease)
        await this.refresh()
        throw new ServiceError(404, '当前服务尚不支持编辑标题')
      }
      return acquired
    } catch (e) {
      if ((e as ServiceError).status === 423) await this.refresh()
      throw e as Error
    }
  }
  async start(item?: Item): Promise<void> {
    await this.run(async () => {
      const t = this.current()
      if (!t) return
      if (item && this.blocked(t)) {
        this.readId = item.id
        this.page = 'read'
        return
      }
      if (this.draft) throw new Error('请先继续或舍弃下方的本机草稿')
      let lease = ''
      if (item) {
        const requestedId = item.id
        let result: Acquired
        try {
          result = await this.repo.post<Acquired>(this.path(t.id,'lock'), {})
        } catch (e) {
          if ((e as ServiceError).status === 423) {
            await this.refresh()
            if (this.current()) {
              this.readId = requestedId
              this.page = 'read'
            }
          }
          throw e as Error
        }
        this.applyAcquired(result.todo)
        lease = result.lease
        item = result.todo.items.find((i: Item) => i.id === requestedId)
        if (!item) {
          await this.repo.post<Object>(this.path(t.id,'unlock'), { lease: lease })
          throw new Error('事项已变更，请重试')
        }
      }
      this.enterDraft({ todoId: t.id, itemId: item ? item.id : '', text: item ? item.text : '',
        version: item ? item.version : 0, lease: lease, requestId: util.generateRandomUUID(), pending: false })
    })
  }
  async resume(): Promise<void> {
    await this.run(async () => {
      const draft = this.draft
      if (!draft) return
      // Preserve the original payload for a submitted operation awaiting a receipt.
      if (draft.pending || !draft.itemId) { this.enterDraft(draft); return }
      this.enterDraft(draft)
      if (draft.lease && this.current()?.lock?.mine) {
        try {
          await this.repo.post<Object>(this.path(draft.todoId, 'renew'), { lease: draft.lease })
          this.renewalAt = Date.now() + 20000
          return
        } catch (e) {
          draft.lease = ''
          this.writeDraft(draft)
          if ((e as ServiceError).status !== 423 && (e as ServiceError).status !== 409) throw e as Error
        }
      }
      draft.lease = ''
      this.writeDraft(draft)
      await this.acquireForSave(draft)
    })
  }
  changeText(value: string): void {
    const d = this.draft
    if (!d || this.busy || d.pending) return
    this.editingText = value
    d.text = value
    try { this.repo.storeDraft(d) } catch (error) { this.report(error as Error) }
  }
  private async unlock(todoId: string, lease: string): Promise<void> {
    if (!lease) return
    try { await this.repo.post<Object>(this.path(todoId, 'unlock'), { lease: lease }) }
    catch (_) { /* The server expires unreachable leases after 60 seconds. */ }
  }
  async leaveDraft(discard: boolean): Promise<void> {
    await this.run(async () => {
      const d = this.draft
      if (!d) return
      await this.unlock(d.todoId, d.lease)
      // A pending request may have committed. Keep the original lease in its replay payload.
      if (!d.pending) d.lease = ''
      if (discard) {
        this.repo.discardDraft(d.todoId, d.itemId === TITLE_DRAFT_KEY)
        this.draft = undefined
      } else this.writeDraft(d)
      if (d.itemId === TITLE_DRAFT_KEY) this.draft = this.repo.draft(d.todoId)
      this.page = 'detail'
      this.conflict = ''
      await this.refresh()
    })
  }
  private async acquireForSave(d: Draft): Promise<boolean> {
    const forTitle = d.itemId === TITLE_DRAFT_KEY
    const acquired = await this.acquire(d.todoId, forTitle)
    d.lease = acquired.lease
    this.writeDraft(d)
    if (forTitle) return this.reviewVersion(d, acquired.todo.title, acquired.todo.titleVersion!)
    const latest = acquired.todo.items.find((i: Item) => i.id === d.itemId)
    if (!latest) {
      await this.unlock(d.todoId, d.lease)
      d.lease = ''
      this.writeDraft(d)
      throw new Error('找不到原事项，草稿已保留')
    }
    return this.reviewVersion(d, latest.text, latest.version)
  }
  private reviewVersion(d: Draft, text: string, version: number): boolean {
    if (version !== d.version) {
      this.reviewedVersion = version
      this.conflict = text
      this.error = '原内容已更新，请对照最新内容调整草稿，再确认合并'
      return false
    }
    return true
  }
  confirmMerge(): void {
    if (this.draft && this.conflict && !this.busy) {
      this.draft.version = this.reviewedVersion
      this.draft.requestId = util.generateRandomUUID()
      this.writeDraft(this.draft)
      this.conflict = ''
      this.error = ''
      this.save()
    }
  }
  async save(): Promise<void> {
    await this.run(async () => {
      const d = this.draft
      if (!d || !d.text.trim() || this.conflict) return
      if (d.itemId && !d.lease && !d.pending && !(await this.acquireForSave(d))) return
      d.pending = true
      this.writeDraft(d)
      try {
        if (d.itemId === TITLE_DRAFT_KEY) await this.repo.post<Object>(this.path(d.todoId, 'edit-title'), {
          title: d.text, lease: d.lease, version: d.version, requestId: d.requestId })
        else if (d.itemId) await this.repo.post<Object>(this.path(d.todoId,'edit'), {
          itemId: d.itemId, text: d.text, lease: d.lease, version: d.version, requestId: d.requestId })
        else await this.repo.post<Created>(this.path(d.todoId,'items'), { text: d.text, requestId: d.requestId })
      } catch (e) {
        if (e instanceof ServiceError && e.status < 500) {
          d.pending = false
          if (d.itemId && (e.status === 409 || e.status === 423)) {
            await this.unlock(d.todoId, d.lease)
            d.lease = ''
            this.writeDraft(d)
            if (!(await this.acquireForSave(d))) return
            this.error = '已重新取得编辑锁，请确认内容后再保存'
            return
          }
          this.writeDraft(d)
        } else {
          this.error = '尚未收到保存结果。草稿已保留，请点「完成」重试。'
          return
        }
        throw e as Error
      }
      this.repo.discardDraft(d.todoId, d.itemId === TITLE_DRAFT_KEY)
      this.draft = d.itemId === TITLE_DRAFT_KEY ? this.repo.draft(d.todoId) : undefined
      this.editingText = ''
      this.page = 'detail'
      this.error = ''
      await this.refresh()
    })
  }
  back(): boolean {
    // 整页浮层（early / wrong）打开时只关这一页，不动底下的 board / detail。
    if (this.backHandler?.()) return true
    if (this.busy) return true
    if (this.page === 'choose-people') { this.invitees = this.originalInvitees; this.navigate('create'); return true }
    if (this.page === 'scan') { this.navigate('join'); return true }
    if (this.page === 'code-preview') { this.navigate('join'); return true }
    if (this.page === 'account') { this.navigate('board'); return true }
    if (this.page === 'profile') { this.cancelProfile(); return true }
    if (this.page === 'member-profile') { this.navigate(this.current() ? 'members' : 'board'); return true }
    if (this.page === 'editor') { this.leaveDraft(false); return true }
    if (this.page === 'read' || this.page === 'members') { this.navigate('detail'); return true }
    if (this.page === 'auth' || this.page === 'board') return false
    this.navigate('board')
    return true
  }
}

function completedLast<T>(entries: T[], isComplete: (entry: T) => boolean): T[] {
  const pending: T[] = []
  const completed: T[] = []
  for (const entry of entries) {
    if (isComplete(entry)) {
      completed.push(entry)
    } else {
      pending.push(entry)
    }
  }
  return pending.concat(completed)
}
