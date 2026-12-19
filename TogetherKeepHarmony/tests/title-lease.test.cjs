const assert = require('node:assert/strict')
const { spawn } = require('node:child_process')
const { randomUUID } = require('node:crypto')
const { once } = require('node:events')
const { mkdtempSync, readFileSync, rmSync } = require('node:fs')
const { tmpdir } = require('node:os')
const path = require('node:path')
const { createInterface } = require('node:readline')
const { setTimeout: delay } = require('node:timers/promises')
const test = require('node:test')

const sdk = process.env.DEVECO_SDK_HOME || '/Applications/DevEco-Studio.app/Contents/sdk'
const service = process.env.TOGETHERKEEP_SERVICE
const todoIntegration = { skip: !service && 'Set TOGETHERKEEP_SERVICE to the candidate server.py' }
const profileIntegration = { skip: !(service && process.env.TOGETHERKEEP_PROFILE_TEST) &&
  'Set TOGETHERKEEP_SERVICE and TOGETHERKEEP_PROFILE_TEST for a service with the profile contract' }
const ts = require(path.join(sdk, 'default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'))
const feature = path.join(__dirname, '../entry/src/main/ets/features/todos')

function loadModule(file, imports = {}) {
  const source = readFileSync(path.join(feature, file), 'utf8')
  const { outputText } = ts.transpileModule(source, {
    compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS, experimentalDecorators: true }
  })
  const exports = {}
  // Adapt ArkUI observation and the system UUID generator for the Node host.
  new Function('exports', 'require', 'ObservedV2', 'Trace', outputText)(exports, (name) => {
    assert.ok(Object.hasOwn(imports, name), name)
    return imports[name]
  }, () => {}, () => {})
  return exports
}

const domain = loadModule('domain/TodoRepository.ets')
const { TodoListModel } = loadModule('presentation/TodoListModel.ets', {
  '@kit.ArkTS': { util: { generateRandomUUID: randomUUID } },
  '../domain/TodoRepository': domain
})

async function setup(t) {
  const directory = mkdtempSync(path.join(tmpdir(), 'togetherkeep-title-lease-'))
  const python = process.env.PYTHON || (process.platform === 'win32' ? 'python' : 'python3')
  const child = spawn(python, ['-u', service,
    '--port', '0', '--db', path.join(directory, 'test.sqlite3')], {
    stdio: ['ignore', 'pipe', 'ignore'], windowsHide: true
  })
  const closed = once(child, 'close')
  const lines = createInterface({ input: child.stdout })
  t.after(async () => {
    lines.close()
    child.kill()
    await closed.catch(() => {})
    rmSync(directory, { recursive: true, force: true })
  })
  const [line] = await Promise.race([
    once(lines, 'line'),
    closed.then(([code]) => { throw new Error('Test service exited with code ' + code) })
  ])
  const endpoint = line.match(/http:\/\/127\.0\.0\.1:\d+/)?.[0]
  assert.ok(endpoint, line)

  async function connect(username) {
    const drafts = new Map()
    let cache = []
    const posts = []
    const repo = {
      endpoint, session: undefined, dropTitleReply: '', legacy: false,
      viewMode: () => 'cards',
      loadCache: () => structuredClone(cache),
      storeCache: (todos) => { cache = structuredClone(todos) },
      getState: async () => {
        const state = await repo.post('/state')
        if (repo.legacy) for (const todo of state.todos) delete todo.titleVersion
        return state
      },
      draft: (id, title = false) => structuredClone(drafts.get(id + ':' + title)),
      storeDraft: (draft) => drafts.set(draft.todoId + ':' + (draft.itemId === domain.TITLE_DRAFT_KEY), structuredClone(draft)),
      discardDraft: (id, title = false) => drafts.delete(id + ':' + title),
      forgetSession: () => { repo.session = undefined },
      getProfile: () => repo.post('/me'),
      getMemberProfile: (id) => repo.post('/users/' + encodeURIComponent(id) + '/profile'),
      updateProfile: (update) => repo.post('/me', update, 'PATCH'),
      previewInvite: (code) => repo.post('/invites/preview', { code }),
      async post(route, body, method = body === undefined ? 'GET' : 'POST') {
        if (body !== undefined) posts.push({ route, body: structuredClone(body) })
        const loss = route.endsWith('/edit-title') ? repo.dropTitleReply : ''
        if (loss) repo.dropTitleReply = ''
        if (loss === 'before') throw new Error('simulated request timeout')
        const response = await fetch(endpoint + route, {
          method,
          body: JSON.stringify(body),
          headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + (repo.session?.token || '') }
        })
        const result = await response.json()
        if (!response.ok) throw new domain.ServiceError(response.status, result.error)
        if (loss === 'after') throw new Error('simulated response timeout')
        if (repo.legacy && route.endsWith('/lock')) delete result.todo.titleVersion
        return result
      }
    }
    repo.session = await repo.post('/register', { username, password: 'test-password' })
    return { repo, model: new TodoListModel(repo), posts }
  }

  const owner = await connect('Owner')
  const peer = await connect('Peer')
  await owner.model.create('Original')
  const id = owner.model.current().id
  const route = '/todos/' + id + '/'
  await owner.model.invite()
  peer.model.openJoin()
  peer.model.joinCode = owner.model.code
  await peer.model.previewInvite()
  assert.equal(peer.model.page, 'code-preview')
  await peer.model.joinPreviewed()
  assert.equal(peer.model.page, 'detail')
  assert.equal(peer.model.current().id, id)
  return { owner, peer, id, route }
}

