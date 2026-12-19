const assert = require('node:assert/strict')
const { randomUUID } = require('node:crypto')
const { readFileSync } = require('node:fs')
const path = require('node:path')
const { setImmediate } = require('node:timers/promises')
const test = require('node:test')

const sdk = process.env.DEVECO_SDK_HOME || '/Applications/DevEco-Studio.app/Contents/sdk'
const ts = require(path.join(sdk, 'default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'))
const feature = path.join(__dirname, '../entry/src/main/ets/features/todos')

// Execute the production model on the host, with ArkUI observation and system UUID generation adapted for Node.
function loadModelModule(file, imports = {}) {
  const source = readFileSync(path.join(feature, file), 'utf8')
  const { outputText } = ts.transpileModule(source, {
    compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS, experimentalDecorators: true }
  })
  const exports = {}
  const importModule = (name) => {
    assert.ok(Object.hasOwn(imports, name), `Unexpected import: ${name}`)
    return imports[name]
  }
  new Function('exports', 'require', 'ObservedV2', 'Trace', outputText)(exports, importModule, () => {}, () => {})
  return exports
}

const repository = loadModelModule('domain/TodoRepository.ets')
const { ServiceError } = repository
const modelModule = loadModelModule('presentation/TodoListModel.ets', {
  '@kit.ArkTS': { util: { generateRandomUUID: randomUUID } },
  '../domain/TodoRepository': repository
})
const { TodoListModel, PREVIEW_LIMIT } = modelModule

const owner = { id: 'owner', name: 'Owner' }
const collaborator = { id: 'collaborator', name: 'Collaborator' }
const item = (id, done) => ({ id, done, text: id, version: 1 })
const todo = (id, items, members = [owner]) => ({ id, items, members, ownerId: owner.id, title: id, lock: null })
const ids = (entries) => entries.map(({ id }) => id)

const INVITE_CODE = '8A0C2D6E74F190B3'

function setup(todos, incoming = []) {
  const server = structuredClone(todos)
  const posts = []
  const previews = []
  const writes = []
  const repo = {
    endpoint: 'mock',
    session: { user: owner },
    viewMode: () => 'cards',
    loadCache: () => structuredClone(server),
    getState: async () => ({ user: owner, todos: structuredClone(server),
      incomingInvitations: structuredClone(incoming) }),
    storeCache: (snapshot) => writes.push(structuredClone(snapshot)),
    draft: () => undefined,
    storeDraft: () => {},
    discardDraft: () => {},
    forgetSession: () => { repo.session = undefined },
    previewInvite: async (code) => {
      previews.push(code)
      const entry = server.find(({ inviteCode }) => inviteCode === code)
      if (!entry) throw new ServiceError(404, '邀请码无效或已过期', 'invite_invalid')
      return { kind: 'directCode', todo: { id: entry.id, title: entry.title }, inviter: entry.members[0],
        expiresAt: Date.now() + 60000, scope: 'single', alreadyMember: entry.members.some(({ id }) => id === owner.id) }
    },
    post: async (url, body) => {
      posts.push({ url, body })
      if (url === '/join') {
        const entry = server.find(({ inviteCode }) => inviteCode === body.code)
        if (!entry) throw new ServiceError(404, '邀请码无效、已使用或已过期')
        if (!entry.members.some(({ id }) => id === owner.id)) entry.members = entry.members.concat(owner)
        return { id: entry.id }
      }
      const [, , todoId, action] = url.split('/')
      const entry = server.find(({ id }) => id === todoId)
      if (action === 'lock') return { lease: 'lease', todo: structuredClone(entry) }
      assert.equal(action, 'check')
      entry.items.find(({ id }) => id === body.itemId).done = body.done
      return {}
    }
  }
  return { model: new TodoListModel(repo), server, posts, previews, writes, repo }
}

// A list owned by the collaborator that the signed-in owner may join by code.
const invitable = (id = 'shared') => ({ ...todo(id, [], [collaborator]), ownerId: collaborator.id, inviteCode: INVITE_CODE })

test('leaving the QR camera returns to manual entry without submitting an invitation', () => {
  const { model, posts, previews } = setup([])
  model.openJoin()
  model.navigate('scan')
  assert.equal(model.back(), true)
  assert.equal(model.page, 'join')
  model.navigate('scan')
  model.foreground(false)
  assert.equal(model.page, 'join')
  assert.deepEqual(posts, [])
  assert.deepEqual(previews, [])
})

test('a recognised QR only fills the code, and an unavailable camera returns to manual entry', () => {
  const { model, posts, previews } = setup([invitable()])
  model.openJoin()
  model.navigate('scan')
  model.scanRecognized(INVITE_CODE)
  assert.equal(model.page, 'join')
  assert.equal(model.joinCode, INVITE_CODE)
  assert.equal(model.toast, '已识别邀请码，请核对共享范围')
  assert.equal(model.error, '')
  assert.deepEqual(posts, [])
  assert.deepEqual(previews, [])
  model.navigate('scan')
  model.scanUnavailable()
  assert.equal(model.page, 'join')
  assert.equal(model.error, '当前设备没有可用相机，请手动输入邀请码。')
  assert.deepEqual(posts, [])
  assert.deepEqual(previews, [])
})

