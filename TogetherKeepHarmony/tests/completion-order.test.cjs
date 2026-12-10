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
const { TodoListModel } = loadModelModule('presentation/TodoListModel.ets', {
  '@kit.ArkTS': { util: { generateRandomUUID: randomUUID } },
  '../domain/TodoRepository': repository
})

const owner = { id: 'owner', name: 'Owner' }
const collaborator = { id: 'collaborator', name: 'Collaborator' }
const item = (id, done) => ({ id, done, text: id, version: 1 })
const todo = (id, items, members = [owner]) => ({ id, items, members, ownerId: owner.id, title: id, lock: null })
const ids = (entries) => entries.map(({ id }) => id)

function setup(todos, incoming = []) {
  const server = structuredClone(todos)
  const posts = []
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
    post: async (url, body) => {
      posts.push({ url, body })
      const [, , todoId, action] = url.split('/')
      const entry = server.find(({ id }) => id === todoId)
      if (action === 'lock') return { lease: 'lease', todo: structuredClone(entry) }
      assert.equal(action, 'check')
      entry.items.find(({ id }) => id === body.itemId).done = body.done
      return {}
    }
  }
  return { model: new TodoListModel(repo), server, posts, writes, repo }
}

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
  assert.equal(model.creator(entry).name, '创建者资料')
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
  await model.createOrJoin('selected title', false)
  assert.equal(model.page, 'create')
  assert.equal(model.error, '部分协作人不可用')
  assert.deepEqual(ids(model.invitees), [recent.id])
  assert.equal(server.length, 0)
  await model.createOrJoin('selected title', false)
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
  model.navigate('member-pick')
  await model.sendInvitation(collaborator)
  assert.equal(model.error, '成员已满')
  assert.equal(model.page, 'member-pick')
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
