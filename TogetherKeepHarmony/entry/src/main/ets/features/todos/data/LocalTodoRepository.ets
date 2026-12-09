import { common } from '@kit.AbilityKit'
import { preferences } from '@kit.ArkData'
import { asset } from '@kit.AssetStoreKit'
import { http } from '@kit.NetworkKit'
import { fileIo as fs } from '@kit.CoreFileKit'
import { BusinessError } from '@kit.BasicServicesKit'
import { buffer, util } from '@kit.ArkTS'
import { Draft, ErrorReply, LoginResult, Payload, ServiceError, Session, Snapshot, TITLE_DRAFT_KEY, Todo, TodoRepository } from '../domain/TodoRepository'
import { ProfileReply, ProfileUpdate } from '../domain/TodoRepository'

export class LocalTodoRepository implements TodoRepository {
  private readonly filesDir: string
  private readonly storage: preferences.Preferences
  private readonly alias: Uint8Array = new util.TextEncoder().encodeInto('togetherkeep-session')
  endpoint: string
  session: Session | undefined = undefined

  constructor(context: common.Context) {
    this.filesDir = context.filesDir
    this.storage = preferences.getPreferencesSync(context, { name: 'togetherkeep' })
    this.endpoint = this.storage.getSync('endpoint', 'https://service-dprkqbfy.sealosbja.site') as string
    const query: asset.AssetMap = new Map()
    query.set(asset.Tag.ALIAS, this.alias)
    query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL)
    try {
      const assets = asset.querySync(query)
      if (assets.length > 0) {
        const bytes = assets[0].get(asset.Tag.SECRET) as Uint8Array
        this.session = JSON.parse(buffer.from(bytes).toString('utf-8')) as Session
        this.endpoint = this.session.endpoint
      }
    } catch (error) {
      if ((error as BusinessError).code !== asset.ErrorCode.NOT_FOUND) throw error as Error
    }
  }

  setEndpoint(address: string): void {
    const value = address.trim().replace(/\/+$/, '')
    if (!/^https?:\/\/[^\s/?#@]+(?::\d+)?(?:\/[^?#\s]*)?$/.test(value)) throw new Error('请输入完整的 HTTP 或 HTTPS 服务地址')
    this.endpoint = value
  }
  async authenticate(register: boolean, name: string, password: string): Promise<void> {
    const result = await this.post<LoginResult>(register ? '/register' : '/login', { username: name, password: password })
    const session: Session = { endpoint: this.endpoint, token: result.token, user: result.user }
    const attributes: asset.AssetMap = new Map()
    attributes.set(asset.Tag.ALIAS, this.alias)
    attributes.set(asset.Tag.SECRET, new util.TextEncoder().encodeInto(JSON.stringify(session)))
    attributes.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE)
    asset.addSync(attributes)
    this.session = session
    this.put('endpoint', this.endpoint)
  }
  forgetSession(): void {
    const query: asset.AssetMap = new Map()
    query.set(asset.Tag.ALIAS, this.alias)
    try { asset.removeSync(query) } catch (error) {
      if ((error as BusinessError).code !== asset.ErrorCode.NOT_FOUND) throw error as Error
    }
    this.session = undefined
  }
  private async request<T>(path: string, method: http.RequestMethod, body?: string): Promise<T> {
    const client = http.createHttp()
    try {
      const headers: Record<string, string> = { 'Content-Type': 'application/json' }
      if (this.session) headers['Authorization'] = 'Bearer ' + this.session.token
      const options: http.HttpRequestOptions = {
        method: method,
        header: headers, connectTimeout: 5000, readTimeout: 8000, usingCache: false,
        expectDataType: http.HttpDataType.STRING,
        extraData: body
      }
      const response = await client.request(this.endpoint + path, options)
      const content = response.result as string
      if (response.responseCode < 200 || response.responseCode >= 300) {
        let message = '请求失败（' + response.responseCode + '）'
        try { message = (JSON.parse(content) as ErrorReply).error || message } catch (_) {}
        throw new ServiceError(response.responseCode, message)
      }
      return JSON.parse(content) as T
    } finally { client.destroy() }
  }
  getState(): Promise<Snapshot> { return this.request<Snapshot>('/state', http.RequestMethod.GET) }
  getProfile(): Promise<ProfileReply> { return this.request<ProfileReply>('/me', http.RequestMethod.GET) }
  getMemberProfile(userId: string): Promise<ProfileReply> {
    return this.request<ProfileReply>('/users/' + encodeURIComponent(userId) + '/profile', http.RequestMethod.GET)
  }
  updateProfile(update: ProfileUpdate): Promise<ProfileReply> {
    return this.request<ProfileReply>('/me', http.RequestMethod.PATCH, JSON.stringify(update))
  }
  post<T>(path: string, body: Payload): Promise<T> {
    return this.request<T>(path, http.RequestMethod.POST, JSON.stringify(body))
  }
  private file(name: string): string {
    if (!this.session) throw new Error('请先登录')
    const identity = new util.TextEncoder().encodeInto(JSON.stringify([this.endpoint, this.session.user.id]))
    const encoded = new util.Base64Helper().encodeToStringSync(identity).replace(/\//g, '_')
    let folder = this.filesDir + '/todos'
    for (let i = 0; i < encoded.length; i += 100) folder += '/' + encoded.slice(i, i + 100)
    if (!fs.accessSync(folder)) fs.mkdirSync(folder, true)
    return folder + '/' + name + '.json'
  }
  private writeFile(file: string, content: string): void {
    const temp = file + '.tmp'
    const handle = fs.openSync(temp, fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY)
    try {
      const bytes = new util.TextEncoder().encodeInto(content)
      let offset = 0
      while (offset < bytes.byteLength) {
        const chunk = bytes.buffer.slice(offset, bytes.byteLength)
        const length = fs.writeSync(handle.fd, chunk)
        if (length <= 0) throw new Error('本机磁盘空间不足')
        offset += length
      }
      fs.fsyncSync(handle.fd)
    } finally { fs.closeSync(handle) }
    fs.renameSync(temp, file)
  }
  private put(key: string, value: string): void {
    this.storage.putSync(key, value)
    this.storage.flushSync()
  }
  loadCache(): Todo[] {
    const file = this.file('cache')
    return fs.accessSync(file) ? JSON.parse(fs.readTextSync(file)) as Todo[] : []
  }
  storeCache(todos: Todo[]): void { this.writeFile(this.file('cache'), JSON.stringify(todos)) }
  private draftFile(todoId: string, title: boolean): string {
    return this.file((title ? 'title-draft-' : 'draft-') + encodeURIComponent(todoId))
  }
  draft(todoId: string, title: boolean = false): Draft | undefined {
    const file = this.draftFile(todoId, title)
    return fs.accessSync(file) ? JSON.parse(fs.readTextSync(file)) as Draft : undefined
  }
  storeDraft(draft: Draft): void {
    this.writeFile(this.draftFile(draft.todoId, draft.itemId === TITLE_DRAFT_KEY), JSON.stringify(draft))
  }
  discardDraft(todoId: string, title: boolean = false): void {
    const file = this.draftFile(todoId, title)
    if (fs.accessSync(file)) fs.unlinkSync(file)
  }
  viewMode(): string { return this.storage.getSync('view-mode','cards') as string }
  setViewMode(value: string): void { this.put('view-mode', value) }
}
