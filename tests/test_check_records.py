"""Verify the operation record written each time an item is checked or unchecked."""
import concurrent.futures
import contextlib
import threading
import time

from test_collaboration import CollaborationFixture


class CheckRecordsAPI(CollaborationFixture):
    def snapshot_item(self, token=None, item_id=None):
        todo = next(todo for todo in self.ok('/state', token=token or self.owner)['todos'] if todo['id'] == self.todo)
        return next(item for item in todo['items'] if item['id'] == (item_id or self.item))

    def test_checking_an_item_records_the_actor_action_and_time(self):
        owner = self.ok('/state', token=self.owner)['user']
        before = int(time.time() * 1000)
        self.assertEqual(self.ok(self.base + 'check', {'itemId': self.item, 'done': True}, self.owner), {})
        item = self.snapshot_item()
        self.assertTrue(item['done'])
        self.assertEqual(item['recordCount'], 1)
        self.assertEqual({key: item['lastRecord'][key] for key in ('actorId', 'actorName', 'action')},
                         {'actorId': owner['id'], 'actorName': '林夏', 'action': 'check'})
        self.assertGreaterEqual(item['lastRecord']['at'], before)
        self.assertLessEqual(item['lastRecord']['at'], int(time.time() * 1000))

    def test_unchecking_appends_a_record_and_repeating_a_state_adds_none(self):
        self.share()
        owner = self.ok('/state', token=self.owner)['user']
        peer = self.ok('/state', token=self.peer)['user']
        self.assertEqual((self.snapshot_item()['recordCount'], self.snapshot_item()['lastRecord']), (0, None))

        self.ok(self.base + 'check', {'itemId': self.item, 'done': True}, self.owner)
        # A second device that has not refreshed yet sends the same target state.
        self.ok(self.base + 'check', {'itemId': self.item, 'done': True}, self.peer)
        item = self.snapshot_item(self.peer)
        self.assertEqual(item['recordCount'], 1)
        self.assertEqual(item['lastRecord']['actorId'], owner['id'])

        self.ok(self.base + 'check', {'itemId': self.item, 'done': False}, self.peer)
        item = self.snapshot_item(self.peer)
        self.assertFalse(item['done'])
        self.assertEqual(item['recordCount'], 2)
        self.assertEqual({key: item['lastRecord'][key] for key in ('actorId', 'actorName', 'action')},
                         {'actorId': peer['id'], 'actorName': '周宁', 'action': 'uncheck'})

        self.ok(self.base + 'check', {'itemId': self.item, 'done': False}, self.owner)
        self.assertEqual(self.snapshot_item()['recordCount'], 2)

    def test_history_endpoint_returns_every_record_of_one_item_oldest_first(self):
        self.share()
        self.ok(self.base + 'check', {'itemId': self.item, 'done': True}, self.owner)
        self.ok(self.base + 'check', {'itemId': self.item, 'done': False}, self.peer)
        self.ok(self.base + 'check', {'itemId': self.item, 'done': True}, self.peer)
        other = self.ok(self.base + 'items', {'text': '另一条事项', 'requestId': 'other-item'}, self.owner)['id']
        self.ok(self.base + 'check', {'itemId': other, 'done': True}, self.owner)

        records = self.ok(self.base + 'records?itemId=' + self.item, token=self.peer)['records']
        self.assertEqual([(record['actorName'], record['action']) for record in records],
                         [('林夏', 'check'), ('周宁', 'uncheck'), ('周宁', 'check')])
        self.assertEqual([record['at'] for record in records], sorted(record['at'] for record in records))
        self.assertEqual(len({record['id'] for record in records}), 3)

        only = self.ok(self.base + 'records?itemId=' + other, token=self.peer)['records']
        self.assertEqual([record['actorName'] for record in only], ['林夏'])
        self.assertEqual(only[0]['id'], self.snapshot_item(item_id=other)['lastRecord']['id'])

    def test_history_endpoint_requires_membership_and_an_item_of_this_todo(self):
        self.share()
        other_todo = self.ok('/todos', {'title': '另一张清单'}, self.owner)['id']
        other_item = self.ok('/todos/' + other_todo + '/items',
                             {'text': '别处的事项', 'requestId': 'elsewhere'}, self.owner)['id']
        outsider = self.ok('/register', {'username': '外人', 'password': 'sample-3'})['token']
        path = self.base + 'records?itemId=' + self.item

        for token, status in (('', 401), ('invalid-token', 401)):
            self.assertEqual(self.call(path, token=token), (401, {'error': '请重新登录'}))
        self.assertEqual(self.call(path, token=outsider), (403, {'error': '你没有访问这张 Todo 的权限'}))
        self.assertEqual(self.call('/todos/' + other_todo + '/records?itemId=' + other_item, token=self.peer),
                         (403, {'error': '你没有访问这张 Todo 的权限'}))
        for item_id in (other_item, 'missing'):
            status, result = self.call(self.base + 'records?itemId=' + item_id, token=self.peer)
            self.assertEqual((status, result), (404, {'error': '事项不存在'}))
        for query in ('', '?itemId=', '?itemId=' + 'x' * 129):
            self.assertEqual(self.call(self.base + 'records' + query, token=self.peer)[0], 400)
        self.assertEqual(self.call(self.base + 'check', {'itemId': 'missing', 'done': True}, self.peer),
                         (404, {'error': '事项不存在'}))

    def test_deleting_an_item_or_its_todo_removes_the_records(self):
        self.share()
        peer_item = self.ok(self.base + 'items', {'text': '协作事项', 'requestId': 'peer-item'}, self.peer)['id']
        for item_id in (self.item, peer_item):
            self.ok(self.base + 'check', {'itemId': item_id, 'done': True}, self.owner)
        with contextlib.closing(self.server.store.connect()) as db:
            self.assertEqual(db.execute('SELECT COUNT(*) FROM item_records').fetchone()[0], 2)
        self.ok(self.base + 'delete-item', {'itemId': peer_item, 'requestId': 'delete-peer-item'}, self.peer)
        with contextlib.closing(self.server.store.connect()) as db:
            self.assertEqual(db.execute('SELECT COUNT(*) FROM item_records').fetchone()[0], 1)
        self.ok(self.base + 'delete', {'requestId': 'delete-todo'}, self.owner)
        with contextlib.closing(self.server.store.connect()) as db:
            self.assertEqual(db.execute('SELECT COUNT(*) FROM item_records').fetchone()[0], 0)

    def test_legacy_delete_statements_still_remove_the_records(self):
        # A rolled-back service deletes items without knowing the records table.
        self.ok(self.base + 'check', {'itemId': self.item, 'done': True}, self.owner)
        with contextlib.closing(self.server.store.connect()) as db, db:
            db.execute('DELETE FROM items WHERE todo=? AND id=?', (self.todo, self.item))
            self.assertEqual(db.execute('SELECT COUNT(*) FROM item_records').fetchone()[0], 0)

    def test_checking_while_someone_else_holds_the_lock_writes_no_record(self):
        self.share()
        self.ok(self.base + 'lock', {}, self.peer)
        self.assertEqual(self.call(self.base + 'check', {'itemId': self.item, 'done': True}, self.owner)[0], 423)
        self.assertEqual(self.snapshot_item()['recordCount'], 0)

    def test_opposite_checks_from_two_members_record_one_change_each(self):
        self.share()
        ready = threading.Barrier(2)

        def toggle(token, done):
            ready.wait()
            return self.call(self.base + 'check', {'itemId': self.item, 'done': done}, token)[0]

        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            outcomes = list(pool.map(lambda pair: toggle(*pair), [(self.owner, True), (self.peer, False)]))
        self.assertEqual(outcomes, [200, 200])
        item = self.snapshot_item()
        actions = [record['action'] for record in
                  self.ok(self.base + 'records?itemId=' + self.item, token=self.owner)['records']]
        # The item starts unchecked, so whichever request lands first, the log holds
        # exactly the state changes that happened and ends with the current state.
        self.assertEqual(actions, ['check'] if item['done'] else ['check', 'uncheck'])
        self.assertEqual(item['recordCount'], len(actions))
        self.assertEqual(item['done'], item['lastRecord']['action'] == 'check')

    def test_actor_name_is_resolved_now_and_survives_member_removal(self):
        self.share()
        self.ok(self.base + 'check', {'itemId': self.item, 'done': True}, self.peer)
        self.assertEqual(self.call('/me', {'name': '周宁的新名字'}, self.peer, 'PATCH')[0], 200)
        self.assertEqual(self.snapshot_item()['lastRecord']['actorName'], '周宁的新名字')
        self.assertEqual(self.ok(self.base + 'records?itemId=' + self.item, token=self.owner)['records'][0]['actorName'],
                         '周宁的新名字')

        self.ok(self.base + 'remove-member', {'userId': self.peer_id}, self.owner)
        item = self.snapshot_item()
        self.assertEqual(item['lastRecord']['actorName'], '周宁的新名字')
        self.assertNotIn('avatarUrl', item['lastRecord'])
        self.assertEqual([record['actorName'] for record in
                          self.ok(self.base + 'records?itemId=' + self.item, token=self.owner)['records']],
                         ['周宁的新名字'])
