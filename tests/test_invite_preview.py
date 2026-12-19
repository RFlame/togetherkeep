"""Verify the read-only invite preview and the permanent standalone classification."""
import contextlib
import io
import sqlite3
import time
from pathlib import Path

from test_collaboration import CollaborationFixture
from server import Database, digest

PREVIEW = '/invites/preview'
INVALID = {'error': '邀请码无效或已过期', 'code': 'invite_invalid'}


class ScopeFixture(CollaborationFixture):
    def register(self, name):
        account = self.ok('/register', {'username': name, 'password': 'sample-password'})
        return account['token'], account['user']['id']

    def dump(self):
        """Every row of every table, to prove a preview writes nothing."""
        with contextlib.closing(self.server.store.connect()) as db:
            return {table: [tuple(row) for row in db.execute('SELECT * FROM ' + table)]
                    for (table,) in db.execute("SELECT name FROM sqlite_master WHERE type='table' ORDER BY name")}

    def restart(self):
        log = io.StringIO()
        with contextlib.redirect_stderr(log):
            self.server.store = Database(Path(self.server.store.path))
        return log.getvalue()

    def scope_row(self, tid=None):
        with contextlib.closing(self.server.store.connect()) as db:
            found = db.execute('SELECT kind,shared_at,migrated FROM todo_scopes WHERE todo=?',
                               (tid or self.todo,)).fetchone()
        return dict(found) if found else None

    def scope(self, tid=None, token=None):
        todos = self.ok('/state', token=token or self.owner)['todos']
        return next(todo['scopeKind'] for todo in todos if todo['id'] == (tid or self.todo))

    def todo_snapshot(self, tid, token=None):
        return next(todo for todo in self.ok('/state', token=token or self.owner)['todos'] if todo['id'] == tid)


class InvitePreviewAPI(ScopeFixture):
    def preview(self, code, token=None):
        return self.ok(PREVIEW, {'code': code}, self.peer if token is None else token)

    def test_preview_shows_the_single_todo_without_consuming_the_code(self):
        started = int(time.time() * 1000)
        code = self.ok(self.base + 'invite', {}, self.owner)['code']
        owner = self.ok('/state', token=self.owner)['user']
        before = self.dump()

        first = self.preview(code)
        with contextlib.closing(self.server.store.connect()) as db:
            until = db.execute('SELECT until FROM invitations WHERE todo=?', (self.todo,)).fetchone()['until']
        self.assertEqual(first, {
            'kind': 'directCode', 'todo': {'id': self.todo, 'title': '周末采购'},
            'inviter': {'id': owner['id'], 'name': '林夏', 'avatarUrl': None},
            'expiresAt': int(until * 1000), 'scope': 'single', 'alreadyMember': False,
        })
        self.assertIs(type(first['expiresAt']), int)
        self.assertGreaterEqual(first['expiresAt'], started + 86_400_000)
        # Two previews in a row agree, and neither one touched a single row.
        self.assertEqual(self.preview(code), first)
        self.assertEqual(self.dump(), before)
        self.assertEqual(self.ok('/state', token=self.peer)['todos'], [])
        # Abandoning the preview leaves the code usable; joining consumes it.
        self.assertEqual(self.ok('/join', {'code': code}, self.peer), {'id': self.todo})
        self.assertEqual(self.call(PREVIEW, {'code': code}, self.peer), (404, INVALID))
        self.assertEqual(self.call('/join', {'code': code}, self.owner), (404, {'error': '邀请码无效、已使用或已过期'}))

    def test_preview_normalizes_case_and_whitespace_like_join(self):
        code = self.ok(self.base + 'invite', {}, self.owner)['code']
        expected = self.preview(code)
        self.assertEqual(self.preview('  ' + code.lower() + '\t\n'), expected)
        self.assertEqual(self.ok('/join', {'code': code.lower()}, self.peer), {'id': self.todo})

    def test_preview_reports_existing_members_and_keeps_the_code_for_others(self):
        code = self.ok(self.base + 'invite', {}, self.owner)['code']
        self.assertTrue(self.preview(code, self.owner)['alreadyMember'])
        self.assertFalse(self.preview(code)['alreadyMember'])
        self.assertEqual(self.ok('/join', {'code': code}, self.peer), {'id': self.todo})
        # A second code previews as a member for the peer and stays usable for the next person.
        again = self.ok(self.base + 'invite', {}, self.owner)['code']
        other, _ = self.register('第三人')
        self.assertTrue(self.preview(again, self.peer)['alreadyMember'])
        self.assertFalse(self.preview(again, other)['alreadyMember'])
        self.assertEqual(self.ok('/join', {'code': again}, other), {'id': self.todo})

    def test_preview_rejects_unknown_expired_used_and_orphaned_codes(self):
        for code in ('0' * 16, 'A' * 128, 'not-a-code'):
            with self.subTest(code=code):
                self.assertEqual(self.call(PREVIEW, {'code': code}, self.peer), (404, INVALID))

        expired = self.ok(self.base + 'invite', {}, self.owner)['code']
        with contextlib.closing(self.server.store.connect()) as db, db:
            db.execute('UPDATE invitations SET until=0 WHERE todo=?', (self.todo,))
        self.assertEqual(self.call(PREVIEW, {'code': expired}, self.peer), (404, INVALID))
        self.assertEqual(self.call('/join', {'code': expired}, self.peer)[0], 404)

        used = self.share()
        self.assertEqual(self.call(PREVIEW, {'code': used}, self.owner), (404, INVALID))

        # A code row whose Todo no longer exists is invalid too.
        orphan = 'B' * 16
        with contextlib.closing(sqlite3.connect(self.server.store.path)) as db, db:
            db.execute('INSERT INTO invitations VALUES(?,?,?)', (digest(orphan), 'ghost-todo', time.time() + 3600))
        self.assertEqual(self.call(PREVIEW, {'code': orphan}, self.peer), (404, INVALID))

    def test_preview_requires_a_session_and_exactly_one_code_field(self):
        code = self.ok(self.base + 'invite', {}, self.owner)['code']
        for token in ('', 'invalid-token'):
            self.assertEqual(self.call(PREVIEW, {'code': code}, token),
                             (401, {'error': '请重新登录', 'code': 'unauthorized'}))
        for body in ({}, {'code': code, 'extra': 1}, {'CODE': code}, {'code': 5}, {'code': None}, {'code': ['x']},
                     {'code': ''}, {'code': '   '}, {'code': 'A' * 129}, ['code']):
            with self.subTest(body=body):
                status, result = self.call(PREVIEW, body, self.peer)
                self.assertEqual((status, result.get('code')), (400, 'bad_request'), result)
                self.assertTrue(result['error'])
        # None of the rejected requests consumed anything.
        self.assertEqual(self.preview(code)['todo']['id'], self.todo)
        self.assertEqual(self.ok('/join', {'code': code}, self.peer), {'id': self.todo})

    def test_preview_reads_committed_state_while_a_writer_is_open(self):
        code = self.ok(self.base + 'invite', {}, self.owner)['code']
        writer = self.server.store.connect()
        self.addCleanup(writer.close)
        writer.execute('BEGIN IMMEDIATE')
        writer.execute('UPDATE todos SET title=? WHERE id=?', ('未提交的标题', self.todo))
        # A read-only transaction never waits for the write lock and sees the committed title.
        self.assertEqual(self.preview(code)['todo']['title'], '周末采购')
        writer.rollback()
        self.assertEqual(self.preview(code)['todo']['title'], '周末采购')