function lastTitleRequest(client, route) {
  return client.posts.filter((post) => post.route === route + 'edit-title').at(-1).body
}

test('查看邀请 previews without consuming the code, 拒绝邀请 sends nothing, and 仅加入这张清单 joins once', todoIntegration, async (t) => {
  const { owner, peer } = await setup(t)
  await owner.model.create('Second')
  await owner.model.invite()
  const code = owner.model.code
  // The peer joined the first list in setup; only joins made below count.
  const joined = peer.posts.filter((post) => post.route === '/join').length
  const joins = () => peer.posts.filter((post) => post.route === '/join').slice(joined)

  peer.model.openJoin()
  assert.equal(peer.model.joinCode, '')
  peer.model.joinCode = ' ' + code.toLowerCase() + ' '
  await peer.model.previewInvite()
  assert.equal(peer.model.page, 'code-preview')
  assert.equal(peer.model.error, '')
  assert.equal(peer.model.codePreview.kind, 'directCode')
  assert.deepEqual(peer.model.codePreview.todo, { id: owner.model.current().id, title: 'Second' })
  assert.equal(peer.model.codePreview.inviter.name, 'Owner')
  assert.equal(peer.model.codePreview.scope, 'single')
  assert.equal(peer.model.codePreview.alreadyMember, false)
  assert.equal(typeof peer.model.codePreview.expiresAt, 'number')
  assert.deepEqual(joins(), [])

  // Back keeps the typed code; checking it again still works, so nothing was consumed.
  assert.equal(peer.model.back(), true)
  assert.equal(peer.model.page, 'join')
  assert.equal(peer.model.joinCode, ' ' + code.toLowerCase() + ' ')
  assert.equal(peer.model.codePreview, undefined)
  await peer.model.previewInvite()
  assert.equal(peer.model.page, 'code-preview')

  await peer.model.back()
  peer.model.joinCode = 'FFFFFFFFFFFFFFFF'
  await peer.model.previewInvite()
  assert.equal(peer.model.page, 'join')
  assert.equal(peer.model.error, '邀请码无效或已过期')
  assert.equal(peer.model.codePreview, undefined)

  peer.model.joinCode = code
  await peer.model.previewInvite()
  peer.model.declinePreview()
  assert.equal(peer.model.page, 'invitations')
  assert.equal(peer.model.toast, '已拒绝邀请')
  assert.equal(peer.model.codePreview, undefined)
  assert.deepEqual(joins(), [])

  peer.model.openJoin()
  peer.model.joinCode = code
  await peer.model.previewInvite()
  await peer.model.joinPreviewed()
  assert.equal(peer.model.page, 'detail')
  assert.equal(peer.model.current().title, 'Second')
  assert.deepEqual(joins(), [{ route: '/join', body: { code } }])

  // The code is used up now, and a member previewing it again is told so.
  peer.model.openJoin()
  peer.model.joinCode = code
  await peer.model.previewInvite()
  assert.equal(peer.model.page, 'join')
  assert.equal(peer.model.error, '邀请码无效或已过期')
})

