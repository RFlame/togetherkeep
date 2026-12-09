"""TogetherKeep collaboration service. Run with Python 3.8+."""
import argparse
import base64
import binascii
import contextlib
import hashlib
import hmac
import json
import secrets
import sqlite3
import sys
import time
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlsplit

LEASE_SECONDS = 60
SESSION_SECONDS = 30 * 24 * 3600
INVITE_SECONDS = 24 * 3600
HASH_ROUNDS = 310000
AVATAR_MAX_BYTES = 256 * 1024
PROFILE_FIELDS = ('name', 'avatar', 'gender')
AVATAR_SIGNATURES = {
    'data:image/jpeg;base64': b'\xff\xd8\xff',
    'data:image/png;base64': b'\x89PNG\r\n\x1a\n',
}

SCHEMA = """
CREATE TABLE IF NOT EXISTS users(
 id TEXT PRIMARY KEY, name TEXT UNIQUE NOT NULL, salt BLOB NOT NULL, password BLOB NOT NULL);
CREATE TABLE IF NOT EXISTS sessions(
 token TEXT PRIMARY KEY, user_id TEXT NOT NULL REFERENCES users(id), until REAL NOT NULL);
CREATE TABLE IF NOT EXISTS todos(
 id TEXT PRIMARY KEY, owner TEXT NOT NULL REFERENCES users(id), title TEXT NOT NULL, created_at INTEGER,
 title_version INTEGER NOT NULL DEFAULT 1);
CREATE TABLE IF NOT EXISTS members(
 todo TEXT NOT NULL REFERENCES todos(id), user_id TEXT NOT NULL REFERENCES users(id), PRIMARY KEY(todo,user_id));
CREATE INDEX IF NOT EXISTS membership_by_user ON members(user_id);
CREATE TABLE IF NOT EXISTS items(
 id TEXT PRIMARY KEY, todo TEXT NOT NULL REFERENCES todos(id), text TEXT NOT NULL, done INTEGER DEFAULT 0 NOT NULL,
 version INTEGER DEFAULT 1 NOT NULL, created_at INTEGER, creator TEXT REFERENCES users(id));
CREATE INDEX IF NOT EXISTS items_by_todo ON items(todo);
CREATE TABLE IF NOT EXISTS leases(
 todo TEXT PRIMARY KEY REFERENCES todos(id), session TEXT NOT NULL REFERENCES sessions(token) ON DELETE CASCADE,
 secret TEXT NOT NULL, until REAL NOT NULL);
CREATE TABLE IF NOT EXISTS invitations(
 code TEXT PRIMARY KEY, todo TEXT NOT NULL REFERENCES todos(id), until REAL NOT NULL);
CREATE TABLE IF NOT EXISTS receipts(
 user_id TEXT NOT NULL REFERENCES users(id), request_id TEXT NOT NULL, fingerprint TEXT NOT NULL,
 response TEXT NOT NULL, PRIMARY KEY(user_id,request_id));
CREATE TABLE IF NOT EXISTS user_profiles(
 user_id TEXT PRIMARY KEY REFERENCES users(id), name TEXT, avatar TEXT, gender TEXT);
"""


class Problem(Exception):
    def __init__(self, status, message):
        super().__init__(message)
        self.status = status


def digest(value):
    return hashlib.sha256(value.encode()).hexdigest()


def field(body, key, limit, label, strip=True):
    value = body.get(key)
    if not isinstance(value, str):
        raise Problem(400, '请填写' + label)
    if strip:
        value = value.strip()
    if not value or len(value) > limit:
        raise Problem(400, label + '为空或超过长度限制')
    return value


def new_id():
    return str(uuid.uuid4())


