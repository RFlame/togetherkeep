"""Exercise the real HTTP API with independent login sessions and SQLite."""
import concurrent.futures
import contextlib
import json
import sys
import tempfile
import threading
import unittest
from pathlib import Path
from urllib.error import HTTPError
from urllib.request import Request, urlopen

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'service'))
from server import Database, Handler, ThreadingHTTPServer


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
