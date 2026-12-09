export interface User { id: string; name?: string | null }
export type Gender = 'male' | 'female' | 'other' | null
export interface Profile { id: string; name: string; avatar: string | null; gender: Gender }
export interface ProfileReply { user: Profile }
export interface ProfileUpdate { name?: string; avatar?: string | null; gender?: Gender }
export interface Item {
  id: string; text: string; done: boolean; version: number; createdAt?: number | null; creatorId?: string | null
}
export interface Lock { userId: string; name: string; mine: boolean }
export interface Todo {
  id: string; title: string; ownerId?: string | null; members: User[]; items: Item[]; lock: Lock | null
  createdAt?: number | null; titleVersion?: number
}
export interface Snapshot { user: User; todos: Todo[] }
export interface Session { endpoint: string; token: string; user: User }
export interface LoginResult { token: string; user: User }
export interface Acquired { lease: string; todo: Todo }
export interface Created { id: string }
export interface Invitation { code: string }
export interface ErrorReply { error: string }
export interface Draft {
  todoId: string; itemId: string; text: string; version: number; lease: string; requestId: string; pending: boolean
}
// Local draft key. Item IDs issued by the service are UUIDs.
export const TITLE_DRAFT_KEY = 'title'
export interface Payload {
  username?: string; password?: string; title?: string; text?: string; code?: string; userId?: string;
  itemId?: string; done?: boolean; requestId?: string; version?: number; lease?: string
}
export class ServiceError extends Error {
  status: number
  constructor(status: number, message: string) {
    super(message)
    this.status = status
  }
}

export interface TodoRepository {
  endpoint: string
  session: Session | undefined
  setEndpoint(address: string): void
  authenticate(register: boolean, name: string, password: string): Promise<void>
  forgetSession(): void
  getState(): Promise<Snapshot>
  getProfile(): Promise<ProfileReply>
  getMemberProfile(userId: string): Promise<ProfileReply>
  updateProfile(update: ProfileUpdate): Promise<ProfileReply>
  post<T>(path: string, body: Payload): Promise<T>
  loadCache(): Todo[]
  storeCache(todos: Todo[]): void
  draft(todoId: string, title?: boolean): Draft | undefined
  storeDraft(draft: Draft): void
  discardDraft(todoId: string, title?: boolean): void
  viewMode(): string
  setViewMode(value: string): void
}