def profile_avatar(value):
    if value is None:
        return None
    if not isinstance(value, str):
        raise Problem(400, '头像格式无效')
    prefix, _, encoded = value.partition(',')
    signature = AVATAR_SIGNATURES.get(prefix)
    if signature is None:
        raise Problem(400, '头像必须是 JPEG 或 PNG')
    try:
        decoded = base64.b64decode(encoded, validate=True)
    except (ValueError, binascii.Error):
        raise Problem(400, '头像编码无效')
    if len(decoded) > AVATAR_MAX_BYTES:
        raise Problem(413, '头像超过 256 KiB')
    if not decoded.startswith(signature):
        raise Problem(400, '头像格式无效')
    return prefix + ',' + base64.b64encode(decoded).decode('ascii')


class Database:
    def __init__(self, path):
        self.path = str(path)
        with contextlib.closing(self.connect()) as db:
            db.execute('PRAGMA journal_mode=WAL')
            db.executescript(SCHEMA)
            with db:
                db.execute('BEGIN IMMEDIATE')
                for table, additions in (
                    ('todos', {'created_at': 'INTEGER', 'title_version': 'INTEGER NOT NULL DEFAULT 1'}),
                    ('items', {'created_at': 'INTEGER', 'creator': 'TEXT REFERENCES users(id)'}),
                ):
                    columns = {row['name'] for row in db.execute(f'PRAGMA table_info({table})')}
                    for column, definition in additions.items():
                        if column not in columns:
                            db.execute(f'ALTER TABLE {table} ADD COLUMN {column} {definition}')

    def connect(self):
        db = sqlite3.connect(self.path, timeout=10)
        db.row_factory = sqlite3.Row
        db.execute('PRAGMA foreign_keys=ON')
        return db

    def request(self, method, path, token, body):
        if (method, path) == ('GET', '/health'):
            return {'status': 'ok'}
        if method == 'POST' and path in ('/register', '/login'):
            return self.authenticate(path, body)
        with contextlib.closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE' if method in ('POST', 'PATCH') else 'BEGIN')
            now = time.time()
            session = digest(token)
            user = db.execute('SELECT u.id,COALESCE(p.name,u.name) AS name FROM sessions s '
                              'JOIN users u ON u.id=s.user_id LEFT JOIN user_profiles p ON p.user_id=u.id '
                              'WHERE s.token=? AND s.until>?', (session, now)).fetchone()
            if not user:
                raise Problem(401, '请重新登录')
            caller = AccountRequest(db, user, session, now)
            if method == 'GET' and path == '/state':
                return caller.state()
            if path == '/me' and method in ('GET', 'PATCH'):
                return caller.profile(body if method == 'PATCH' else {})
            if method == 'GET':
                parts = path.split('/')
                if len(parts) == 4 and parts[1] == 'users' and parts[2] and parts[3] == 'profile':
                    return caller.collaborator_profile(parts[2])
            if method == 'POST':
                return caller.change(path, body)
            raise Problem(404, '接口不存在')

    def authenticate(self, path, body):
        name = field(body, 'username', 40, '用户名')
        password = field(body, 'password', 128, '密码', False)
        with contextlib.closing(self.connect()) as db, db:
            if path == '/register':
                if len(password) < 6:
                    raise Problem(400, '密码至少需要 6 个字符')
                uid = new_id()
                salt = secrets.token_bytes(16)
                hashed = hashlib.pbkdf2_hmac('sha256', password.encode(), salt, HASH_ROUNDS)
                try:
                    db.execute('INSERT INTO users VALUES(?,?,?,?)', (uid, name, salt, hashed))
                except sqlite3.IntegrityError:
                    raise Problem(409, '该用户名已被使用')
            else:
                user = db.execute('SELECT u.id,u.salt,u.password,COALESCE(p.name,u.name) AS name '
                                  'FROM users u LEFT JOIN user_profiles p ON p.user_id=u.id WHERE u.name=?',
                                  (name,)).fetchone()
                salt = user['salt'] if user else bytes(16)
                hashed = hashlib.pbkdf2_hmac('sha256', password.encode(), salt, HASH_ROUNDS)
                if not user or not hmac.compare_digest(user['password'], hashed):
                    raise Problem(401, '用户名或密码错误')
                uid = user['id']
                name = user['name']
            token = secrets.token_urlsafe(32)
            now = time.time()
            db.execute('DELETE FROM sessions WHERE until<=?', (now,))
            db.execute('INSERT INTO sessions VALUES(?,?,?)', (digest(token), uid, now + SESSION_SECONDS))
            return {'token': token, 'user': {'id': uid, 'name': name}}