test('a first invite or code makes a list standalone for good', todoIntegration, async (t) => {
  const { owner, peer, id } = await setup(t)
  await owner.model.refresh()
  assert.equal(owner.model.current().id, id)
  assert.equal(owner.model.current().scopeKind, 'standalone')
  assert.equal(owner.model.shared(owner.model.current()), true)

  await owner.model.create('Fresh')
  assert.equal(owner.model.current().scopeKind, 'personal')
  assert.equal(owner.model.shared(owner.model.current()), false)
  assert.equal(owner.model.current().members.length, 1)
  await owner.model.invite()
  assert.equal(owner.model.current().scopeKind, 'standalone')
  assert.equal(owner.model.shared(owner.model.current()), true)
  assert.equal(owner.model.current().members.length, 1)

  peer.model.openJoin()
  peer.model.joinCode = owner.model.code
  await peer.model.previewInvite()
  await peer.model.joinPreviewed()
  await owner.model.refresh()
  assert.equal(owner.model.current().members.length, 2)
  await owner.model.removeMember(peer.repo.session.user.id)
  assert.equal(owner.model.current().members.length, 1)
  assert.equal(owner.model.current().scopeKind, 'standalone')
  assert.equal(owner.model.shared(owner.model.current()), true)
  assert.equal(owner.model.filter, '全部')
})

test('leaving after an unsent save immediately releases the lease and keeps a fenced replay', todoIntegration, async (t) => {
  const { owner, peer, id, route } = await setup(t)
  await owner.model.editTitle()
  owner.model.changeText('Unsent title')
  owner.repo.dropTitleReply = 'before'
  await owner.model.save()
  const original = lastTitleRequest(owner, route)
  const pending = owner.repo.draft(id, true)
  assert.equal(pending.pending, true)
  assert.equal((await peer.repo.getState()).todos[0].lock.name, 'Owner')

  await owner.model.leaveDraft(false)
  assert.equal(owner.model.page, 'detail')
  assert.deepEqual(owner.repo.draft(id, true), pending)
  await peer.model.editTitle()
  assert.equal(peer.model.page, 'editor')
  peer.model.changeText('New title')
  await peer.model.save()

  await owner.model.editTitle()
  await owner.model.save()
  assert.deepEqual(lastTitleRequest(owner, route), original)
  assert.equal(owner.model.conflict, 'New title')
  assert.equal(owner.model.editingText, 'Unsent title')
  assert.equal((await peer.repo.getState()).todos[0].title, 'New title')
  await owner.model.leaveDraft(false)
})

test('a lost successful response replays the exact request and leaves the new session lease active', todoIntegration, async (t) => {
  const { owner, peer, id, route } = await setup(t)
  await owner.model.editTitle()
  owner.model.changeText('Committed title')
  owner.repo.dropTitleReply = 'after'
  await owner.model.save()
  const original = lastTitleRequest(owner, route)
  const pending = owner.repo.draft(id, true)
  assert.equal(pending.pending, true)
  await peer.model.editTitle()
  const peerLease = peer.model.draft.lease

  await owner.model.leaveDraft(false)
  assert.deepEqual(owner.repo.draft(id, true), pending)
  assert.deepEqual(owner.posts.at(-1), { route: route + 'unlock', body: { lease: original.lease } })
  assert.equal((await peer.repo.getState()).todos[0].lock.mine, true)

  await owner.model.editTitle()
  await owner.model.save()
  assert.deepEqual(lastTitleRequest(owner, route), original)
  assert.equal(owner.repo.draft(id, true), undefined)
  assert.equal(owner.model.page, 'detail')
  const current = (await peer.repo.getState()).todos[0]
  assert.equal(current.title, 'Committed title')
  assert.equal(current.titleVersion, original.version + 1)
  assert.equal(current.lock.mine, true)
  await peer.repo.post(route + 'renew', { lease: peerLease })
  await peer.model.leaveDraft(true)
})

test('a lock reply without titleVersion releases its lease on both opening and recovery', todoIntegration, async (t) => {
  const { owner, peer, id, route } = await setup(t)
  assert.equal(owner.model.current().titleVersion, 1)
  owner.repo.legacy = true
  await owner.model.editTitle()
  assert.equal(owner.model.page, 'detail')
  assert.equal(owner.repo.draft(id, true), undefined)
  assert.equal(owner.model.current().titleVersion, undefined)
  assert.match(owner.model.error, /不支持编辑标题/)
  assert.equal((await peer.repo.getState()).todos[0].lock, null)

  owner.repo.legacy = false
  await owner.model.editTitle()
  owner.model.changeText('Draft during rollback')
  const previous = owner.repo.draft(id, true)
  await owner.repo.post(route + 'unlock', { lease: previous.lease })
  owner.repo.legacy = true
  await owner.model.save()
  assert.match(owner.model.error, /不支持编辑标题/)
  assert.deepEqual(owner.repo.draft(id, true), { ...previous, lease: '' })
  assert.equal((await peer.repo.getState()).todos[0].lock, null)
})