test('查看邀请 checks the scope before joining, and 仅加入这张清单 submits the previewed code', async () => {
  const { model, posts, previews, server } = setup([invitable()])
  model.openJoin()
  assert.equal(model.joinCode, '')
  model.joinCode = '  ' + INVITE_CODE.toLowerCase() + '  '
  await model.previewInvite()
  assert.deepEqual(previews, [INVITE_CODE])
  assert.equal(model.page, 'code-preview')
  assert.equal(model.error, '')
  assert.equal(model.toast, '')
  assert.deepEqual(posts, [])
  assert.equal(model.codePreview.kind, 'directCode')
  assert.deepEqual(model.codePreview.todo, { id: 'shared', title: 'shared' })
  assert.equal(model.codePreview.inviter.name, 'Collaborator')
  assert.equal(model.codePreview.scope, 'single')
  assert.equal(model.codePreview.alreadyMember, false)
  assert.equal(server[0].members.length, 1)
  // Back keeps the typed code and drops the preview.
  assert.equal(model.back(), true)
  assert.equal(model.page, 'join')
  assert.equal(model.joinCode, '  ' + INVITE_CODE.toLowerCase() + '  ')
  assert.equal(model.codePreview, undefined)
  await model.previewInvite()
  assert.equal(model.page, 'code-preview')
  await model.joinPreviewed()
  assert.deepEqual(posts, [{ url: '/join', body: { code: INVITE_CODE } }])
  assert.equal(model.page, 'detail')
  assert.equal(model.current().id, 'shared')
  assert.equal(model.codePreview, undefined)
  assert.equal(server[0].members.length, 2)
})

test('an invalid code stays on the join page with the service wording', async () => {
  const { model, posts, previews } = setup([invitable()])
  model.openJoin()
  model.joinCode = 'ffffffffffffffff'
  await model.previewInvite()
  assert.equal(model.page, 'join')
  assert.equal(model.error, '邀请码无效或已过期')
  assert.equal(model.codePreview, undefined)
  assert.deepEqual(previews, ['FFFFFFFFFFFFFFFF'])
  assert.deepEqual(posts, [])
  // An empty code never reaches the service.
  model.joinCode = '   '
  await model.previewInvite()
  assert.deepEqual(previews, ['FFFFFFFFFFFFFFFF'])
  assert.deepEqual(posts, [])
})

test('a rejected join returns to the join page with the service wording', async () => {
  const { model, posts, previews } = setup([invitable()])
  model.openJoin()
  model.joinCode = INVITE_CODE
  await model.previewInvite()
  assert.equal(model.page, 'code-preview')
  // The code is used up between the check and the confirmation.
  const join = model.repo.post
  model.repo.post = async (url, body) => {
    if (url !== '/join') return join(url, body)
    posts.push({ url, body })
    throw new ServiceError(404, '邀请码无效、已使用或已过期')
  }
  await model.joinPreviewed()
  assert.deepEqual(posts, [{ url: '/join', body: { code: INVITE_CODE } }])
  assert.equal(model.page, 'join')
  assert.equal(model.error, '邀请码无效、已使用或已过期')
  assert.equal(model.codePreview, undefined)
  assert.equal(model.joinCode, INVITE_CODE)
  assert.deepEqual(previews, [INVITE_CODE])
})

test('拒绝邀请 sends nothing, drops the preview and returns to the inbox', async () => {
  const { model, posts, previews } = setup([invitable()])
  model.openJoin()
  model.joinCode = INVITE_CODE
  await model.previewInvite()
  model.declinePreview()
  assert.equal(model.page, 'invitations')
  assert.equal(model.toast, '已拒绝邀请')
  assert.equal(model.error, '')
  assert.equal(model.codePreview, undefined)
  assert.deepEqual(posts, [])
  assert.deepEqual(previews, [INVITE_CODE])
  // The code was not consumed: the same code can be checked again.
  model.openJoin()
  assert.equal(model.joinCode, '')
  model.joinCode = INVITE_CODE
  await model.previewInvite()
  assert.equal(model.page, 'code-preview')
  assert.deepEqual(posts, [])
})

test('a joined list that a failed refresh has not returned lands on the board with an explanation', async () => {
  const { repo, posts } = setup([invitable()])
  repo.loadCache = () => []
  const model = new TodoListModel(repo)
  model.openJoin()
  model.joinCode = INVITE_CODE
  await model.previewInvite()
  assert.equal(model.page, 'code-preview')
  repo.getState = async () => { throw new Error('network down') }
  await model.joinPreviewed()
  assert.deepEqual(posts, [{ url: '/join', body: { code: INVITE_CODE } }])
  assert.equal(model.page, 'board')
  assert.equal(model.selected, '')
  assert.equal(model.notice, '已加入清单，正在同步最新内容')
  assert.equal(model.codePreview, undefined)
  assert.equal(model.busy, false)
})

