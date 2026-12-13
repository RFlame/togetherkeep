"""Exercise the real HTTP API with independent login sessions and SQLite."""
import base64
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


STATE_EXAMPLE = Path(__file__).resolve().parents[1] / 'contracts' / 'state' / 'example.json'


class QuietHandler(Handler):
    def log_message(self, *args):
        pass


class CollaborationFixture(unittest.TestCase):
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

    def call(self, path, body=None, token='', method=None):
        data = json.dumps(body).encode() if body is not None else None
        req = Request(self.address + path, data=data, method=method, headers={'Content-Type': 'application/json',
                                                               'Authorization': 'Bearer ' + token})
        try:
            response = urlopen(req, timeout=10)
        except HTTPError as exc:
            response = exc
        with contextlib.closing(response):
            if path == '/me' or path.endswith('/profile'):
                self.assertEqual(response.headers['Cache-Control'], 'no-store')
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


class CollaborationAPI(CollaborationFixture):
    def test_profile_survives_migration_logout_and_restart(self):
        self.share()
        # A pre-profile database has a valid login and membership but no profile table.
        with contextlib.closing(self.server.store.connect()) as db, db:
            db.execute('DROP TABLE user_profiles')
        self.server.store = Database(self.server.store.path)
        initial = self.ok('/me', token=self.owner)['user']
        self.assertEqual(initial, dict(self.ok('/state', token=self.owner)['user'], avatar=None, gender=None))
        self.assertEqual(self.call('/me')[0], 401)
        self.assertEqual(self.call('/me', {'name': 'Unauthenticated'}, method='PATCH')[0], 401)
        self.assertEqual(self.call('/me', {'userId': initial['id'], 'name': 'Forged'}, self.peer, 'PATCH')[0], 400)
        self.assertEqual(self.call('/users/' + initial['id'], {'name': 'Forged'}, self.peer, 'PATCH')[0], 404)
        self.assertEqual(self.ok('/me', token=self.owner)['user'], initial)

        avatar = ('data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8'
                  '/x8AAwMCAO+jVUMAAAAASUVORK5CYII=')
        changes = {'name': ' Display Name ', 'gender': 'female', 'avatar': avatar}
        profile = dict(initial, name='Display Name', gender='female', avatar=avatar)
        self.assertEqual(self.call('/me', changes, self.owner, 'PATCH'), (200, {'user': profile}))
        self.assertEqual(self.call('/me', {'name': 'Discarded', 'gender': []}, self.owner, 'PATCH')[0], 400)
        self.assertEqual(self.ok('/me', token=self.owner)['user'], profile)
        self.assertEqual(self.ok('/me', token=self.peer)['user']['avatar'], None)
        self.assertEqual(self.ok('/me', token=self.peer)['user']['gender'], None)
        public = {'id': initial['id'], 'name': 'Display Name'}
        self.assertEqual(self.ok('/state', token=self.owner)['user'], public)
        member = self.ok('/state', token=self.peer)['todos'][0]['members'][0]
        self.assertEqual({key: member[key] for key in public}, public)
        self.ok(self.base + 'lock', {}, self.owner)
        self.assertEqual(self.ok('/state', token=self.peer)['todos'][0]['lock']['name'], 'Display Name')

        self.ok('/logout', {}, self.owner)
        self.assertEqual(self.call('/me', token=self.owner)[0], 401)
        self.server.store = Database(self.server.store.path)
        login = self.ok('/login', {'username': initial['name'], 'password': 'sample-1'})
        self.assertEqual(login['user'], public)
        self.assertEqual(self.ok('/me', token=login['token'])['user'], profile)
        self.assertEqual(self.call('/login', {'username': public['name'], 'password': 'sample-1'})[0], 401)
        self.assertEqual(self.call('/me', {'avatar': None, 'gender': None}, login['token'], 'PATCH'),
                         (200, {'user': dict(profile, avatar=None, gender=None)}))

    def test_profile_validates_avatar_and_merges_concurrent_partial_updates(self):
        signature = b'\xff\xd8\xff'
        exact_limit = base64.b64encode(signature + bytes(256 * 1024 - len(signature))).decode('ascii')
        too_large = base64.b64encode(signature + bytes(256 * 1024)).decode('ascii')
        prefix = 'data:image/jpeg;base64,'
        initial = self.ok('/me', token=self.owner)
        for avatar, status in (
            ('https://example.com/avatar.png', 400),
            (prefix + 'invalid==', 400),
            (prefix + 'YWJj', 400),
            (prefix + too_large, 413),
            (prefix + 'A' * 360000, 413),
        ):
            with self.subTest(status=status, length=len(avatar)):
                self.assertEqual(self.call('/me', {'avatar': avatar, 'gender': 'male'}, self.owner, 'PATCH')[0],
                                 status)
                self.assertEqual(self.ok('/me', token=self.owner), initial)
        self.assertEqual(self.call('/me', {'name': '\n '}, self.owner, 'PATCH')[0], 400)
        self.assertEqual(self.call('/me', {'name': 'A' * 41}, self.owner, 'PATCH')[0], 400)
        barrier = threading.Barrier(2)

        def save(changes):
            barrier.wait()
            return self.call('/me', changes, self.owner, 'PATCH')[0]

        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            outcomes = list(pool.map(save, [{'gender': 'other'}, {'avatar': prefix + exact_limit}]))
        self.assertEqual(outcomes, [200, 200])
        profile = self.ok('/me', token=self.owner)['user']
        self.assertEqual((profile['gender'], profile['avatar']), ('other', prefix + exact_limit))

    def test_collaborator_profile_requires_current_membership_in_either_direction(self):
        owner = self.ok('/me', token=self.owner)['user']
        peer = self.ok('/me', token=self.peer)['user']
        owner_path = '/users/' + owner['id'] + '/profile'
        peer_path = '/users/' + peer['id'] + '/profile'
        missing = (404, {'error': '资料不存在'})
        unauthenticated = (401, {'error': '请重新登录'})
        self.assertEqual(self.call(peer_path), unauthenticated)
        self.assertEqual(self.call(peer_path, token='invalid-token'), unauthenticated)
        self.assertEqual(self.call(peer_path, token=self.owner), missing)
        self.assertEqual(self.call('/users/nonexistent/profile', token=self.owner), missing)

        self.share()
        avatar = ('data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8'
                  '/x8AAwMCAO+jVUMAAAAASUVORK5CYII=')
        edits = {'name': 'Collaborator', 'avatar': avatar, 'gender': 'female'}
        peer = dict(peer, **edits)
        self.assertEqual(self.call('/me', edits, self.peer, 'PATCH'), (200, {'user': peer}))
        self.assertEqual(self.ok(owner_path, token=self.peer), {'user': owner})
        self.assertEqual(self.ok(peer_path, token=self.owner), {'user': peer})
        for method in ('PATCH', 'POST'):
            self.assertEqual(self.call(peer_path, {'name': 'Forged'}, self.owner, method)[0], 404)
        self.assertEqual(self.ok(peer_path, token=self.owner), {'user': peer})
        snapshot = self.ok('/state', token=self.owner)
        self.assertEqual(snapshot['user'], {'id': owner['id'], 'name': owner['name']})
        member = snapshot['todos'][0]['members'][1]
        self.assertEqual((member['id'], member['name']), (peer['id'], peer['name']))

        second = self.ok('/todos', {'title': 'Another shared Todo'}, self.owner)['id']
        second_base = '/todos/' + second + '/'
        code = self.ok(second_base + 'invite', {}, self.owner)['code']
        self.ok('/join', {'code': code}, self.peer)
        self.ok(self.base + 'remove-member', {'userId': peer['id']}, self.owner)
        self.assertEqual(self.ok(owner_path, token=self.peer), {'user': owner})
        self.assertEqual(self.ok(peer_path, token=self.owner), {'user': peer})
        self.ok(second_base + 'remove-member', {'userId': peer['id']}, self.owner)
        self.assertEqual(self.call(owner_path, token=self.peer), missing)
        self.assertEqual(self.call(peer_path, token=self.owner), missing)
        self.assertEqual(self.ok('/me', token=self.peer), {'user': peer})

    def assert_contract_example(self, expected, actual, path='$'):
        self.assertIs(type(actual), type(expected), path)
        if isinstance(expected, dict):
            for key, value in expected.items():
                self.assertIn(key, actual, path)
                self.assert_contract_example(value, actual[key], f'{path}.{key}')
        elif isinstance(expected, list):
            self.assertEqual(len(actual), len(expected), path)
            for index, (sample, value) in enumerate(zip(expected, actual)):
                self.assert_contract_example(sample, value, f'{path}[{index}]')
        else:
            self.assertEqual(actual, expected, path)

    def test_state_contract_matches_shared_example(self):
        example = json.loads(STATE_EXAMPLE.read_text(encoding='utf-8'))
        user = example['user']
        todo = example['todos'][0]
        item = todo['items'][0]
        invite = todo['invites'][0]
        invitee = invite['invitee']
        ids = [user['id'], todo['id'], item['id'], invitee['id'], invite['id'], item['lastRecord']['id']]

        with patch('server.new_id', side_effect=ids), patch('server.time') as clock:
            clock.time.return_value = 1_764_547_200.125
            token = self.ok('/register', {'username': user['name'], 'password': 'sample-contract'})['token']
            todo_id = self.ok('/todos', {'title': todo['title']}, token)['id']
            clock.time.return_value += 2.375
            self.ok(f'/todos/{todo_id}/items', {'text': item['text'], 'requestId': 'sample-item'}, token)
            self.ok('/register', {'username': invitee['name'], 'password': 'sample-contract'})
            self.ok(f'/todos/{todo_id}/invites', {'userId': invitee['id']}, token)
            self.ok(f'/todos/{todo_id}/archive', {}, token)
            self.ok(f'/todos/{todo_id}/check', {'itemId': item['id'], 'done': True}, token)
            self.assert_contract_example(example, self.ok('/state', token=token))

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
            with patch('server.new_id', return_value='record-1'):
                self.ok(base + 'check', {'itemId': item['id'], 'done': True}, self.peer)

            self.server.store = Database(self.server.store.path)
            self.assertEqual(self.ok('/todos', todo_payload, self.owner), replies[0])
            self.assertEqual(self.call('/todos', dict(todo_payload, title='不同标题'), self.owner)[0], 409)
            self.assertEqual(self.ok(base + 'items', item_payload, self.peer), item)
            self.ok(base + 'edit', edit, self.owner)
            todo = self.ok('/state', token=self.peer)['todos'][0]
            self.assertEqual(todo, self.ok('/state', token=self.owner)['todos'][0])
            self.assertEqual(todo['createdAt'], now * 1000 + 125)
            self.assertEqual(todo['items'], [{
                'id': item['id'], 'text': '订两张票', 'done': True, 'version': 2, 'createdAt': now * 1000 + 2500,
                'creatorId': self.peer_id, 'recordCount': 1,
                'lastRecord': {'id': 'record-1', 'actorId': self.peer_id, 'actorName': '周宁',
                               'action': 'check', 'at': now * 1000 + 3000}}])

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