test('one session edits the title and the other can take over after cancellation', todoIntegration, async (t) => {
  const { owner, peer } = await setup(t)
  await Promise.all([owner.model.editTitle(), peer.model.editTitle()])
  const [first, second] = owner.model.page === 'editor' ? [owner, peer] : [peer, owner]
  assert.equal(first.model.page, 'editor')
  assert.equal(second.model.page, 'detail')
  assert.match(second.model.error, /正在编辑/)
  await first.model.leaveDraft(true)
  await second.model.editTitle()
  assert.equal(second.model.page, 'editor')
  second.model.changeText('Second session')
  await second.model.save()
  assert.equal((await first.repo.getState()).todos[0].title, 'Second session')
  assert.equal((await first.repo.getState()).todos[0].lock, null)
})

test('deletion uses the creator of each record', todoIntegration, async (t) => {
  const { owner, peer, route } = await setup(t)
  await peer.model.start()
  peer.model.changeText('Peer entry')
  await peer.model.save()
  const todo = peer.model.current()
  const record = todo.items[0]
  assert.equal(peer.model.ownerMember(todo)?.name, 'Owner')
  assert.equal(peer.model.canDelete(record.creatorId), true)
  assert.equal(owner.model.canDelete(record.creatorId), false)
  await owner.model.delete(todo, record)
  assert.equal((await owner.repo.getState()).todos[0].items.length, 1)
  await assert.rejects(owner.repo.post(route + 'delete-item',
    { itemId: record.id, requestId: randomUUID() }), { status: 403 })
  await assert.rejects(peer.repo.post(route + 'delete', { requestId: randomUUID() }), { status: 403 })
  await peer.model.delete(todo, record)
  assert.deepEqual(peer.model.current().items, [])
  await owner.model.delete(todo)
  assert.deepEqual((await peer.repo.getState()).todos, [])
})

test('profile edits are committed only on success and survive login', profileIntegration, async (t) => {
  const { owner, peer } = await setup(t)
  const { model, repo, posts } = owner
  await model.openAccount()
  const original = structuredClone(model.profile)
  assert.equal(original.name, 'Owner')
  assert.equal(original.avatar, null)
  assert.equal(original.gender, null)
  assert.equal(model.page, 'profile')
  model.profileName = 'Discarded'
  model.cancelProfile()
  assert.deepEqual(model.profile, original)
  assert.equal(posts.some((post) => post.route === '/me'), false)

  assert.equal(model.page, 'board')
  await model.openAccount()
  model.profileName = 'Updated'
  model.profileGender = 'female'
  model.profileAvatar = 'data:image/png;base64,invalid'
  await model.saveProfile()
  assert.equal(model.page, 'profile')
  assert.notEqual(model.error, '')
  assert.deepEqual(model.profile, original)
  assert.deepEqual((await repo.getProfile()).user, original)

  const avatar = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRNgAAAAASUVORK5CYII='
  model.profileAvatar = avatar
  await model.saveProfile()
  const updated = { id: original.id, name: 'Updated', avatar, gender: 'female' }
  assert.equal(model.page, 'board', model.error)
  assert.deepEqual(model.profile, updated)
  await assert.rejects(peer.repo.updateProfile({ userId: original.id, name: 'Overwrite' }), { status: 400 })
  await model.logout()
  assert.equal(model.profile, undefined)
  repo.session = await repo.post('/login', { username: 'Owner', password: 'test-password' })
  const relogged = new TodoListModel(repo)
  await relogged.openAccount()
  assert.deepEqual(relogged.profile, updated)
})