test('the members page loads recent collaborators quietly and drops a late or failed reply', async () => {
  const { model, repo } = setup([todo('shared', [])])
  const recent = { ...collaborator, lastCollaboratedAt: 20 }
  let resolve
  repo.getRecentCollaborators = () => new Promise((done) => { resolve = done })
  model.openMembers(model.todos[0])
  assert.equal(model.page, 'members')
  assert.equal(model.busy, false)
  assert.deepEqual(model.recent, [])
  resolve([{ ...recent, lastCollaboratedAt: 10 }, recent, { ...owner, lastCollaboratedAt: 30 }])
  await setImmediate()
  assert.deepEqual(model.recent, [recent])
  assert.equal(model.error, '')
  assert.equal(model.notice, '')
  assert.equal(model.busy, false)

  // A reply that arrives after leaving the page must not replace the list.
  model.openMembers(model.todos[0])
  model.back()
  resolve([recent])
  await setImmediate()
  assert.deepEqual(model.recent, [recent])

  // A failed read stays silent: no error, no notice, no busy state.
  repo.getRecentCollaborators = async () => { throw new Error('network down') }
  model.recent = []
  model.openMembers(model.todos[0])
  await setImmediate()
  assert.equal(model.page, 'members')
  assert.deepEqual(model.recent, [])
  assert.equal(model.error, '')
  assert.equal(model.notice, '')
  assert.equal(model.busy, false)
})

test('scopeKind decides the 个人 / 协作 grouping, with the member count as fallback', () => {
  const { model } = setup([
    { ...todo('standalone-solo', []), scopeKind: 'standalone' },
    { ...todo('personal-pair', [], [owner, collaborator]), scopeKind: 'personal' },
    todo('legacy-shared', [], [owner, collaborator]),
    todo('legacy-personal', [])
  ])
  model.filter = '协作'
  assert.deepEqual(ids(model.rows()), ['standalone-solo', 'legacy-shared'])
  model.filter = '个人'
  assert.deepEqual(ids(model.rows()), ['personal-pair', 'legacy-personal'])
  assert.deepEqual(model.todos.map((entry) => model.shared(entry)), [true, false, true, false])
})

test('local copies keep the service scope while checking and archiving', async () => {
  const { model, repo, server } = setup([{ ...todo('solo', [item('x', false)]), scopeKind: 'standalone' }])
  await model.check(model.todos[0], model.todos[0].items[0])
  assert.equal(model.todos[0].scopeKind, 'standalone')
  repo.setArchived = async (id, archived) => {
    server[0].archivedByMe = archived
    return { archivedByMe: archived }
  }
  await model.archive(model.todos[0])
  assert.equal(model.todos[0].scopeKind, 'standalone')
  assert.equal(model.todos[0].archivedByMe, true)
})

test('checking reorders immediately and rolls back even when the refresh fails', async () => {
  const { model, repo } = setup([todo('list', [item('first', false), item('second', false)])])
  let reject
  repo.post = () => new Promise((_, fail) => { reject = fail })
  repo.getState = async () => { throw new Error('offline') }
  const entry = model.todos[0]
  const checking = model.check(entry, entry.items[0])
  assert.deepEqual(ids(model.orderedItems(model.todos[0])), ['second', 'first'])
  reject(new Error('save failed'))
  await checking
  assert.deepEqual(ids(model.orderedItems(model.todos[0])), ['first', 'second'])
  assert.equal(model.todos[0].items[0].done, false)
})

test('creator and accepted collaborators follow the snapshot order and exclude pending invitations', () => {
  const third = { id: 'third', name: '第三人', joinedAt: null }
  const entry = {
    ...todo('shared', [], [owner, { ...collaborator, joinedAt: 20 }, third]),
    creator: { ...owner, name: '创建者资料' },
    invites: [{ invitee: { id: 'pending', name: '待确认' }, status: 'pending' }]
  }
  const { model } = setup([entry])
  assert.equal(model.ownerMember(entry)?.name, '创建者资料')
  assert.deepEqual(ids(model.collaborators(entry)), [collaborator.id, third.id])
  assert.equal(model.collaboratorLabel(entry), '协作成员：Collaborator、第三人，共 3 人')
})