class AccountRequest:
    """One authenticated API operation, inside one SQLite transaction."""
    def __init__(self, db, user, session, now):
        self.db = db
        self.user = dict(user)
        self.uid = user['id']
        self.session = session
        self.now = now

    def profile(self, changes):
        if changes.keys() - PROFILE_FIELDS:
            raise Problem(400, '仅可更新姓名、头像和性别')
        row = self.db.execute('SELECT name,avatar,gender FROM user_profiles WHERE user_id=?',
                              (self.uid,)).fetchone()
        values = dict(row) if row else dict.fromkeys(PROFILE_FIELDS)
        if 'name' in changes:
            values['name'] = field(changes, 'name', 40, '姓名')
        if 'avatar' in changes:
            values['avatar'] = profile_avatar(changes['avatar'])
        if 'gender' in changes:
            gender = changes['gender']
            if gender not in (None, 'male', 'female', 'other'):
                raise Problem(400, '性别选项无效')
            values['gender'] = gender
        if changes:
            self.db.execute('INSERT OR REPLACE INTO user_profiles(user_id,name,avatar,gender) VALUES(?,?,?,?)',
                            (self.uid, values['name'], values['avatar'], values['gender']))
        return {'user': dict(values, id=self.uid, name=values['name'] or self.user['name'])}

    def collaborator_profile(self, user_id):
        user = self.db.execute(
            'SELECT u.id,COALESCE(p.name,u.name) AS name,p.avatar,p.gender '
            'FROM users u LEFT JOIN user_profiles p ON p.user_id=u.id '
            'WHERE u.id=? AND EXISTS ('
            'SELECT 1 FROM members mine JOIN members theirs ON theirs.todo=mine.todo '
            'WHERE mine.user_id=? AND theirs.user_id=u.id)',
            (user_id, self.uid),
        ).fetchone()
        if user is None:
            raise Problem(404, '资料不存在')
        return {'user': dict(user)}

    def active_lease(self, tid):
        return self.db.execute('SELECT l.*,u.id AS user_id,COALESCE(p.name,u.name) AS name '
                               'FROM leases l JOIN sessions s ON s.token=l.session '
                               'JOIN users u ON u.id=s.user_id LEFT JOIN user_profiles p ON p.user_id=u.id '
                               'WHERE l.todo=? AND l.until>? AND s.until>?',
                               (tid, self.now, self.now)).fetchone()

    def snapshot(self, todo):
        tid = todo['id']
        members = self.db.execute('SELECT u.id,COALESCE(p.name,u.name) AS name '
                                  'FROM members m JOIN users u ON m.user_id=u.id '
                                  'LEFT JOIN user_profiles p ON p.user_id=u.id '
                                  'WHERE m.todo=? ORDER BY m.rowid', (tid,))
        items = self.db.execute('SELECT id,text,done,version,created_at AS createdAt,creator AS creatorId FROM items '
                                'WHERE todo=? ORDER BY rowid', (tid,))
        lease = self.active_lease(tid)
        lock = {'userId': lease['user_id'], 'name': lease['name'],
                'mine': lease['session'] == self.session} if lease else None
        return {'id': tid, 'title': todo['title'], 'titleVersion': todo['title_version'],
                'ownerId': todo['owner'], 'createdAt': todo['created_at'],
                'members': [dict(row) for row in members],
                'items': [dict(row, done=bool(row['done'])) for row in items], 'lock': lock}

    def state(self):
        todos = self.db.execute('SELECT t.* FROM todos t JOIN members m ON m.todo=t.id '
                                'WHERE m.user_id=? ORDER BY t.rowid DESC', (self.uid,))
        return {'user': self.user, 'todos': [self.snapshot(row) for row in todos]}

    def change(self, path, body):
        if path == '/logout':
            self.db.execute('DELETE FROM sessions WHERE token=?', (self.session,))
            return {}
        if path == '/todos':
            return self.create_todo(body)
        if path == '/join':
            return self.join(body)
        parts = path.strip('/').split('/')
        if len(parts) != 3 or parts[0] != 'todos':
            raise Problem(404, '接口不存在')
        _, tid, action = parts
        if action in ('delete', 'delete-item'):
            return self.delete(tid, action, body)
        todo = self.member_todo(tid)
        if action in ('invite', 'remove-member'):
            return self.manage_members(todo, action, body)
        lease = self.active_lease(tid)
        if action == 'edit-title':
            return self.edit_title(tid, body, lease)
        if action == 'lock':
            if lease:
                raise Problem(423, lease['name'] + '正在编辑')
            secret = secrets.token_urlsafe(32)
            self.db.execute('INSERT OR REPLACE INTO leases VALUES(?,?,?,?)',
                            (tid, self.session, digest(secret), self.now + LEASE_SECONDS))
            return {'lease': secret, 'todo': self.snapshot(todo)}
        if action in ('renew', 'unlock'):
            self.require_lease(lease, body)
            if action == 'renew':
                self.db.execute('UPDATE leases SET until=? WHERE todo=?', (self.now + LEASE_SECONDS, tid))
            else:
                self.db.execute('DELETE FROM leases WHERE todo=?', (tid,))
            return {}
        if action in ('items', 'edit'):
            return self.submit(tid, action, body, lease)
        if action == 'check':
            self.require_writable(lease)
            done = body.get('done')
            if type(done) is not bool:
                raise Problem(400, '勾选值必须是布尔值')
            iid = field(body, 'itemId', 128, '事项 ID')
            updated = self.db.execute('UPDATE items SET done=? WHERE todo=? AND id=?', (done, tid, iid))
            if not updated.rowcount:
                raise Problem(404, '事项不存在')
            return {}
        raise Problem(404, '接口不存在')

    def member_todo(self, tid):
        todo = self.db.execute('SELECT t.* FROM todos t JOIN members m ON m.todo=t.id '
                               'WHERE t.id=? AND m.user_id=?', (tid, self.uid)).fetchone()
        if not todo:
            raise Problem(403, '你没有访问这张 Todo 的权限')
        return todo

    def manage_members(self, todo, action, body):
        if todo['owner'] != self.uid:
            raise Problem(403, '仅创建者可以管理成员')
        tid = todo['id']
        if action == 'invite':
            code = secrets.token_hex(8).upper()
            self.db.execute('DELETE FROM invitations WHERE until<=?', (self.now,))
            self.db.execute('INSERT INTO invitations VALUES(?,?,?)', (digest(code), tid, self.now + INVITE_SECONDS))
            return {'code': code}
        uid = field(body, 'userId', 128, '成员 ID')
        if uid == self.uid:
            raise Problem(400, '创建者必须保留在清单中')
        self.db.execute('DELETE FROM members WHERE todo=? AND user_id=?', (tid, uid))
        self.db.execute('DELETE FROM leases WHERE todo=? AND session IN (SELECT token FROM sessions WHERE user_id=?)',
                        (tid, uid))
        return {}

    def join(self, body):
        code = digest(field(body, 'code', 128, '邀请码').upper())
        invite = self.db.execute('SELECT todo FROM invitations WHERE code=? AND until>?', (code, self.now)).fetchone()
        if not invite:
            raise Problem(404, '邀请码无效、已使用或已过期')
        tid = invite['todo']
        joined = self.db.execute('INSERT OR IGNORE INTO members VALUES(?,?)', (tid, self.uid))
        if joined.rowcount:
            self.db.execute('DELETE FROM invitations WHERE code=?', (code,))
        return {'id': tid}

    def require_writable(self, lease):
        if lease and lease['session'] != self.session:
            raise Problem(423, lease['name'] + '正在编辑，当前只读')

    def require_lease(self, lease, body):
        secret = field(body, 'lease', 256, '编辑凭据')
        if not lease or lease['session'] != self.session or not hmac.compare_digest(lease['secret'], digest(secret)):
            raise Problem(409, '编辑锁已失效，请重新获取并核对最新内容')

    def delete(self, tid, action, body):
        iid = field(body, 'itemId', 128, '事项 ID') if action == 'delete-item' else None
        rid = field(body, 'requestId', 128, '操作 ID')
        signature = digest(json.dumps([tid, action, iid]))
        # The account-scoped receipt also covers a retry after the Todo's membership is gone.
        receipt = self.receipt(rid, signature)
        if receipt is not None:
            return receipt
        todo = self.member_todo(tid)
        if iid is not None:
            item = self.db.execute('SELECT creator FROM items WHERE todo=? AND id=?', (tid, iid)).fetchone()
            if not item:
                raise Problem(404, '事项不存在')
            if item['creator'] != self.uid:
                raise Problem(403, '仅事项创建者可以删除')
        elif todo['owner'] != self.uid:
            raise Problem(403, '仅 Todo 创建者可以删除')
        self.require_writable(self.active_lease(tid))
        if iid is not None:
            self.db.execute('DELETE FROM items WHERE todo=? AND id=?', (tid, iid))
        else:
            self.db.execute('DELETE FROM items WHERE todo=?', (tid,))
            self.db.execute('DELETE FROM invitations WHERE todo=?', (tid,))
            self.db.execute('DELETE FROM leases WHERE todo=?', (tid,))
            self.db.execute('DELETE FROM members WHERE todo=?', (tid,))
            self.db.execute('DELETE FROM todos WHERE id=?', (tid,))
        self.record_receipt(rid, signature, {})
        return {}

    def edit_title(self, tid, body, lease):
        title = field(body, 'title', 120, 'Todo 标题')
        version = body.get('version')
        if type(version) is not int or not (0 < version < 2**63):
            raise Problem(400, '标题版本无效')
        rid = field(body, 'requestId', 128, '操作 ID')
        signature = digest(json.dumps([tid, 'edit-title', version, title], ensure_ascii=False))
        receipt = self.receipt(rid, signature)
        if receipt is not None:
            return receipt
        self.require_lease(lease, body)
        changed = self.db.execute('UPDATE todos SET title=?,title_version=title_version+1 '
                                  'WHERE id=? AND title_version=?', (title, tid, version))
        if not changed.rowcount:
            raise Problem(409, '标题已更新，请查看最新版并确认草稿')
        self.db.execute('DELETE FROM leases WHERE todo=?', (tid,))
        self.record_receipt(rid, signature, {})
        return {}

    def receipt(self, rid, signature):
        receipt = self.db.execute('SELECT * FROM receipts WHERE user_id=? AND request_id=?', (self.uid, rid)).fetchone()
        if receipt:
            if not hmac.compare_digest(receipt['fingerprint'], signature):
                raise Problem(409, '操作 ID 已用于另一份内容')
            return json.loads(receipt['response'])
        return None

    def record_receipt(self, rid, signature, result):
        self.db.execute('INSERT INTO receipts VALUES(?,?,?,?)', (self.uid, rid, signature, json.dumps(result)))

    def create_todo(self, body):
        title = field(body, 'title', 120, 'Todo 标题')
        rid = field(body, 'requestId', 128, '操作 ID') if 'requestId' in body else None
        signature = digest(json.dumps(['/todos', title], ensure_ascii=False))
        if rid:
            receipt = self.receipt(rid, signature)
            if receipt is not None:
                return receipt
        tid = new_id()
        self.db.execute('INSERT INTO todos(id,owner,title,created_at) VALUES(?,?,?,?)',
                        (tid, self.uid, title, int(self.now * 1000)))
        self.db.execute('INSERT INTO members VALUES(?,?)', (tid, self.uid))
        result = {'id': tid}
        if rid:
            self.record_receipt(rid, signature, result)
        return result

    def submit(self, tid, action, body, lease):
        text = field(body, 'text', 16000, '事项正文')
        rid = field(body, 'requestId', 128, '操作 ID')
        iid = None
        version = None
        if action == 'edit':
            iid = field(body, 'itemId', 128, '事项 ID')
            version = body.get('version')
            if type(version) is not int or not (0 < version < 2**63):
                raise Problem(400, '正文版本无效')
        signature = digest(json.dumps([tid, action, iid, version, text], ensure_ascii=False))
        receipt = self.receipt(rid, signature)
        if receipt is not None:
            return receipt
        if action == 'items':
            self.require_writable(lease)
            iid = new_id()
            self.db.execute('INSERT INTO items(id,todo,text,created_at,creator) VALUES(?,?,?,?,?)',
                            (iid, tid, text, int(self.now * 1000), self.uid))
            result = {'id': iid}
        else:
            self.require_lease(lease, body)
            row = self.db.execute('UPDATE items SET text=?,version=version+1 WHERE todo=? AND id=? AND version=?',
                                  (text, tid, iid, version))
            if not row.rowcount:
                raise Problem(409, '正文已更新，请查看最新版并确认草稿')
            self.db.execute('DELETE FROM leases WHERE todo=?', (tid,))
            result = {}
        self.record_receipt(rid, signature, result)
        return result