test('profile replies are ignored after switching members, logging out, or losing the last relationship', async () => {
  const member = { id: 'peer', name: 'Peer' }
  const other = { id: 'other', name: 'Other' }
  const user = { id: 'owner', name: 'Owner' }
  const todo = { id: 'todo', title: 'Shared', ownerId: user.id, members: [user, member, other], items: [], lock: null }
  const requests = new Map()
  let todos = [todo]
  const repo = {
    session: { token: 'first', user },
    viewMode: () => 'cards',
    loadCache: () => [todo],
    storeCache: () => {},
    forgetSession: () => { repo.session = undefined },
    post: async () => ({}),
    getState: async () => ({ user, todos }),
    getMemberProfile: (id) => new Promise((resolve) => requests.set(id, resolve))
  }
  const result = (member) => ({ user: { ...member, avatar: null, gender: null } })
  const model = new TodoListModel(repo)
  model.navigate('members')
  const stale = model.openMemberProfile(member)
  const latest = model.openMemberProfile(other)
  requests.get(other.id)(result(other))
  await latest
  requests.get(member.id)(result(member))
  await stale
  assert.equal(model.memberProfile.id, other.id)

  const beforeLogout = model.loadMemberProfile()
  await model.logout()
  repo.session = { token: 'second', user: other }
  requests.get(other.id)(result(other))
  await beforeLogout
  assert.equal(model.memberProfile, undefined)

  const viewer = new TodoListModel(repo)
  viewer.navigate('members')
  const authorizedBeforeRevocation = viewer.openMemberProfile(member)
  todos = []
  await viewer.refresh()
  assert.equal(viewer.memberProfileError, '资料不存在')
  requests.get(member.id)(result(member))
  await authorizedBeforeRevocation
  assert.equal(viewer.memberProfile, undefined)
  assert.equal(viewer.memberProfileError, '资料不存在')
})

test('collaborator profile observes live shared Todos and rejects writes', profileIntegration, async (t) => {
  const { owner, peer, id, route } = await setup(t)
  const avatar = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRNgAAAAASUVORK5CYII='
  const member = owner.repo.session.user
  const profile = { id: member.id, name: 'Owner display name', avatar, gender: 'other' }
  await owner.repo.updateProfile({ name: profile.name, avatar, gender: profile.gender })
  await peer.model.openMemberProfile(member)
  assert.deepEqual(peer.model.memberProfile, profile)
  const updated = { ...profile, gender: null }
  await owner.repo.updateProfile({ gender: null })
  await peer.model.loadMemberProfile()
  assert.deepEqual(peer.model.memberProfile, updated)

  const endpoint = owner.repo.endpoint
  const path = '/users/' + member.id + '/profile'
  const token = peer.repo.session.token
  async function check(path, token, status, method = 'GET') {
    const response = await fetch(endpoint + path, {
      method,
      headers: token ? { Authorization: 'Bearer ' + token, 'Content-Type': 'application/json' } : {},
      body: method === 'GET' ? undefined : JSON.stringify({ name: 'Forbidden' })
    })
    assert.equal(response.status, status)
    assert.equal(response.headers.get('cache-control'), 'no-store')
    const data = await response.json()
    if (status === 404 && method === 'GET') assert.deepEqual(data, { error: '资料不存在' })
    if (status === 401) assert.deepEqual(data, { error: '请重新登录' })
  }
  await check(path, token, 200)
  await check(path, '', 401)
  await check(path, 'invalid-token', 401)
  await check('/users/' + randomUUID() + '/profile', token, 404)
  await check(path, token, 404, 'PATCH')
  await check(path, token, 404, 'POST')
  assert.deepEqual((await owner.repo.getProfile()).user, updated)

  await owner.model.create('Still shared')
  const secondId = owner.model.current().id
  await owner.model.invite()
  await peer.repo.post('/join', { code: owner.model.code })
  await owner.repo.post(route + 'remove-member', { userId: peer.repo.session.user.id })
  assert.equal(peer.model.selected, id)
  await peer.model.refresh()
  assert.equal(peer.model.page, 'member-profile')
  await peer.model.loadMemberProfile()
  assert.deepEqual(peer.model.memberProfile, updated)

  await owner.repo.post('/todos/' + secondId + '/remove-member', { userId: peer.repo.session.user.id })
  peer.model.foreground(true)
  t.after(() => peer.model.foreground(false))
  const deadline = Date.now() + 3000
  while (peer.model.memberProfile && Date.now() < deadline) await delay(25)
  assert.equal(peer.model.memberProfile, undefined)
  assert.equal(peer.model.memberProfileError, '资料不存在')
  peer.model.foreground(false)
  await peer.model.loadMemberProfile()
  assert.equal(peer.model.memberProfileError, '资料不存在')
  await check(path, token, 404)
  await peer.repo.post('/logout', {})
  await peer.model.loadMemberProfile()
  assert.equal(peer.model.page, 'auth')
  assert.equal(peer.model.memberProfile, undefined)
})