test('personal archives are excluded from other tabs and restore to the original applicable tab', async () => {
  const { model, repo, server } = setup([todo('shared', [], [owner, collaborator]), todo('personal', [])])
  const origins = new Map()
  repo.archiveOrigin = (id) => origins.get(id)
  repo.setArchiveOrigin = (id, tab) => origins.set(id, tab)
  repo.setArchived = async (id, archived) => {
    server.find((entry) => entry.id === id).archivedByMe = archived
    return { archivedByMe: archived }
  }
  model.filter = '协作'
  await model.archive(model.rows()[0])
  assert.deepEqual(ids(model.rows()), [])
  model.filter = '全部'
  assert.deepEqual(ids(model.rows()), ['personal'])
  model.filter = '归档'
  assert.deepEqual(ids(model.rows()), ['shared'])
  const reopened = new TodoListModel(repo)
  reopened.filter = '归档'
  reopened.open('shared')
  await reopened.archive(reopened.current())
  assert.equal(reopened.page, 'board')
  assert.equal(reopened.filter, '协作')
  assert.deepEqual(ids(reopened.rows()), ['shared'])
  repo.setArchived = async () => { throw new ServiceError(403, 'server error', 'forbidden') }
  await reopened.archive(reopened.rows()[0])
  assert.deepEqual(ids(reopened.rows()), ['shared'])
  assert.equal(reopened.error, '操作失败，请重试')
})

async function archiveAndUnarchiveFromOrigin(cards) {
  const { model, repo, server } = setup([{ ...todo('shared', [], [owner, collaborator]), archivedByMe: false }])
  const origins = new Map()
  repo.archiveOrigin = (id) => origins.get(id) ?? ''
  repo.setArchiveOrigin = (id, tab) => origins.set(id, tab)
  repo.setArchived = async (id, archived) => {
    const entry = server.find((todoEntry) => todoEntry.id === id)
    entry.archivedByMe = archived
    return { archivedByMe: archived }
  }
  model.cards = cards
  model.filter = '协作'
  await model.archive(model.rows()[0])
  assert.equal(origins.get('shared'), '协作')
  assert.deepEqual(ids(model.rows()), [])
  model.filter = '归档'
  assert.deepEqual(ids(model.rows()), ['shared'])
  await model.archive(model.rows()[0])
  assert.equal(model.filter, '协作')
  assert.equal(model.page, 'board')
  assert.equal(model.notice, '已取消归档')
  assert.equal(model.selected, '')
  assert.equal(model.draft, undefined)
  assert.deepEqual(ids(model.rows()), ['shared'])
  assert.equal(origins.get('shared'), '')
}

test('unarchiving a card from the archive tab returns to the recorded 协作 tab', async () => {
  await archiveAndUnarchiveFromOrigin(true)
})

test('unarchiving a list row from the archive tab returns to the recorded 协作 tab', async () => {
  await archiveAndUnarchiveFromOrigin(false)
})

test('unarchiving falls back to 全部 when the recorded tab no longer matches the todo category', async () => {
  const { model, repo, server } = setup([{ ...todo('shared', [], [owner, collaborator]), archivedByMe: true }])
  const origins = new Map([['shared', '协作']])
  repo.archiveOrigin = (id) => origins.get(id) ?? ''
  repo.setArchiveOrigin = (id, tab) => origins.set(id, tab)
  repo.setArchived = async (id, archived) => {
    server.find((todoEntry) => todoEntry.id === id).archivedByMe = archived
    return { archivedByMe: archived }
  }
  model.filter = '归档'
  const archived = model.rows()[0]
  archived.members = [owner]
  await model.archive(archived)
  assert.equal(model.filter, '全部')
  assert.equal(model.page, 'board')
  assert.ok(model.rows().some((entry) => entry.id === 'shared'))
  assert.equal(origins.get('shared'), '')
})

test('invalid archive origins fall back to 全部', async () => {
  for (const origin of ['归档', '', '未知']) {
    const { model, repo, server } = setup([{ ...todo('shared', [], [owner, collaborator]), archivedByMe: true }])
    const origins = new Map([['shared', origin]])
    repo.archiveOrigin = (id) => origins.get(id) ?? ''
    repo.setArchiveOrigin = (id, tab) => origins.set(id, tab)
    repo.setArchived = async (id, archived) => {
      server.find((todoEntry) => todoEntry.id === id).archivedByMe = archived
      return { archivedByMe: archived }
    }
    model.filter = '归档'
    await model.archive(model.rows()[0])
    assert.equal(model.filter, '全部')
    assert.ok(model.rows().some((entry) => entry.id === 'shared'))
  }
})

test('a failed unarchive does not lose the origin for a later successful retry', async () => {
  const { model, repo, server } = setup([{ ...todo('shared', [], [owner, collaborator]), archivedByMe: true }])
  const origins = new Map([['shared', '协作']])
  repo.archiveOrigin = (id) => origins.get(id) ?? ''
  repo.setArchiveOrigin = (id, tab) => origins.set(id, tab)
  let attempts = 0
  repo.setArchived = async (id, archived) => {
    if (++attempts === 1) throw new ServiceError(403, 'server error', 'forbidden')
    server.find((todoEntry) => todoEntry.id === id).archivedByMe = archived
    return { archivedByMe: archived }
  }
  model.filter = '归档'
  await model.archive(model.rows()[0])
  assert.equal(model.filter, '归档')
  assert.equal(model.error, '操作失败，请重试')
  assert.equal(origins.get('shared'), '协作')
  assert.equal(model.rows()[0].archivedByMe, true)
  await model.archive(model.rows()[0])
  assert.equal(model.filter, '协作')
  assert.equal(model.notice, '已取消归档')
  assert.ok(model.rows().some((entry) => entry.id === 'shared'))
})

