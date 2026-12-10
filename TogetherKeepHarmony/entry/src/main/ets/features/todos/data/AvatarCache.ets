import { http } from '@kit.NetworkKit'
import { fileIo as fs, fileUri } from '@kit.CoreFileKit'
import { util } from '@kit.ArkTS'
import { Session, User } from '../domain/TodoRepository'

interface CachedAvatar { path: string; etag: string; expires: number }
const AVATAR_TTL = 300_000

export class AvatarCache {
  private readonly directory: string
  private entries: Map<string, CachedAvatar> = new Map()
  private loading: Map<string, Promise<string>> = new Map()
  private generation: number = 0

  constructor(cacheDir: string) {
    this.directory = cacheDir
  }

  clear(): void {
    this.generation++
    this.entries.forEach((entry: CachedAvatar) => this.remove(entry.path))
    this.entries.clear()
    this.loading.clear()
  }

  get(session: Session, user: User): Promise<string> {
    const path = user.avatarUrl
    if (!path || path !== '/users/' + encodeURIComponent(user.id) + '/avatar') return Promise.resolve('')
    const cached = this.entries.get(path)
    if (cached && cached.expires > Date.now() && (!cached.path || fs.accessSync(cached.path))) {
      return Promise.resolve(cached.path ? fileUri.getUriFromPath(cached.path) : '')
    }
    const pending = this.loading.get(path)
    if (pending) return pending
    const generation = this.generation
    const request = this.fetch(session, path, cached, generation).catch((): string => '')
      .finally(() => { if (generation === this.generation) this.loading.delete(path) })
    this.loading.set(path, request)
    return request
  }

  private remove(path: string): void {
    if (path) {
      try { fs.unlinkSync(path) } catch (_) {}
    }
  }

  private async fetch(session: Session, path: string, cached: CachedAvatar | undefined,
    generation: number): Promise<string> {
    const client = http.createHttp()
    try {
      const headers: Record<string, string> = { 'Authorization': 'Bearer ' + session.token }
      if (cached?.etag && fs.accessSync(cached.path)) headers['If-None-Match'] = cached.etag
      const reply = await client.request(session.endpoint + path, {
        method: http.RequestMethod.GET, header: headers, expectDataType: http.HttpDataType.ARRAY_BUFFER,
        connectTimeout: 5000, readTimeout: 8000, usingCache: false
      })
      if (generation !== this.generation) return ''
      const expires = Date.now() + AVATAR_TTL
      if (reply.responseCode === 304 && cached?.path) {
        cached.expires = expires
        return fileUri.getUriFromPath(cached.path)
      }
      if (reply.responseCode === 404) {
        this.remove(cached?.path ?? '')
        this.entries.set(path, { path: '', etag: '', expires: expires })
        return ''
      }
      if (reply.responseCode !== 200) return ''
      const data = reply.result as ArrayBuffer
      const responseHeaders = reply.header as Record<string, string>
      const etag = Object.keys(responseHeaders).find((key: string) => key.toLowerCase() === 'etag')
      const type = Object.keys(responseHeaders).find((key: string) => key.toLowerCase() === 'content-type')
      const mime = type ? responseHeaders[type] : ''
      if (!data.byteLength || data.byteLength > 256 * 1024 || (mime !== 'image/png' && mime !== 'image/jpeg')) return ''
      const output = this.directory + '/avatar-' + util.generateRandomUUID() + (mime === 'image/png' ? '.png' : '.jpg')
      try {
        const file = fs.openSync(output, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY)
        try {
          let offset = 0
          while (offset < data.byteLength) {
            const written = fs.writeSync(file.fd, data.slice(offset))
            if (written <= 0) throw new Error('无法缓存头像')
            offset += written
          }
        } finally { fs.closeSync(file) }
      } catch (e) {
        this.remove(output)
        throw e as Error
      }
      this.remove(cached?.path ?? '')
      this.entries.set(path, { path: output, etag: etag ? responseHeaders[etag] : '', expires: expires })
      return fileUri.getUriFromPath(output)
    } finally { client.destroy() }
  }
}
