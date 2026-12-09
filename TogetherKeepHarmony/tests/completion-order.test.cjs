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

const { TodoListModel } = loadModelModule('presentation/TodoListModel.ets', {
  '@kit.ArkTS': { util: { generateRandomUUID: randomUUID } },
  '../domain/TodoRepository': loadModelModule('domain/TodoRepository.ets')
})

const owner = { id: 'owner', name: 'Owner' }
const collaborator = { id: 'collaborator', name: 'Collaborator' }
const item = (id, done) => ({ id, done, text: id, version: 1 })
const todo = (id, items, members = [owner]) => ({ id, items, members, ownerId: owner.id, title: id, lock: null })
const ids = (entries) => entries.map(({ id }) => id)

function setup(todos) {
  const server = structuredClone(todos)
  const posts = []
  const writes = []
  const repo = {
    endpoint: 'mock',
    session: { user: owner },
    viewMode: () => 'cards',
    loadCache: () => structuredClone(server),
    getState: async () => ({ user: owner, todos: structuredClone(server) }),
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
  return { model: new TodoListModel(repo), server, posts, writes }
}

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