test('a failed unarchive keeps the archive tab and the archived state', async () => {
  const { model, repo, server } = setup([{ ...todo('shared', [], [owner, collaborator]), archivedByMe: true }])
  const origins = new Map([['shared', '协作']])
  repo.archiveOrigin = (id) => origins.get(id) ?? ''
  repo.setArchiveOrigin = (id, tab) => origins.set(id, tab)
  repo.setArchived = async () => { throw new ServiceError(403, 'server error', 'forbidden') }
  model.filter = '归档'
  model.cards = false
  const before = model.rows()[0]
  await model.archive(before)
  assert.equal(model.filter, '归档')
  assert.equal(model.page, 'board')
  // The board renders model.error through the same notice builder; the archive tab is not left.
  assert.equal(model.error, '操作失败，请重试')
  assert.equal(model.notice, '')
  assert.deepEqual(ids(model.rows()), ['shared'])
  assert.equal(model.rows()[0].archivedByMe, true)
  assert.equal(model.todos[0].archivedByMe, true)
  assert.equal(server[0].archivedByMe, true)
})

test('invited creation deduplicates recent choices and preserves selection and retry identity on failure', async () => {
  const { model, repo, server } = setup([])
  const recent = { ...collaborator, lastCollaboratedAt: 20 }
  repo.getRecentCollaborators = async () =>
    [{ ...recent, lastCollaboratedAt: 10 }, recent, { ...owner, lastCollaboratedAt: 30 }]
  let requestId
  repo.createWithInvitations = async (title, id, recipients) => {
    assert.deepEqual(recipients, [collaborator.id])
    if (!requestId) {
      requestId = id
      throw new ServiceError(400, 'server error', 'invalid_invitee')
    }
    assert.equal(id, requestId)
    server.push({ ...todo('new', []), title })
    return { id: 'new', invites: [{}] }
  }
  model.beginCreation()
  await model.choosePeople()
  assert.deepEqual(model.visibleRecent('labor'), [recent])
  model.toggleInvitee(recent)
  model.back()
  assert.deepEqual(model.invitees, [])
  await model.choosePeople()
  model.toggleInvitee(recent)
  model.navigate('create')
  await model.create('selected title')
  assert.equal(model.page, 'create')
  assert.equal(model.error, '部分协作人不可用')
  assert.deepEqual(ids(model.invitees), [recent.id])
  assert.equal(server.length, 0)
  await model.create('selected title')
  assert.equal(model.page, 'detail')
  assert.equal(model.current().id, 'new')
  assert.equal(model.notice, '已发送 1 个邀请，对方确认后加入')
  assert.equal(model.rows()[0].title, 'selected title')
})

test('full invitation acceptance leaves the same invitation available for retry', async () => {
  const { model, repo, server } = setup([])
  const invitation = { id: 'invitation', todo: { id: 'new', title: 'Title' }, inviter: collaborator,
    createdAt: Date.now(), expiresAt: Date.now() + 60000 }
  model.incoming = [invitation]
  model.navigate('invitations')
  let attempts = 0
  repo.respondToInvitation = async (id, accept) => {
    assert.equal(id, invitation.id)
    assert.equal(accept, true)
    if (++attempts === 1) throw new ServiceError(409, 'server error', 'members_full')
    server.push(todo('new', [], [collaborator, owner]))
  }
  await model.respond(invitation, true)
  assert.equal(model.error, '成员已满')
  assert.equal(model.page, 'invitations')
  assert.deepEqual(model.incoming, [invitation])
  assert.deepEqual(model.rows(), [])
  await model.respond(invitation, true)
  assert.equal(model.page, 'detail')
  assert.equal(model.current().id, 'new')
  assert.equal(model.filter, '协作')
  assert.deepEqual(model.incoming, [])
  assert.deepEqual(ids(model.rows()), ['new'])
})

test('the pending invitation count source keeps unexpired invitations only', async () => {
  const now = Date.now()
  const live = { id: 'live', todo: { id: 'shared', title: 'Shared' }, inviter: collaborator,
    createdAt: now, expiresAt: now + 60000 }
  const expired = { ...live, id: 'expired', createdAt: now - 120000, expiresAt: now - 1000 }
  const { model } = setup([todo('shared', [item('one', false)])], [live, expired])
  await model.check(model.todos[0], model.todos[0].items[0])
  assert.deepEqual(ids(model.incoming), ['live'])
})

test('member invitation handles a full response and prevents a request when the snapshot is full', async () => {
  const members = [owner, ...Array.from({ length: 48 }, (_, index) => ({ id: String(index) }))]
  const { model, repo } = setup([todo('shared', [], members)])
  let attempts = 0
  repo.sendInvitation = async () => {
    attempts++
    throw new ServiceError(409, 'server error', 'members_full')
  }
  model.open('shared')
  model.navigate('members')
  await model.sendInvitation(collaborator)
  assert.equal(model.error, '成员已满')
  assert.equal(model.page, 'members')
  model.current().members.push({ id: 'fiftieth' })
  await model.sendInvitation(collaborator)
  assert.equal(attempts, 1)
  assert.equal(model.current().members.length, 50)
})