class TodoScopeAPI(ScopeFixture):
    def send(self, uid=None):
        return self.ok(self.base + 'invites', {'userId': uid or self.peer_id}, self.owner)['invite']

    def test_personal_until_the_first_successful_invite_or_code(self):
        self.assertEqual(self.scope(), 'personal')
        self.assertIsNone(self.scope_row())
        # The owner's own items, records and archives are not sharing evidence.
        self.ok(self.base + 'check', {'itemId': self.item, 'done': True}, self.owner)
        self.ok(self.base + 'archive', {}, self.owner)
        self.assertEqual(self.scope(), 'personal')
        # An empty invitee list sends nothing, and a failed send classifies nothing.
        empty = self.ok('/todos', {'title': '空邀请', 'invitees': []}, self.owner)
        self.assertEqual(self.scope(empty['id']), 'personal')
        owner_id = self.ok('/state', token=self.owner)['user']['id']
        for body, status, code in (({'userId': 'missing'}, 400, 'invalid_invitee'),
                                   ({'userId': owner_id}, 409, 'already_member')):
            actual, result = self.call(self.base + 'invites', body, self.owner)
            self.assertEqual((actual, result.get('code')), (status, code), result)
        self.assertEqual(self.call(self.base + 'invite', {}, self.peer)[0], 403)
        self.assertEqual(self.scope(), 'personal')

        # Generating a code classifies the Todo for good.
        self.assertEqual(set(self.ok(self.base + 'invite', {}, self.owner)), {'code'})
        self.assertEqual(self.scope(), 'standalone')
        row = self.scope_row()
        self.assertEqual((row['kind'], row['migrated']), ('standalone', 0))
        self.assertIsInstance(row['shared_at'], int)

        # So does a targeted invite, whether created with the Todo or sent later.
        created = self.ok('/todos', {'title': '创建时邀请', 'invitees': [self.peer_id]}, self.owner)
        self.assertEqual(self.scope(created['id']), 'standalone')
        single = self.ok('/todos', {'title': '之后单发'}, self.owner)['id']
        self.assertEqual(self.scope(single), 'personal')
        self.ok('/todos/' + single + '/invites', {'userId': self.peer_id}, self.owner)
        self.assertEqual(self.scope(single), 'standalone')
        self.assertEqual(set(self.ok('/todos', {'title': '旧客户端'}, self.owner)), {'id'})

    def test_standalone_never_reverts(self):
        invite = self.send()
        self.assertEqual(self.scope(), 'standalone')
        self.ok(self.base + 'invites/' + invite['id'] + '/withdraw', {}, self.owner)
        self.assertEqual(self.scope(), 'standalone')

        invite = self.send()
        self.ok('/invites/' + invite['id'] + '/decline', {}, self.peer)
        self.assertEqual(self.scope(), 'standalone')

        # Re-sending refreshes the same invite; an expired pending one stays standalone too.
        invite = self.send()
        with contextlib.closing(self.server.store.connect()) as db, db:
            db.execute('UPDATE targeted_invites SET expires_at=0 WHERE id=?', (invite['id'],))
        self.assertEqual(self.todo_snapshot(self.todo)['invites'][0]['status'], 'expired')
        self.assertEqual(self.scope(), 'standalone')

        self.ok(self.base + 'invite', {}, self.owner)
        with contextlib.closing(self.server.store.connect()) as db, db:
            db.execute('UPDATE invitations SET until=0 WHERE todo=?', (self.todo,))
        self.assertEqual(self.scope(), 'standalone')

        # A member sees the same classification; removing the member keeps it.
        self.share()
        self.assertEqual(self.scope(token=self.peer), 'standalone')
        self.ok(self.base + 'remove-member', {'userId': self.peer_id}, self.owner)
        self.assertEqual(len(self.todo_snapshot(self.todo)['members']), 1)
        self.assertEqual(self.scope(), 'standalone')

        # V1 has no leave endpoint: drop the membership row the way a rolled-back service would.
        self.share()
        with contextlib.closing(self.server.store.connect()) as db, db:
            db.execute('DELETE FROM members WHERE todo=? AND user_id=?', (self.todo, self.peer_id))
        self.assertEqual(len(self.todo_snapshot(self.todo)['members']), 1)
        self.assertEqual(self.scope(), 'standalone')

    def test_every_state_todo_and_lock_snapshot_carries_scope_kind(self):
        plain = self.ok('/todos', {'title': '个人'}, self.owner)['id']
        shared = self.ok('/todos', {'title': '共享', 'invitees': [self.peer_id]}, self.owner)['id']
        legacy = self.ok('/todos', {'title': '仅 id'}, self.owner)
        self.assertEqual(set(legacy), {'id'})
        kinds = {todo['id']: todo['scopeKind'] for todo in self.ok('/state', token=self.owner)['todos']}
        self.assertEqual(kinds, {self.todo: 'personal', plain: 'personal', legacy['id']: 'personal',
                                 shared: 'standalone'})
        self.assertEqual(self.ok(self.base + 'lock', {}, self.owner)['todo']['scopeKind'], 'personal')
        self.assertEqual(self.ok('/todos/' + shared + '/lock', {}, self.owner)['todo']['scopeKind'], 'standalone')

    def test_deleting_a_todo_removes_its_scope_row(self):
        self.ok(self.base + 'invite', {}, self.owner)
        self.ok(self.base + 'delete-item', {'itemId': self.item, 'requestId': 'delete-item'}, self.owner)
        self.assertEqual(self.scope(), 'standalone')
        self.ok(self.base + 'delete', {'requestId': 'delete-todo'}, self.owner)
        self.assertIsNone(self.scope_row())
        self.assertEqual(self.ok('/state', token=self.owner)['todos'], [])

    def test_startup_backfills_historical_evidence_without_overwriting_rows(self):
        def join(tid):
            return self.ok('/join', {'code': self.ok(f'/todos/{tid}/invite', {}, self.owner)['code']}, self.peer)

        # One Todo per kind of historical evidence from PRD 11.2, nothing else.
        member = self.ok('/todos', {'title': '其他成员'}, self.owner)['id']
        join(member)
        targeted = self.ok('/todos', {'title': '已拒绝的邀请'}, self.owner)['id']
        declined = self.ok(f'/todos/{targeted}/invites', {'userId': self.peer_id}, self.owner)['invite']
        self.ok('/invites/' + declined['id'] + '/decline', {}, self.peer)
        coded = self.ok('/todos', {'title': '未使用的码'}, self.owner)['id']
        self.ok(f'/todos/{coded}/invite', {}, self.owner)
        item = self.ok('/todos', {'title': '他人事项'}, self.owner)['id']
        join(item)
        self.ok(f'/todos/{item}/items', {'text': '周宁写的', 'requestId': 'peer-item'}, self.peer)
        self.ok(f'/todos/{item}/remove-member', {'userId': self.peer_id}, self.owner)
        record = self.ok('/todos', {'title': '他人勾选'}, self.owner)['id']
        owner_item = self.ok(f'/todos/{record}/items',
                             {'text': '林夏写的', 'requestId': 'owner-item'}, self.owner)['id']
        join(record)
        self.ok(f'/todos/{record}/check', {'itemId': owner_item, 'done': True}, self.peer)
        self.ok(f'/todos/{record}/remove-member', {'userId': self.peer_id}, self.owner)
        # The fixture Todo stays personal even with the owner's own item and record.
        self.ok(self.base + 'check', {'itemId': self.item, 'done': True}, self.owner)
        self.assertEqual(self.scope(), 'personal')

        # Recreate a database from before the classification existed.
        with contextlib.closing(self.server.store.connect()) as db, db:
            db.execute('DELETE FROM todo_scopes')
        log = self.restart()
        self.assertIn('classified historical shared todos as standalone: 5 row(s)', log)
        for tid in (member, targeted, coded, item, record):
            self.assertEqual(self.scope_row(tid), {'kind': 'standalone', 'shared_at': None, 'migrated': 1}, tid)
            self.assertEqual(self.scope(tid), 'standalone')
        self.assertIsNone(self.scope_row(self.todo))
        self.assertEqual(self.scope(), 'personal')

        # Existing rows are never overwritten, not even a personal one.
        with contextlib.closing(self.server.store.connect()) as db, db:
            db.execute('DELETE FROM todo_scopes')
            db.executemany('INSERT INTO todo_scopes(todo,kind,shared_at,migrated) VALUES(?,?,?,?)',
                           [(member, 'personal', 123, 0), (coded, 'standalone', 456, 0)])
        log = self.restart()
        self.assertIn('classified historical shared todos as standalone: 3 row(s)', log)
        self.assertEqual(self.scope_row(member), {'kind': 'personal', 'shared_at': 123, 'migrated': 0})
        self.assertEqual(self.scope_row(coded), {'kind': 'standalone', 'shared_at': 456, 'migrated': 0})
        # Running the migration again changes nothing and reports nothing.
        self.assertNotIn('classified historical', self.restart())
        self.assertEqual(self.scope(member), 'personal')
        self.assertEqual(self.scope(targeted), 'standalone')
        self.assertEqual(self.scope(), 'personal')

    def test_startup_backfill_batches_past_existing_rows(self):
        owner_id = self.ok('/state', token=self.owner)['user']['id']
        with contextlib.closing(self.server.store.connect()) as db, db:
            db.executemany('INSERT INTO todos(id,owner,title,created_at) VALUES(?,?,?,?)',
                           [(f'legacy-{index}', owner_id, f'旧清单 {index}', 1) for index in range(700)])
            db.executemany('INSERT INTO members VALUES(?,?)',
                           [(f'legacy-{index}', uid) for index in range(700) for uid in (owner_id, self.peer_id)])
            db.executemany("INSERT INTO todo_scopes(todo,kind,shared_at,migrated) VALUES(?,'standalone',1,0)",
                           [(f'legacy-{index}',) for index in range(200)])
        log = self.restart()
        with contextlib.closing(self.server.store.connect()) as db:
            rows = db.execute("SELECT COUNT(*),SUM(migrated) FROM todo_scopes WHERE todo LIKE 'legacy-%'").fetchone()
        self.assertEqual(tuple(rows), (700, 500))
        self.assertIn('classified historical shared todos as standalone: 500 row(s)', log)

    def test_startup_removes_orphan_scope_rows_in_batches(self):
        rows = 1201
        with contextlib.closing(self.server.store.connect()) as db, db:
            db.executemany("INSERT INTO todo_scopes(todo,kind,shared_at,migrated) VALUES(?,'standalone',1,1)",
                           [(f'ghost-todo-{index}',) for index in range(rows)])
            db.execute("INSERT INTO todo_scopes(todo,kind,shared_at,migrated) VALUES(?,'standalone',1,0)",
                       (self.todo,))
        log = self.restart()
        with contextlib.closing(self.server.store.connect()) as db:
            remaining = db.execute("SELECT COUNT(*) FROM todo_scopes WHERE todo LIKE 'ghost-%'").fetchone()[0]
        self.assertEqual(remaining, 0)
        self.assertIn(f'removed orphan rows from todo_scopes: {rows} row(s)', log)
        # The row of a real Todo is untouched.
        self.assertEqual(self.scope_row(self.todo), {'kind': 'standalone', 'shared_at': 1, 'migrated': 0})
        self.assertEqual(self.scope(), 'standalone')
