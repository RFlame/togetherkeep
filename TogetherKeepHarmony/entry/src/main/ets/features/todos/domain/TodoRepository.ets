export interface User { id: string; name?: string | null; avatarUrl?: string | null; joinedAt?: number | null }
export interface RecentCollaborator extends User { lastCollaboratedAt: number | null }
export type InvitationStatus = 'pending' | 'declined' | 'expired'
export interface DirectedInvitation {
  id: string; invitee: User; status: InvitationStatus; expiresAt: number; createdAt: number
}
export interface InvitationTodo { id: string; title: string }
export interface IncomingInvitation {
  id: string; todo: InvitationTodo; inviter: User; expiresAt: number; createdAt: number
}
/** `POST /invites/preview` 的只读回执：邀请码可用的范围，不消耗邀请码。 */
export interface InvitePreview {
  kind: string; todo: InvitationTodo; inviter: User; expiresAt: number; scope: string; alreadyMember: boolean
}
export type Gender = 'male' | 'female' | 'other' | null
export interface Profile { id: string; name: string; avatar: string | null; gender: Gender }
export interface ProfileReply { user: Profile }
export interface ProfileUpdate { name?: string; avatar?: string | null; gender?: Gender }
export interface CheckRecord {
  id: string; actorId: string; actorName: string; action: string; at: number
}
export interface RecordsReply { records: CheckRecord[] }
export interface Item {
  lastRecord?: CheckRecord | null; recordCount?: number
  id: string; text: string; done: boolean; version: number; createdAt?: number | null; creatorId?: string | null
}
export interface Lock { userId: string; name: string; mine: boolean }
export interface Todo {
  id: string; title: string; ownerId?: string | null; members: User[]; items: Item[]; lock: Lock | null
  createdAt?: number | null; titleVersion?: number
  creator?: User; archivedByMe?: boolean; archivedAt?: number | null; invites?: DirectedInvitation[]
  /** 服务端给出的共享范围；旧服务没有这个字段时按成员数回落。 */
  scopeKind?: 'personal' | 'standalone'
}
export interface Snapshot {
  user: User; todos: Todo[]; incomingInvitations?: IncomingInvitation[]
}
export interface Session { endpoint: string; token: string; user: User }
export interface LoginResult { token: string; user: User }
export interface Acquired { lease: string; todo: Todo }
export interface Created { id: string }
export interface CreatedWithInvitations extends Created { invites: DirectedInvitation[] }
export interface RecentCollaboratorsReply { collaborators: RecentCollaborator[] }
export interface IncomingInvitationsReply { invites: IncomingInvitation[] }
export interface ArchiveReply { archivedByMe: boolean }
export interface Invitation { code: string }
export interface ErrorReply { error: string; code?: string }
export interface Draft {
  todoId: string; itemId: string; text: string; version: number; lease: string; requestId: string; pending: boolean
}
// Local draft key. Item IDs issued by the service are UUIDs.
export const TITLE_DRAFT_KEY = 'title'
export interface Payload {
  username?: string; password?: string; title?: string; text?: string; code?: string; userId?: string;
  itemId?: string; done?: boolean; requestId?: string; version?: number; lease?: string; invitees?: string[]
}
export class ServiceError extends Error {
  status: number
  code: string
  constructor(status: number, message: string, code: string = '') {
    super(message)
    this.status = status
    this.code = code
  }
}

export interface TodoRepository {
  endpoint: string
  session: Session | undefined
  setEndpoint(address: string): void
  authenticate(register: boolean, name: string, password: string): Promise<void>
  forgetSession(): void
  getRecords(todoId: string, itemId: string): Promise<CheckRecord[]>
  getState(): Promise<Snapshot>
  getProfile(): Promise<ProfileReply>
  getMemberProfile(userId: string): Promise<ProfileReply>
  updateProfile(update: ProfileUpdate): Promise<ProfileReply>
  post<T>(path: string, body: Payload): Promise<T>
  previewInvite?(code: string): Promise<InvitePreview>
  createWithInvitations?(title: string, requestId: string, userIds: string[]): Promise<CreatedWithInvitations>
  getRecentCollaborators?(): Promise<RecentCollaborator[]>
  respondToInvitation?(id: string, accept: boolean): Promise<void>
  manageInvitation?(todoId: string, invitation: DirectedInvitation, resend: boolean): Promise<void>
  sendInvitation?(todoId: string, target: string, byUsername?: boolean): Promise<void>
  setArchived?(todoId: string, archived: boolean): Promise<ArchiveReply>
  archiveOrigin?(todoId: string): string
  setArchiveOrigin?(todoId: string, tab: string): void
  avatarFile?(user: User): Promise<string>
  loadCache(): Todo[]
  storeCache(todos: Todo[]): void
  draft(todoId: string, title?: boolean): Draft | undefined
  storeDraft(draft: Draft): void
  discardDraft(todoId: string, title?: boolean): void
  viewMode(): string
  setViewMode(value: string): void
}