test('empty Todos stay pending, both groups are stable, and filters keep their membership rules', () => {
  assert.deepEqual(setup([]).model.rows(), [])
  const { model } = setup([
    todo('shared-done', [item('a', true)], [owner, collaborator]),
    todo('empty', []),
    todo('personal-done', [item('b', true), item('c', true)]),
    todo('shared-pending', [item('d', true), item('e', false)], [owner, collaborator]),
    todo('personal-pending', [item('f', false)])
  ])
  assert.deepEqual(ids(model.rows()), ['empty', 'shared-pending', 'personal-pending', 'shared-done', 'personal-done'])
  assert.deepEqual(model.previewItems(model.todos[1]), [])
  assert.deepEqual(ids(model.orderedItems(model.todos[2])), ['b', 'c'])
  model.filter = '个人'
  assert.deepEqual(ids(model.rows()), ['empty', 'personal-pending', 'personal-done'])
  model.filter = '协作'
  assert.deepEqual(ids(model.rows()), ['shared-pending', 'shared-done'])
  assert.deepEqual(ids(model.todos), ['shared-done', 'empty', 'personal-done', 'shared-pending', 'personal-pending'])
})

test('details and the three-item preview group in source order, and actions follow item IDs across groups', async () => {
  const { model, server, posts, writes } = setup([
    todo('target', [item('a', true), item('b', true), item('c', true), item('d', true), item('e', false)]),
    todo('complete', [item('f', true)]),
    todo('empty', [])
  ])
  model.open('target')
  assert.deepEqual(ids(model.rows()), ['target', 'empty', 'complete'])
  assert.deepEqual(ids(model.orderedItems(model.current())), ['e', 'a', 'b', 'c', 'd'])
  assert.deepEqual(ids(model.previewItems(model.current())), ['e', 'a', 'b'])
  await model.check(model.current(), model.previewItems(model.current())[0])
  assert.deepEqual(ids(model.rows()), ['empty', 'target', 'complete'])
  assert.deepEqual(ids(model.previewItems(model.current())), ['a', 'b', 'c'])
  await model.check(model.current(), model.orderedItems(model.current())[4])
  assert.deepEqual(ids(model.rows()), ['target', 'empty', 'complete'])
  assert.deepEqual(ids(model.orderedItems(model.current())), ['e', 'a', 'b', 'c', 'd'])
  assert.deepEqual(posts, [
    { url: '/todos/target/check', body: { itemId: 'e', done: true } },
    { url: '/todos/target/check', body: { itemId: 'e', done: false } }
  ])
  assert.deepEqual(ids(server[0].items), ['a', 'b', 'c', 'd', 'e'])
  assert.deepEqual(writes.map((snapshot) => [ids(snapshot), ids(snapshot[0].items)]), [
    [['target', 'complete', 'empty'], ['a', 'b', 'c', 'd', 'e']],
    [['target', 'complete', 'empty'], ['a', 'b', 'c', 'd', 'e']]
  ])
  await model.start(model.orderedItems(model.current())[0])
  assert.equal(model.page, 'editor')
  assert.equal(model.draft.itemId, 'e')
  assert.equal(model.editingText, 'e')
})

test('a simulated collaborator snapshot updates the foreground board, detail, and preview', async () => {
  const { model, server, posts } = setup([
    todo('shared', [item('a', true), item('b', false), item('c', false), item('d', true)], [owner, collaborator]),
    todo('pending', [item('e', false)], [owner, collaborator])
  ])
  model.filter = '协作'
  model.open('shared')
  assert.deepEqual(ids(model.rows()), ['shared', 'pending'])
  assert.deepEqual(ids(model.orderedItems(model.current())), ['b', 'c', 'a', 'd'])
  assert.deepEqual(ids(model.previewItems(model.current())), ['b', 'c', 'a'])
  server[0].items[1].done = true
  server[0].items[2].done = true
  model.foreground(true)
  model.foreground(false)
  await setImmediate()
  assert.equal(model.online, true)
  assert.deepEqual(ids(model.rows()), ['pending', 'shared'])
  assert.deepEqual(ids(model.orderedItems(model.current())), ['a', 'b', 'c', 'd'])
  assert.deepEqual(ids(model.previewItems(model.current())), ['a', 'b', 'c'])
  assert.deepEqual(posts, [])
})