class Handler(BaseHTTPRequestHandler):
    server_version = 'TogetherKeep'
    def handle_request(self):
        try:
            self.connection.settimeout(15)
            length = int(self.headers.get('Content-Length', '0'))
            path = urlsplit(self.path).path
            limit = 360000 if (self.command, path) == ('PATCH', '/me') else 256000
            if not 0 <= length <= limit:
                raise Problem(413, '请求正文过大')
            body = json.loads(self.rfile.read(length).decode('utf-8')) if length else {}
            if not isinstance(body, dict):
                raise Problem(400, '请提交 JSON 对象')
            auth = self.headers.get('Authorization', '')
            token = auth[7:] if auth.startswith('Bearer ') else ''
            response = self.server.store.request(self.command, path, token, body)
            status = 200
        except Problem as exc:
            status, response = exc.status, {'error': str(exc)}
        except (ValueError, UnicodeError):
            status, response = 400, {'error': '请求格式无效'}
        except sqlite3.OperationalError as exc:
            print('Database operation:', exc, file=sys.stderr)
            status, response = 503, {'error': '数据服务暂不可用，请重试'}
        data = json.dumps(response, ensure_ascii=False).encode()
        self.send_response(status)
        self.send_header('Content-Type', 'application/json; charset=utf-8')
        self.send_header('Content-Length', str(len(data)))
        self.send_header('Cache-Control', 'no-store')
        self.end_headers()
        self.wfile.write(data)

    do_GET = handle_request
    do_POST = handle_request
    do_PATCH = handle_request


def main():
    parser = argparse.ArgumentParser(description='TogetherKeep collaboration API')
    parser.add_argument('--host', default='127.0.0.1')
    parser.add_argument('--port', type=int, default=8787)
    parser.add_argument('--db', type=Path, default=Path(__file__).resolve().parent / 'data' / 'togetherkeep.sqlite3')
    args = parser.parse_args()
    args.db.parent.mkdir(exist_ok=True, parents=True)
    with ThreadingHTTPServer((args.host, args.port), Handler) as server:
        server.store = Database(args.db)
        print('TogetherKeep listening at http://%s:%s' % server.server_address[:2], flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == '__main__':
    main()
