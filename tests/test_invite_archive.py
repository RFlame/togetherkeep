"""Verify targeted invitations, per-user archives and the additive migration."""
import base64
import concurrent.futures
import contextlib
import http.client
import json
import sqlite3
import threading
from pathlib import Path
from unittest.mock import patch
from urllib.error import HTTPError
from urllib.request import Request, urlopen

from test_collaboration import CollaborationFixture
from server import Database, Problem, SCHEMA


class InviteArchiveAPI(CollaborationFixture):
    def register(self, name):
        account = self.ok('/register', {'username': name, 'password': 'sample-password'})
        return account['token'], account['user']['id']

    def snapshot(self, token):
        return next(todo for todo in self.ok('/state', token=token)['todos'] if todo['id'] == self.todo)

    def send(self, uid=None):
        return self.ok(self.base + 'invites', {'userId': uid or self.peer_id}, self.owner)['invite']

    def assert_error(self, path, body, token, status, code):
        actual, result = self.call(path, body, token)
        self.assertEqual((actual, result.get('code')), (status, code), result)
        self.assertTrue(result['error'])
        return result

    def test_targeted_lifecycle_and_permissions(self):
        other, other_id = self.register('其他用户')
        self.assert_error('/invites', None, '', 401, 'unauthorized')
        self.assert_error(self.base + 'archive', {}, self.peer, 403, 'forbidden')
        self.assert_error(self.base + 'invites', {'userId': other_id}, self.peer, 403, 'forbidden')
        invite = self.send()
        self.assertEqual(invite['expiresAt'] - invite['createdAt'], 86_400_000)
        inbox = self.ok('/invites', token=self.peer)['invites']
        self.assertEqual(inbox, [{
            'id': invite['id'], 'todo': {'id': self.todo, 'title': '周末采购'},
            'inviter': self.snapshot(self.owner)['creator'],
            'createdAt': invite['createdAt'], 'expiresAt': invite['expiresAt'],
        }])
        self.assertEqual(self.ok('/state', token=self.peer)['todos'], [])
        self.assertEqual(self.call(self.base + 'lock', {}, self.peer)[0], 403)
        path = '/invites/' + invite['id'] + '/'
        for action in ('accept', 'decline'):
            self.assert_error(path + action, {}, other, 404, 'invite_not_found')

        self.ok(path + 'decline', {}, self.peer)
        self.ok(path + 'decline', {}, self.peer)
        declined = self.snapshot(self.owner)['invites'][0]
        self.assertEqual(declined['status'], 'declined')
        self.assertIsInstance(declined['respondedAt'], int)
        self.assertEqual(self.ok('/invites', token=self.peer)['invites'], [])
        self.assert_error(path + 'accept', {}, self.peer, 404, 'invite_not_found')

        with patch('server.time') as clock:
            clock.time.return_value = (invite['createdAt'] + 1000) / 1000
            for offset in (1000, 2000):
                clock.time.return_value = (invite['createdAt'] + offset) / 1000
                refreshed = self.send()
                self.assertEqual(refreshed['id'], invite['id'])
                self.assertEqual(refreshed['expiresAt'], refreshed['createdAt'] + 86_400_000)
                self.assertGreater(refreshed['createdAt'], invite['createdAt'])
                self.assertEqual((refreshed['status'], refreshed['respondedAt']), ('pending', None))
            clock.time.return_value = refreshed['expiresAt'] / 1000
            self.assertEqual(self.snapshot(self.owner)['invites'][0]['status'], 'expired')
            self.assertEqual(self.ok('/invites', token=self.peer)['invites'], [])
            self.assert_error(path + 'accept', {}, self.peer, 409, 'invite_expired')
            self.assert_error(path + 'decline', {}, self.peer, 409, 'invite_expired')
            self.assertEqual(self.send()['id'], invite['id'])

        self.assertEqual(self.ok(path + 'accept', {}, self.peer), {'id': self.todo})
        self.assertEqual(self.ok(path + 'accept', {}, self.peer), {'id': self.todo})
        snapshot = self.snapshot(self.peer)
        self.assertEqual(snapshot['items'][0]['id'], self.item)
        self.assertEqual(snapshot['members'][1]['id'], self.peer_id)
        self.assertIsInstance(snapshot['members'][1]['joinedAt'], int)
        self.assertEqual(snapshot['invites'], [])
        self.assert_error(self.base + 'invites', {'userId': other_id}, self.peer, 403, 'forbidden')
        another = self.send(other_id)
        self.ok(self.base + 'invites/' + another['id'] + '/withdraw', {}, self.peer)
        self.assertEqual(self.ok('/invites', token=other)['invites'], [])
        self.assertEqual(self.snapshot(self.owner)['invites'], [])
        self.assert_error('/invites/' + another['id'] + '/accept', {}, other, 404, 'invite_not_found')

    def test_code_join_resolves_expired_and_declined_targeted_invites(self):
        invite = self.send()
        code = self.ok(self.base + 'invite', {}, self.owner)['code']
        with contextlib.closing(self.server.store.connect()) as db, db:
            db.execute('UPDATE targeted_invites SET expires_at=0 WHERE id=?', (invite['id'],))
        self.assertEqual(self.snapshot(self.owner)['invites'][0]['status'], 'expired')
        self.assertEqual(self.ok('/join', {'code': code}, self.peer), {'id': self.todo})
        self.assertEqual(self.snapshot(self.owner)['invites'], [])
        self.assertEqual(self.ok('/invites', token=self.peer)['invites'], [])
        self.assert_error(self.base + 'invites', {'userId': self.peer_id}, self.owner, 409, 'already_member')
        with contextlib.closing(self.server.store.connect()) as db:
            row = db.execute('SELECT status,responded_at FROM targeted_invites WHERE id=?',
                             (invite['id'],)).fetchone()
        self.assertEqual(dict(row), {'status': 'accepted', 'responded_at': None})

        second = self.ok('/todos', {'title': '第二张', 'invitees': [self.peer_id]}, self.owner)
        declined = second['invites'][0]
        self.ok('/invites/' + declined['id'] + '/decline', {}, self.peer)
        code = self.ok('/todos/' + second['id'] + '/invite', {}, self.owner)['code']
        self.assertEqual(self.ok('/join', {'code': code}, self.peer), {'id': second['id']})
        snapshot = next(todo for todo in self.ok('/state', token=self.owner)['todos'] if todo['id'] == second['id'])
        self.assertEqual(snapshot['invites'], [])

    def test_expired_pending_invite_can_be_withdrawn(self):
        invite = self.send()
        path = self.base + 'invites/' + invite['id'] + '/withdraw'
        with contextlib.closing(self.server.store.connect()) as db, db:
            db.execute('UPDATE targeted_invites SET expires_at=0 WHERE id=?', (invite['id'],))
        self.assertEqual(self.snapshot(self.owner)['invites'][0]['status'], 'expired')
        self.assertEqual(self.ok(path, {}, self.owner), {})
        self.assertEqual(self.snapshot(self.owner)['invites'], [])
        self.assertEqual(self.ok('/invites', token=self.peer)['invites'], [])
        self.assert_error(path, {}, self.owner, 404, 'invite_not_found')

        declined = self.send()
        self.ok('/invites/' + declined['id'] + '/decline', {}, self.peer)
        self.assert_error(self.base + 'invites/' + declined['id'] + '/withdraw',
                          {}, self.owner, 404, 'invite_not_found')

        member, member_id = self.register('已接受邀请')
        accepted = self.send(member_id)
        self.ok('/invites/' + accepted['id'] + '/accept', {}, member)
        self.assert_error(self.base + 'invites/' + accepted['id'] + '/withdraw',
                          {}, self.owner, 404, 'invite_not_found')

    def test_create_with_invitees_is_atomic_and_retryable(self):
        owner_id = self.ok('/state', token=self.owner)['user']['id']
        request = {'title': '带邀请', 'requestId': 'create-with-invitees'}
        for values in (None, 'users', [5], [self.peer_id] * 51):
            self.assert_error('/todos', dict(request, invitees=values), self.owner, 400, 'bad_request')
        result = self.assert_error('/todos', dict(request, invitees=[self.peer_id, 'missing', owner_id]),
                                   self.owner, 400, 'invalid_invitee')
        self.assertCountEqual(result['invalidUserIds'], ['missing', owner_id])
        self.assertEqual(len(self.ok('/state', token=self.owner)['todos']), 1)
        self.assertEqual(self.ok('/invites', token=self.peer)['invites'], [])
        result = self.ok('/todos', dict(request, invitees=[self.peer_id, self.peer_id]), self.owner)
        self.assertEqual(len(result['invites']), 1)
        self.assertEqual(self.ok('/todos', dict(request, invitees=[self.peer_id]), self.owner), result)
        self.assertEqual(self.ok('/todos', {'title': '空邀请', 'invitees': []}, self.owner)['invites'], [])
        self.assertEqual(set(self.ok('/todos', {'title': '旧客户端'}, self.owner)), {'id'})
        self.assertEqual(set(self.call('/todos', {}, self.owner)[1]), {'error'})
        self.assert_error(self.base + 'invites', {'userId': owner_id}, self.owner, 409, 'already_member')
        result = self.assert_error(self.base + 'invites', {'userId': 'missing'}, self.owner, 400, 'invalid_invitee')
        self.assertEqual(result['invalidUserIds'], ['missing'])

    def test_oversized_request_adds_code_only_for_collaboration_paths(self):
        def send(method, path, length):
            connection = http.client.HTTPConnection('127.0.0.1', self.server.server_port, timeout=5)
            try:
                connection.putrequest(method, path)
                connection.putheader('Content-Type', 'application/json')
                connection.putheader('Authorization', 'Bearer ' + self.owner)
                connection.putheader('Content-Length', str(length))
                connection.endheaders()
                response = connection.getresponse()
                return response.status, json.load(response)
            finally:
                connection.close()

        # The server rejects on Content-Length before reading, so the code is path based.
        for path in ('/todos', self.base + 'invites'):
            status, result = send('POST', path, 300_000)
            self.assertEqual((status, result.get('code')), (413, 'request_too_large'))
            self.assertTrue(result['error'])
        # An existing endpoint keeps its pre-collaboration body with only `error`.
        self.assertEqual(send('PATCH', '/me', 400_000), (413, {'error': '请求正文过大'}))

    def test_default_codes_and_integrity_error_mapping_for_new_endpoints(self):
        path = self.base + 'archive'
        for error, status, code in ((Problem(404, '不存在'), 404, 'not_found'),
                                    (Problem(423, '正在编辑'), 423, 'locked')):
            with patch.object(self.server.store, 'request', side_effect=error):
                self.assertEqual(self.call(path, {}, self.owner),
                                 (status, {'error': str(error), 'code': code}))
        with patch.object(self.server.store, 'request', side_effect=sqlite3.IntegrityError('UNIQUE failed')):
            self.assertEqual(self.call(path, {}, self.owner),
                             (409, {'error': '数据冲突，请重试', 'code': 'request_conflict'}))
        # Existing endpoints keep the bare `error` body for the same mapping.
        with patch.object(self.server.store, 'request', side_effect=Problem(423, '正在编辑')):
            self.assertEqual(self.call(self.base + 'check', {'itemId': self.item, 'done': True}, self.owner),
                             (423, {'error': '正在编辑'}))

    def seed_members(self, total):
        user_ids = [f'fixture-user-{index:02}' for index in range(total)]
        with contextlib.closing(self.server.store.connect()) as db, db:
            db.executemany('INSERT INTO users VALUES(?,?,?,?)', [(uid, uid, b'', b'') for uid in user_ids])
            db.executemany('INSERT INTO members VALUES(?,?)', [(self.todo, uid) for uid in user_ids])
        return user_ids

    def test_member_cap_is_atomic_for_code_join_and_accept(self):
        members = self.seed_members(48)
        waiting, waiting_id = self.register('另一被邀请人')
        first = self.send()
        second = self.send(waiting_id)
        code = self.ok(self.base + 'invite', {}, self.owner)['code']
        barrier = threading.Barrier(2)
        accept = '/invites/' + first['id'] + '/accept'

        def attempt(path, body, token):
            barrier.wait(timeout=5)
            return self.call(path, body, token)

        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            targets = [(accept, {}, self.peer), ('/join', {'code': code}, waiting)]
            first_attempt, second_attempt = [future.result() for future in
                                             [pool.submit(attempt, *target) for target in targets]]
        self.assertCountEqual([first_attempt[0], second_attempt[0]], [200, 409])
        message = '成员已满（最多 50 人）'
        self.assertEqual(len(self.snapshot(self.owner)['members']), 50)
        if first_attempt[0] == 409:
            self.assertEqual(first_attempt[1], {'error': message, 'code': 'members_full'})
            retry_path, retry_token, pending = accept, self.peer, first
        else:
            self.assertEqual(second_attempt[1], {'error': message})
            retry_path, retry_token, pending = '/invites/' + second['id'] + '/accept', waiting, second
        self.assertEqual(self.snapshot(self.owner)['invites'], [pending])
        self.assert_error(retry_path, {}, retry_token, 409, 'members_full')
        self.assert_error(self.base + 'invites', {'userId': 'missing'}, self.owner, 409, 'members_full')
        self.assertEqual(self.snapshot(self.owner)['invites'], [pending])
        self.ok(self.base + 'remove-member', {'userId': members[0]}, self.owner)
        self.assertEqual(self.ok(retry_path, {}, retry_token), {'id': self.todo})
        self.assertEqual(len(self.snapshot(self.owner)['members']), 50)

    def test_archive_is_per_user_and_does_not_change_permissions(self):
        self.share()
        _, invitee = self.register('待确认')
        pending = self.send(invitee)
        peer_before = self.ok('/state', token=self.peer)
        self.assertEqual(self.ok(self.base + 'archive', {}, self.owner), {'archivedByMe': True})
        archived = self.snapshot(self.owner)
        self.assertTrue(archived['archivedByMe'])
        self.assertIsInstance(archived['archivedAt'], int)
        self.assertEqual(archived['invites'], [pending])
        self.ok(self.base + 'archive', {}, self.owner)
        self.assertEqual(self.snapshot(self.owner)['archivedAt'], archived['archivedAt'])
        self.assertEqual(self.ok('/state', token=self.peer), peer_before)
        self.assertEqual(self.ok(self.base + 'unarchive', {}, self.owner), {'archivedByMe': False})
        self.assertEqual(self.ok(self.base + 'unarchive', {}, self.owner), {'archivedByMe': False})
        self.assertIsNone(self.snapshot(self.owner)['archivedAt'])
        self.ok(self.base + 'archive', {}, self.owner)
        self.ok(self.base + 'archive', {}, self.peer)
        self.ok(self.base + 'check', {'itemId': self.item, 'done': True}, self.peer)
        lease = self.ok(self.base + 'lock', {}, self.peer)['lease']
        self.ok(self.base + 'edit', {'itemId': self.item, 'text': '修改后', 'version': 1,
                                      'lease': lease, 'requestId': 'archived-edit'}, self.peer)
        self.assertTrue(self.snapshot(self.owner)['items'][0]['done'])
        self.assertEqual(self.snapshot(self.owner)['items'][0]['text'], '修改后')
        self.assertEqual(self.call(self.base + 'delete', {'requestId': 'peer-delete'}, self.peer)[0], 403)
        self.ok(self.base + 'delete-item', {'itemId': self.item, 'requestId': 'owner-delete-item'}, self.owner)
        self.ok(self.base + 'remove-member', {'userId': self.peer_id}, self.owner)
        with contextlib.closing(self.server.store.connect()) as db:
            for table in ('member_joined', 'todo_archives'):
                self.assertIsNone(db.execute(f'SELECT 1 FROM {table} WHERE todo=? AND user_id=?',
                                             (self.todo, self.peer_id)).fetchone())
        new = self.send()
        self.ok('/invites/' + new['id'] + '/accept', {}, self.peer)
        self.assertFalse(self.snapshot(self.peer)['archivedByMe'])
        self.ok(self.base + 'delete', {'requestId': 'owner-delete'}, self.owner)
        self.assertEqual(self.ok('/invites', token=self.peer)['invites'], [])
        with contextlib.closing(self.server.store.connect()) as db:
            for table in ('member_joined', 'todo_archives', 'targeted_invites'):
                self.assertIsNone(db.execute(f'SELECT 1 FROM {table} WHERE todo=?', (self.todo,)).fetchone())

    def test_recent_collaborators_are_current_deduplicated_and_limited(self):
        users = self.seed_members(22)
        self.share()
        owner_id = self.ok('/state', token=self.owner)['user']['id']
        with contextlib.closing(self.server.store.connect()) as db, db:
            db.execute('UPDATE todos SET created_at=100 WHERE id=?', (self.todo,))
            for tid, created_at, members in (
                ('latest', 300, [self.peer_id, users[-1]]),
                ('middle', 200, [users[-2]]),
                ('legacy', None, [users[-3]]),
                ('unshared', 1000, [users[0]]),
            ):
                db.execute('INSERT INTO todos(id,owner,title,created_at) VALUES(?,?,?,?)',
                           (tid, owner_id, tid, created_at))
                if tid != 'unshared':
                    db.execute('INSERT INTO members VALUES(?,?)', (tid, owner_id))
                db.executemany('INSERT INTO members VALUES(?,?)', [(tid, uid) for uid in members])
        result = self.ok('/collaborators/recent', token=self.owner)['collaborators']
        ids = [person['id'] for person in result]
        self.assertEqual(len(ids), 20)
        self.assertEqual(len(set(ids)), 20)
        self.assertNotIn(owner_id, ids)
        self.assertEqual(ids[:3], [users[-1], self.peer_id, users[-2]])
        self.assertEqual([person['lastCollaboratedAt'] for person in result], [300, 300, 200] + [100] * 17)
        self.assertEqual(ids[3:], users[:17])

    def test_avatar_binary_visibility_cache_and_legacy_profile(self):
        image = b'\x89PNG\r\n\x1a\nfixture'
        avatar = 'data:image/png;base64,' + base64.b64encode(image).decode()
        self.assertEqual(self.call('/me', {'avatar': avatar}, self.peer, 'PATCH')[0], 200)
        path = '/users/' + self.peer_id + '/avatar'
        self.assert_error(path, None, '', 401, 'unauthorized')
        self.assert_error(path, None, self.owner, 404, 'avatar_not_found')

        def verify_binary(token):
            req = Request(self.address + path, headers={'Authorization': 'Bearer ' + token})
            with urlopen(req, timeout=5) as response:
                self.assertEqual(response.read(), image)
                self.assertEqual(response.headers['Content-Type'], 'image/png')
                self.assertEqual(response.headers['Cache-Control'], 'private, max-age=300')
                self.assertRegex(response.headers['ETag'], r'^"[a-f0-9]{64}"$')
                return response.headers['ETag']

        invite = self.send()
        self.assertEqual(invite['invitee']['avatarUrl'], path)
        etag = verify_binary(self.peer)
        self.assertEqual(verify_binary(self.owner), etag)
        cached = Request(self.address + path, headers={'Authorization': 'Bearer ' + self.owner,
                                                       'If-None-Match': etag})
        with self.assertRaises(HTTPError) as response:
            urlopen(cached, timeout=5)
        self.assertEqual(response.exception.code, 304)
        self.assertEqual(response.exception.read(), b'')
        self.assertEqual(response.exception.headers['ETag'], etag)
        self.assertEqual(response.exception.headers['Cache-Control'], 'private, max-age=300')
        self.assertIsNone(response.exception.headers['Content-Length'])
        stale = Request(self.address + path, headers={'Authorization': 'Bearer ' + self.owner,
                                                      'If-None-Match': '"stale"'})
        with urlopen(stale, timeout=5) as response:
            self.assertEqual((response.status, response.read()), (200, image))
        self.ok('/invites/' + invite['id'] + '/decline', {}, self.peer)
        self.assert_error(path, None, self.owner, 404, 'avatar_not_found')
        self.share()
        verify_binary(self.owner)
        self.assertEqual(self.snapshot(self.owner)['members'][1]['avatarUrl'], path)
        self.assertEqual(self.ok(path.replace('/avatar', '/profile'), token=self.owner)['user']['avatar'], avatar)

    def test_upgrade_rollback_and_reupgrade(self):
        path = Path(self.temp.name) / 'legacy.sqlite3'
        with contextlib.closing(self.server.store.connect()) as original, contextlib.closing(sqlite3.connect(path)) as db:
            db.executescript(SCHEMA)
            for table, placeholders in (('users', '?,?,?,?'), ('sessions', '?,?,?'), ('todos', '?,?,?,?,?'),
                                        ('members', '?,?'), ('items', '?,?,?,?,?,?,?')):
                db.executemany(f'INSERT INTO {table} VALUES({placeholders})', original.execute(f'SELECT * FROM {table}'))
            db.commit()
        self.server.store = Database(path)
        original = self.snapshot(self.owner)
        self.assertIsNone(original['members'][0]['joinedAt'])
        self.assertEqual(original['creator']['id'], original['ownerId'])
        self.assertEqual(original['invites'], [])
        self.assertFalse(original['archivedByMe'])
        self.ok(self.base + 'archive', {}, self.owner)
        self.ok(self.base + 'check', {'itemId': self.item, 'done': True}, self.owner)
        orphan_todo = self.ok('/todos', {'title': '将在回滚时删除', 'invitees': [self.peer_id]}, self.owner)['id']
        self.ok(f'/todos/{orphan_todo}/archive', {}, self.owner)
        with contextlib.closing(sqlite3.connect(path)) as db, db:
            self.assertEqual([column[1] for column in db.execute('PRAGMA table_info(members)')], ['todo', 'user_id'])
            db.execute('INSERT INTO members VALUES(?,?)', (self.todo, self.peer_id))
            db.execute('UPDATE items SET text=? WHERE id=?', ('旧服务写入', self.item))
            db.execute('DELETE FROM members WHERE todo=?', (orphan_todo,))
            db.execute('DELETE FROM todos WHERE id=?', (orphan_todo,))
        with contextlib.closing(sqlite3.connect(path)) as db:
            orphans = {table: db.execute(f'SELECT 1 FROM {table} WHERE todo=?', (orphan_todo,)).fetchone()
                       for table in ('member_joined', 'todo_archives', 'targeted_invites')}
        self.assertTrue(all(orphans.values()), orphans)
        self.server.store = Database(path)
        with contextlib.closing(self.server.store.connect()) as db:
            for table in ('member_joined', 'todo_archives', 'targeted_invites'):
                self.assertIsNone(db.execute(f'SELECT 1 FROM {table} WHERE todo=?', (orphan_todo,)).fetchone())
        snapshot = self.snapshot(self.peer)
        self.assertEqual([member['joinedAt'] for member in snapshot['members']], [None, None])
        self.assertEqual(snapshot['items'][0]['text'], '旧服务写入')
        self.assertTrue(snapshot['items'][0]['done'])
        self.assertFalse(snapshot['archivedByMe'])
        self.assertTrue(self.snapshot(self.owner)['archivedByMe'])
        self.assertEqual(self.ok('/invites', token=self.peer)['invites'], [])
        self.assertEqual(len(self.ok('/state', token=self.owner)['todos']), 1)