test('cards preview the first three ordered items and only then ask for 查看全部', () => {
  assert.equal(PREVIEW_LIMIT, 3)
  const { model } = setup([
    todo('long', [item('a', false), item('b', true), item('c', false), item('d', true),
      item('e', false), item('f', false), item('g', true)]),
    todo('five', [item('h', false), item('i', false), item('j', false), item('k', false), item('l', false)])
  ])
  const long = model.todos.find((entry) => entry.id === 'long')
  const five = model.todos.find((entry) => entry.id === 'five')
  assert.deepEqual(ids(model.orderedItems(long)), ['a', 'c', 'e', 'f', 'b', 'd', 'g'])
  assert.deepEqual(ids(model.previewItems(long)), ['a', 'c', 'e'])
  assert.ok(model.previewItems(long).length < long.items.length)
  assert.deepEqual(ids(model.previewItems(five)), ['h', 'i', 'j'])
  for (const size of [3, 4]) {
    const sample = todo('sample', five.items.slice(0, size))
    assert.equal(model.previewItems(sample).length, 3)
    assert.equal(sample.items.length > PREVIEW_LIMIT, size === 4)
  }
})

test('the creator line names me, the other person, or a missing creator', () => {
  const mine = { ...todo('mine', []), ownerId: owner.id }
  const theirs = { ...todo('theirs', [], [owner, collaborator]), ownerId: collaborator.id,
    creator: { id: collaborator.id, name: '对方' } }
  const unknown = { ...todo('unknown', [], [owner, collaborator]), ownerId: null }
  const fromCreator = { ...todo('from-creator', [], [owner, collaborator]), ownerId: undefined,
    creator: { id: owner.id, name: '我的资料' } }
  const fromMembers = { ...todo('from-members', [], [owner, collaborator]), ownerId: collaborator.id }
  const { model } = setup([mine, theirs, unknown, fromCreator, fromMembers])
  assert.equal(model.creatorId(mine), owner.id)
  assert.equal(model.isMine(mine), true)
  assert.equal(model.creatorName(mine), '我')
  assert.equal(model.isMine(theirs), false)
  assert.equal(model.creatorName(theirs), '对方')
  assert.equal(model.creatorId(unknown), undefined)
  assert.equal(model.isMine(unknown), false)
  assert.equal(model.creatorName(unknown), '创建者')
  // ownerId 缺失时回落到契约里的 creator。
  assert.equal(model.creatorId(fromCreator), owner.id)
  assert.equal(model.isMine(fromCreator), true)
  assert.equal(model.creatorName(fromCreator), '我')
  assert.equal(model.ownerMember(fromMembers).id, collaborator.id)
  assert.equal(model.creatorName(fromMembers), 'Collaborator')
})

test('a legacy list without owner information follows the iOS rule on every surface', () => {
  const solo = { ...todo('solo', []), ownerId: undefined }
  const { model } = setup([solo])
  assert.equal(model.ownerMember(solo), undefined)
  assert.equal(model.isMine(solo), false)
  assert.equal(model.creatorName(solo), '创建者')
  // iOS excludes the creator by `ownerId ?? creator?.id`, so a list that carries
  // neither counts its only member as a collaborator. The label keeps the total.
  assert.deepEqual(ids(model.collaborators(solo)), [owner.id])
  assert.equal(model.collaboratorLabel(solo), '协作成员：Owner，共 1 人')
})

test('archiving a list that is gone locally still records the origin and reports the notice', async () => {
  const { model, repo, server } = setup([{ ...todo('gone', [], [owner, collaborator]) }])
  const origins = new Map()
  repo.archiveOrigin = (id) => origins.get(id) ?? ''
  repo.setArchiveOrigin = (id, tab) => origins.set(id, tab)
  let requests = 0
  repo.setArchived = async (id, archived) => { requests++; return { archivedByMe: archived } }
  const target = model.todos[0]
  // The list vanished from the local board before the long-press panel acted.
  server.length = 0
  model.todos = []
  model.filter = '协作'
  await model.archive(target)
  assert.equal(requests, 1)
  assert.equal(origins.get('gone'), '协作')
  assert.equal(model.notice, '已归档')
  assert.deepEqual(model.todos, [])
})

test('unarchiving a list that is gone locally falls back to 全部 and clears the origin', async () => {
  const { model, repo, server } = setup([{ ...todo('gone', [], [owner, collaborator]), archivedByMe: true }])
  const origins = new Map([['gone', '协作']])
  repo.archiveOrigin = (id) => origins.get(id) ?? ''
  repo.setArchiveOrigin = (id, tab) => origins.set(id, tab)
  repo.setArchived = async (id, archived) => ({ archivedByMe: archived })
  const target = model.todos[0]
  server.length = 0
  model.todos = []
  model.filter = '归档'
  model.open('gone')
  await model.archive(target)
  assert.equal(model.filter, '全部')
  assert.equal(origins.get('gone'), '')
  assert.equal(model.notice, '已取消归档')
  assert.equal(model.selected, '')
  assert.equal(model.page, 'board')
})

test('a 401 on a collaboration request ends the session', async () => {
  const { model, repo } = setup([todo('shared', [], [owner, collaborator])])
  repo.setArchived = async () => { throw new ServiceError(401, 'unauthorized') }
  await model.archive(model.rows()[0])
  assert.equal(model.page, 'auth')
  assert.equal(repo.session, undefined)
  assert.deepEqual(model.todos, [])
  assert.equal(model.error, '请重新登录')
})

