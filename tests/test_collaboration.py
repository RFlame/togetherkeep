"""Exercise the real HTTP API with independent login sessions and SQLite."""
import concurrent.futures
import contextlib
import json
import sqlite3
import sys
import tempfile
import threading
import time
import unittest
from pathlib import Path
from unittest.mock import patch
from urllib.error import HTTPError
from urllib.request import Request, urlopen

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'service'))
from server import Database, Handler, SCHEMA, ThreadingHTTPServer


class QuietHandler(Handler):
    def log_message(self, *args):
        pass


class CollaborationAPI(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.server = ThreadingHTTPServer(('127.0.0.1', 0), QuietHandler)
        self.server.store = Database(Path(self.temp.name) / 'test.sqlite3')
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()
        self.addCleanup(self.stop)
        self.address = 'http://127.0.0.1:' + str(self.server.server_port)
        self.owner = self.ok('/register', {'username': '林夏', 'password': 'sample-1'})['token']
        peer = self.ok('/register', {'username': '周宁', 'password': 'sample-2'})
        self.peer, self.peer_id = peer['token'], peer['user']['id']
        self.todo = self.ok('/todos', {'title': '周末采购'}, self.owner)['id']
        self.base = '/todos/' + self.todo + '/'
        self.item = self.ok(self.base + 'items', {'text': '买牛奶\n买两盒', 'requestId': 'new-1'}, self.owner)['id']

    def stop(self):
        self.server.shutdown()
        self.thread.join()
        self.server.server_close()

    def call(self, path, body=None, token=''):
        data = json.dumps(body).encode() if body is not None else None
        req = Request(self.address + path, data=data, headers={'Content-Type': 'application/json',
                                                               'Authorization': 'Bearer ' + token})
        try:
            response = urlopen(req, timeout=10)
        except HTTPError as exc:
            response = exc
        with contextlib.closing(response):
            return response.code, json.load(response)

    def ok(self, path, body=None, token=''):
        code, response = self.call(path, body, token)
        self.assertEqual(code, 200, (path, response))
        return response

    def share(self):
        code = self.ok(self.base + 'invite', {}, self.owner)['code']
        self.assertRegex(code, r'\A[0-9A-F]{16}\Z')  # All three QR readers accept this code format.
        self.assertEqual(self.ok('/join', {'code': code.lower()}, self.peer)['id'], self.todo)
        return code

    def test_expired_invite_cannot_grant_membership(self):
        code = self.ok(self.base + 'invite', {}, self.owner)['code']
        with contextlib.closing(self.server.store.connect()) as db, db:
            db.execute('UPDATE invitations SET until=0 WHERE todo=?', (self.todo,))
        self.assertEqual(self.call('/join', {'code': code}, self.peer)[0], 404)
        self.assertEqual(self.ok('/state', token=self.peer)['todos'], [])

    def test_private_invite_and_revocation(self):
        self.assertEqual(self.call('/state')[0], 401)
        self.assertEqual(self.ok('/state', token=self.peer)['todos'], [])
        self.assertEqual(self.call(self.base + 'lock', {}, self.peer)[0], 403)
        code = self.share()
        self.assertEqual(self.call('/join', {'code': code}, self.peer)[0], 404)
        self.assertEqual(self.call(self.base + 'invite', {}, self.peer)[0], 403)
        self.ok(self.base + 'lock', {}, self.peer)
        self.ok(self.base + 'remove-member', {'userId': self.peer_id}, self.owner)
        self.assertEqual(self.ok('/state', token=self.peer)['todos'], [])
        self.assertEqual(self.call(self.base + 'check', {'itemId': self.item, 'done': True}, self.peer)[0], 403)
        self.assertIsNone(self.ok('/state', token=self.owner)['todos'][0]['lock'])

    def test_racing_devices_and_other_todo(self):
        self.share()
        same_account = self.ok('/login', {'username': '林夏', 'password': 'sample-1'})['token']
        devices = [self.owner, self.peer, same_account]
        ready = threading.Barrier(len(devices))
        def acquire(token):
            ready.wait()
            return self.call(self.base + 'lock', {}, token)
        with concurrent.futures.ThreadPoolExecutor(max_workers=len(devices)) as pool:
            outcomes = list(pool.map(acquire, devices))
        self.assertEqual(sorted(code for code, _ in outcomes), [200, 423, 423])
        index = next(i for i, result in enumerate(outcomes) if result[0] == 200)
        winner, loser = devices[index], devices[(index + 1) % 3]
        lease = outcomes[index][1]['lease']
        for token in devices:
            visible = self.ok('/state', token=token)['todos'][0]
            self.assertEqual(visible['lock']['mine'], token == winner)
            self.assertNotIn('lease', visible['lock'])
        self.assertEqual(self.call(self.base + 'renew', {'lease': lease}, loser)[0], 409)
        self.assertEqual(self.call(self.base + 'check', {'itemId': self.item, 'done': True}, loser)[0], 423)
        self.assertEqual(self.call(self.base + 'items', {'text': '本地草稿', 'requestId': 'held'}, loser)[0], 423)
        second = self.ok('/todos', {'title': '另一张清单'}, loser)['id']
        self.ok('/todos/' + second + '/lock', {}, loser)
        self.ok(self.base + 'renew', {'lease': lease}, winner)
        self.ok(self.base + 'unlock', {'lease': lease}, winner)
        self.ok(self.base + 'check', {'itemId': self.item, 'done': True}, loser)

    def test_timeout_and_stale_draft(self):
        self.share()
        first = self.ok(self.base + 'lock', {}, self.owner)
        self.assertEqual(first['todo']['items'][0]['version'], 1)
        with contextlib.closing(self.server.store.connect()) as db, db:
            db.execute('UPDATE leases SET until=0')
        second = self.ok(self.base + 'lock', {}, self.peer)
        self.assertEqual(self.call(self.base + 'unlock', {'lease': first['lease']}, self.owner)[0], 409)
        self.assertTrue(self.ok('/state', token=self.peer)['todos'][0]['lock']['mine'])
        submitted = {'itemId': self.item, 'text': '周宁的新正文', 'version': 1,
                     'requestId': 'save-1', 'lease': second['lease']}
        self.ok(self.base + 'edit', submitted, self.peer)
        self.ok(self.base + 'edit', submitted, self.peer)
        self.assertEqual(self.call(self.base + 'unlock', {'lease': first['lease']}, self.owner)[0], 409)
        fresh = self.ok(self.base + 'lock', {}, self.owner)
        self.assertEqual(self.call(self.base + 'renew', {'lease': first['lease']}, self.owner)[0], 409)
        self.assertEqual(fresh['todo']['items'][0]['text'], '周宁的新正文')
        stale = dict(submitted, text='林夏的草稿', lease=fresh['lease'], requestId='save-2')
        self.assertEqual(self.call(self.base + 'edit', stale, self.owner)[0], 409)
        self.ok(self.base + 'edit', dict(stale, version=2), self.owner)
        final = self.ok('/state', token=self.peer)['todos'][0]
        self.assertIsNone(final['lock'])
        self.assertEqual(final['items'][0]['version'], 3)
        self.assertEqual(final['items'][0]['text'], '林夏的草稿')

    def test_retries_order_and_persistence(self):
        payload = {'text': '草莓\n一小盒', 'requestId': 'repeat'}
        with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
            replies = list(pool.map(lambda _: self.ok(self.base + 'items', payload, self.owner), range(4)))
        self.assertTrue(all(r == replies[0] for r in replies))
        self.assertEqual(self.call(self.base + 'items', dict(payload, text='其他正文'), self.owner)[0], 409)
        self.ok(self.base + 'check', {'itemId': self.item, 'done': True}, self.owner)
        self.ok(self.base + 'check', {'itemId': self.item, 'done': True}, self.owner)
        self.server.store = Database(Path(self.temp.name) / 'test.sqlite3')
        items = self.ok('/state', token=self.owner)['todos'][0]['items']
        self.assertEqual([r['text'] for r in items], ['买牛奶\n买两盒', '草莓\n一小盒'])
        self.assertEqual([r['done'] for r in items], [True, False])
        self.ok(self.base + 'lock', {}, self.owner)
        self.ok('/logout', {}, self.owner)
        self.assertEqual(self.call('/state', token=self.owner)[0], 401)
        token = self.ok('/login', {'username': '林夏', 'password': 'sample-1'})['token']
        self.assertIsNone(self.ok('/state', token=token)['todos'][0]['lock'])

    def test_creation_times_survive_collaboration_and_retries(self):
        todo_payload = {'title': '出行', 'requestId': 'create-todo'}
        item_payload = {'text': '订票', 'requestId': 'create-item'}
        now = int(time.time())
        with patch('server.time') as clock:
            clock.time.return_value = now + 0.125
            with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
                replies = list(pool.map(lambda _: self.ok('/todos', todo_payload, self.owner), range(4)))
            self.assertEqual(replies, [replies[0]] * 4)
            todo_id = replies[0]['id']
            base = '/todos/' + todo_id + '/'
            code = self.ok(base + 'invite', {}, self.owner)['code']
            self.ok('/join', {'code': code}, self.peer)
            clock.time.return_value = now + 2.5
            item = self.ok(base + 'items', item_payload, self.peer)
            clock.time.return_value = now + 3
            lock = self.ok(base + 'lock', {}, self.owner)
            self.assertEqual(lock['todo']['createdAt'], now * 1000 + 125)
            self.assertEqual(lock['todo']['items'][0]['createdAt'], now * 1000 + 2500)
            edit = {'itemId': item['id'], 'text': '订两张票', 'version': 1,
                    'requestId': 'edit-item', 'lease': lock['lease']}
            self.ok(base + 'edit', edit, self.owner)
            self.ok(base + 'check', {'itemId': item['id'], 'done': True}, self.peer)

            self.server.store = Database(self.server.store.path)
            self.assertEqual(self.ok('/todos', todo_payload, self.owner), replies[0])
            self.assertEqual(self.call('/todos', dict(todo_payload, title='不同标题'), self.owner)[0], 409)
            self.assertEqual(self.ok(base + 'items', item_payload, self.peer), item)
            self.ok(base + 'edit', edit, self.owner)
            todo = self.ok('/state', token=self.peer)['todos'][0]
            self.assertEqual(todo, self.ok('/state', token=self.owner)['todos'][0])
            self.assertEqual(todo['createdAt'], now * 1000 + 125)
            self.assertEqual(todo['items'], [{'id': item['id'], 'text': '订两张票', 'done': True,
                                             'version': 2, 'createdAt': now * 1000 + 2500, 'creatorId': self.peer_id}])

    def test_creator_deletions_are_authorized_atomic_and_replayable(self):
        self.share()
        item_payload = {'text': '协作事项', 'requestId': 'peer-item'}
        peer_item = self.ok(self.base + 'items', item_payload, self.peer)['id']
        invitation = self.ok(self.base + 'invite', {}, self.owner)['code']
        owner_item = {'itemId': self.item, 'requestId': 'delete-owner-item'}
        peer_item_request = {'itemId': peer_item, 'requestId': 'delete-peer-item'}
        todo_request = {'requestId': 'delete-todo'}
        self.assertEqual(self.call(self.base + 'delete-item', owner_item, self.peer)[0], 403)
        self.assertEqual(self.call(self.base + 'delete-item',
                                   dict(owner_item, creatorId=self.ok('/state', token=self.owner)['user']['id']),
                                   self.peer)[0], 403)
        self.assertEqual(self.call(self.base + 'delete-item', peer_item_request, self.owner)[0], 403)
        self.assertEqual(self.call(self.base + 'delete', todo_request, self.peer)[0], 403)

        lease = self.ok(self.base + 'lock', {}, self.peer)['lease']
        self.assertEqual(self.call(self.base + 'delete', todo_request, self.owner)[0], 423)
        self.assertEqual(self.call(self.base + 'delete-item', owner_item, self.owner)[0], 423)
        self.ok(self.base + 'unlock', {'lease': lease}, self.peer)
        self.ok(self.base + 'delete-item', peer_item_request, self.peer)
        self.ok(self.base + 'delete-item', peer_item_request, self.peer)
        self.assertEqual(self.call(self.base + 'delete-item', dict(peer_item_request, requestId='another-delete'), self.peer)[0], 404)
        self.assertEqual(self.ok(self.base + 'items', item_payload, self.peer)['id'], peer_item)
        self.assertEqual([i['id'] for i in self.ok('/state', token=self.owner)['todos'][0]['items']], [self.item])

        self.ok(self.base + 'lock', {}, self.owner)
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            attempts = list(pool.map(lambda _: self.ok(self.base + 'delete', todo_request, self.owner), range(2)))
        self.assertEqual(attempts, [{}, {}])
        self.server.store = Database(self.server.store.path)
        self.ok(self.base + 'delete', todo_request, self.owner)
        self.assertEqual(self.call(self.base + 'delete', todo_request, self.peer)[0], 403)
        self.assertEqual(self.call(self.base + 'delete-item', dict(owner_item, **todo_request), self.owner)[0], 409)
        for token in (self.owner, self.peer):
            self.assertEqual(self.ok('/state', token=token)['todos'], [])
        self.assertEqual(self.call('/join', {'code': invitation}, self.peer)[0], 404)
        with contextlib.closing(self.server.store.connect()) as db:
            for table in ('items', 'invitations', 'leases', 'members'):
                self.assertIsNone(db.execute(f'SELECT 1 FROM {table} WHERE todo=?', (self.todo,)).fetchone())

    def test_title_edit_uses_shared_lease_and_version(self):
        self.share()
        initial = self.ok('/state', token=self.owner)['todos'][0]
        self.assertEqual([member['name'] for member in initial['members']], ['林夏', '周宁'])
        ready = threading.Barrier(2)

        def acquire(token):
            ready.wait()
            return self.call(self.base + 'lock', {}, token)

        devices = [self.owner, self.peer]
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            attempts = list(pool.map(acquire, devices))
        self.assertEqual(sorted(code for code, _ in attempts), [200, 423])
        winner = 0 if attempts[0][0] == 200 else 1
        self.assertIn('正在编辑', attempts[1 - winner][1]['error'])
        self.ok(self.base + 'unlock', {'lease': attempts[winner][1]['lease']}, devices[winner])
        stale = self.ok(self.base + 'lock', {}, self.owner)

        with contextlib.closing(self.server.store.connect()) as db, db:
            db.execute('UPDATE leases SET until=0 WHERE todo=?', (self.todo,))
        fresh = self.ok(self.base + 'lock', {}, self.peer)
        for action in ('unlock', 'renew'):
            self.assertEqual(self.call(self.base + action, {'lease': stale['lease']}, self.owner)[0], 409)
        self.assertTrue(self.ok('/state', token=self.peer)['todos'][0]['lock']['mine'])
        edit = {'title': '新的标题', 'version': fresh['todo']['titleVersion'],
                'requestId': 'title-save', 'lease': fresh['lease']}
        self.assertEqual(self.call(self.base + 'edit-title', edit, self.owner)[0], 409)
        self.ok(self.base + 'edit-title', edit, self.peer)
        final = self.ok('/state', token=self.owner)['todos'][0]
        self.assertEqual((final['title'], final['titleVersion'], final['lock']), ('新的标题', 2, None))
        self.assertEqual(final['items'], initial['items'])
        stale_edit = dict(edit, title='过期草稿', lease=stale['lease'], requestId='stale-title')
        self.assertEqual(self.call(self.base + 'edit-title', stale_edit, self.owner)[0], 409)
        reacquired = self.ok(self.base + 'lock', {}, self.owner)
        self.assertEqual(self.call(self.base + 'edit-title', dict(stale_edit, lease=reacquired['lease']), self.owner)[0], 409)
        self.ok(self.base + 'edit-title', dict(stale_edit, title='确认后的标题', lease=reacquired['lease'], version=2), self.owner)
        self.ok(self.base + 'edit-title', edit, self.peer)
        final = self.ok('/state', token=self.peer)['todos'][0]
        self.assertEqual((final['title'], final['titleVersion']), ('确认后的标题', 3))
        self.ok(self.base + 'remove-member', {'userId': self.peer_id}, self.owner)
        self.assertEqual(self.ok('/state', token=self.peer)['todos'], [])
        self.assertEqual(self.ok('/state', token=self.owner)['todos'][0]['members'], initial['members'][:1])

    def test_migrating_legacy_records_keeps_creation_time_unknown(self):
        legacy = Path(self.temp.name) / 'legacy.sqlite3'
        with contextlib.closing(sqlite3.connect(legacy)) as db, db:
            db.executescript('''
                CREATE TABLE todos(id TEXT PRIMARY KEY, owner TEXT NOT NULL REFERENCES users(id), title TEXT NOT NULL);
                CREATE TABLE items(id TEXT PRIMARY KEY, todo TEXT NOT NULL REFERENCES todos(id), text TEXT NOT NULL,
                                   done INTEGER DEFAULT 0 NOT NULL, version INTEGER DEFAULT 1 NOT NULL);
            ''')
            db.executescript(SCHEMA)
            db.execute('ATTACH DATABASE ? AS source', (self.server.store.path,))
            for table in ('users', 'sessions', 'members', 'receipts'):
                db.execute('INSERT INTO ' + table + ' SELECT * FROM source.' + table)
            db.execute('INSERT INTO todos SELECT id,owner,title FROM source.todos')
            db.execute('INSERT INTO items SELECT id,todo,text,done,version FROM source.items')

        self.server.store = Database(legacy)
        self.share()
        old_payload = {'text': '买牛奶\n买两盒', 'requestId': 'new-1'}
        self.assertEqual(self.ok(self.base + 'items', old_payload, self.owner)['id'], self.item)
        self.ok(self.base + 'check', {'itemId': self.item, 'done': True}, self.peer)
        self.ok(self.base + 'items', {'text': '新增事项', 'requestId': 'new-2'}, self.peer)
        new_id = self.ok('/todos', {'title': '新 Todo'}, self.owner)['id']
        self.server.store = Database(legacy)
        new_todo, old_todo = self.ok('/state', token=self.owner)['todos']
        self.assertEqual([new_todo['id'], old_todo['id']], [new_id, self.todo])
        self.assertIsInstance(new_todo['createdAt'], int)
        self.assertIsNone(old_todo['createdAt'])
        self.assertEqual(old_todo['titleVersion'], 1)
        old_item, new_item = old_todo['items']
        self.assertEqual(old_item['id'], self.item)
        self.assertTrue(old_item['done'])
        self.assertIsNone(old_item['createdAt'])
        self.assertIsNone(old_item['creatorId'])
        self.assertEqual(self.call(self.base + 'delete-item', {'itemId': self.item, 'requestId': 'legacy-delete'}, self.owner)[0], 403)
        self.assertEqual(new_item['creatorId'], self.peer_id)
        self.assertIsInstance(new_item['createdAt'], int)
        self.ok(self.base + 'delete', {'requestId': 'legacy-todo-delete'}, self.owner)