test('deleting a list clears its archive origin', async () => {
  const { model, repo, server, posts } = setup([todo('personal', [])])
  const origins = new Map([['personal', '个人']])
  repo.archiveOrigin = (id) => origins.get(id) ?? ''
  repo.setArchiveOrigin = (id, tab) => origins.set(id, tab)
  repo.post = async (url, body) => { posts.push({ url, body }); return {} }
  server.length = 0
  await model.delete(model.rows()[0])
  assert.deepEqual(posts.map((post) => post.url), ['/todos/personal/delete'])
  assert.equal(origins.get('personal'), '')
  assert.deepEqual(ids(model.rows()), [])
  assert.equal(model.page, 'board')
})

test('removing a member clears the archive origin only for my own removal', async () => {
  const { model, repo, posts } = setup([todo('shared', [], [owner, collaborator])])
  const origins = new Map([['shared', '协作']])
  repo.archiveOrigin = (id) => origins.get(id) ?? ''
  repo.setArchiveOrigin = (id, tab) => origins.set(id, tab)
  repo.post = async (url, body) => { posts.push({ url, body }); return {} }
  model.open('shared')
  await model.removeMember(collaborator.id)
  assert.equal(origins.get('shared'), '协作')
  await model.removeMember(owner.id)
  assert.equal(origins.get('shared'), '')
  assert.deepEqual(posts.map((post) => [post.url, post.body.userId]), [
    ['/todos/shared/remove-member', collaborator.id],
    ['/todos/shared/remove-member', owner.id]
  ])
})

test('history follows the snapshot while expanded, falls back on failure and drops on removal', async () => {
  const first = { id: '1', actorId: owner.id, actorName: owner.name, at: 1, action: 'check' }
  const last = { ...first, id: '2', at: 2, action: 'uncheck' }
  const row = { ...item('x', false), recordCount: 2, lastRecord: last }
  const { model, server, repo } = setup([todo('list', [row])])
  model.open('list')
  let calls = 0
  let records = [first, last]
  repo.getRecords = async (id, key) => {
    assert.deepEqual([id, key], ['list', 'x'])
    calls++
    if (calls === 2) throw new ServiceError(503, 'unavailable')
    return records
  }
  assert.equal(model.historyLabel(row), '还有 1 条 · 展开')
  assert.deepEqual(model.recordRows(row), [last])
  assert.equal(calls, 0)
  await model.toggleHistory(row)
  assert.deepEqual(model.recordRows(row), [last, first])
  await model.refresh()
  assert.equal(calls, 1)
  const latest = { ...first, id: '3', at: 3 }
  server[0].items[0] = { ...row, done: true, recordCount: 3, lastRecord: latest }
  await model.refresh()
  await setImmediate()
  const next = model.current().items[0]
  assert.equal(model.historyLabel(next), '加载失败 · 重试')
  assert.deepEqual(model.recordRows(next), [latest])
  records = [first, last, latest]
  await model.toggleHistory(next)
  assert.deepEqual(ids(model.recordRows(next)), ['3', '2', '1'])
  server[0].members[0].name = 'Renamed'
  await model.refresh()
  assert.equal(calls, 4)
  server[0].items = []
  await model.refresh()
  assert.equal(model.history(row), undefined)
})

test('late history cannot undo collapse or logout, and 401 ends a session', async () => {
  const row = { ...item('x', false), recordCount: 2 }
  const { model, repo } = setup([todo('list', [row])])
  model.open('list')
  let respond
  repo.getRecords = () => new Promise(resolve => { respond = resolve })
  const pending = model.toggleHistory(row)
  assert.equal(model.historyLabel(row), '加载中…')
  await model.toggleHistory(row)
  respond([])
  await pending
  assert.equal(model.history(row), undefined)
  repo.getRecords = async () => { throw new ServiceError(401, '请重新登录') }
  await model.toggleHistory(row)
  assert.equal(model.page, 'auth')
  assert.equal(model.history(row), undefined)
})

test('restoring an unsent draft reacquires the lease before editing and compares versions', async () => {
  const { model, repo } = setup([todo('list', [item('x', false)])])
  repo.draft = () => ({ todoId: 'list', itemId: 'x', text: 'draft', version: 0, lease: 'stale', requestId: 'id', pending: false })
  model.open('list')
  await model.resume()
  assert.equal(model.draft.lease, 'lease')
  assert.equal(model.conflict, 'x')
  assert.equal(model.editingText, 'draft')
})

test('record labels use local days and unknown action fallback', () => {
  const { actionLabel, recordTime } = modelModule
  assert.equal(actionLabel({ action: 'other' }), '操作')
  const at = new Date(2026, 0, 1, 1, 2).getTime()
  assert.equal(recordTime(at, new Date(at)), '今天 01:02')
  assert.equal(recordTime(at, new Date(2026, 0, 2)), '01-01 01:02')
  assert.equal(recordTime(at, new Date(2027, 0, 2)), '2026-01-01 01:02')
})
