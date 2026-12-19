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
from http.cookies import SimpleCookie
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

from beta import BetaError, BetaHTTPResponse, BetaService

LEASE_SECONDS = 60
SESSION_SECONDS = 30 * 24 * 3600
INVITE_SECONDS = 24 * 3600
HASH_ROUNDS = 310000
AVATAR_MAX_BYTES = 256 * 1024
MAX_MEMBERS = 50
ORPHAN_BATCH = 500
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

COLLAB_SCHEMA = """
CREATE TABLE IF NOT EXISTS member_joined(
 todo TEXT NOT NULL, user_id TEXT NOT NULL, joined_at INTEGER NOT NULL, PRIMARY KEY(todo,user_id));
CREATE TABLE IF NOT EXISTS todo_archives(
 todo TEXT NOT NULL, user_id TEXT NOT NULL, archived_at INTEGER NOT NULL, PRIMARY KEY(todo,user_id));
CREATE TABLE IF NOT EXISTS targeted_invites(
 id TEXT PRIMARY KEY, todo TEXT NOT NULL, inviter TEXT NOT NULL, invitee TEXT NOT NULL,
 status TEXT NOT NULL DEFAULT 'pending', created_at INTEGER NOT NULL, expires_at INTEGER NOT NULL,
 responded_at INTEGER, UNIQUE(todo,invitee));
CREATE INDEX IF NOT EXISTS invites_by_invitee ON targeted_invites(invitee,status);
CREATE INDEX IF NOT EXISTS invites_by_todo ON targeted_invites(todo);
CREATE INDEX IF NOT EXISTS archives_by_user ON todo_archives(user_id);
CREATE INDEX IF NOT EXISTS member_joined_by_user ON member_joined(user_id);
CREATE TABLE IF NOT EXISTS todo_scopes(
 todo TEXT PRIMARY KEY, kind TEXT NOT NULL DEFAULT 'standalone' CHECK(kind IN ('personal','standalone')),
 shared_at INTEGER, migrated INTEGER NOT NULL DEFAULT 0);
"""

# The foreign key cascades on item deletion, so a rolled-back service still cleans up.
RECORDS_SCHEMA = """
CREATE TABLE IF NOT EXISTS item_records(
 id TEXT PRIMARY KEY, item TEXT NOT NULL REFERENCES items(id) ON DELETE CASCADE,
 actor TEXT NOT NULL REFERENCES users(id), action TEXT NOT NULL CHECK(action IN ('check','uncheck')),
 at INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS item_records_by_item ON item_records(item);
"""

# Select avatar presence for JSON responses without reading the image into each snapshot.
PERSON_COLUMNS = 'u.id,COALESCE(p.name,u.name) AS name,p.avatar IS NOT NULL AS has_avatar'
PERSON_JOIN = 'JOIN users u ON u.id={key} LEFT JOIN user_profiles p ON p.user_id=u.id '


def person(row):
    return {'id': row['id'], 'name': row['name'],
            'avatarUrl': '/users/' + row['id'] + '/avatar' if row['has_avatar'] else None}


def check_record(row):
    return {'id': row['id'], 'actorId': row['actor'], 'actorName': row['actor_name'],
            'action': row['action'], 'at': row['at']}


class Problem(Exception):
    def __init__(self, status, message, code=None, **details):
        super().__init__(message)
        self.status = status
        self.code = code
        self.details = details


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


def invalid_invitees(user_ids):
    return Problem(400, '部分协作人不可用', 'invalid_invitee', invalidUserIds=user_ids)


def missing_invite():
    return Problem(404, '邀请不存在或已处理', 'invite_not_found')


def collab_path(method, path):
    """True for collaboration paths, including when the body is unavailable."""
    parts = path.split('/') if method == 'GET' else path.strip('/').split('/')
    if method == 'GET':
        return path in ('/collaborators/recent', '/invites') or (
            len(parts) == 4 and parts[1] == 'users' and bool(parts[2]) and parts[3] == 'avatar')
    if method != 'POST':
        return False
    if path in ('/todos', '/invites/preview'):
        return True
    if len(parts) == 3:
        return ((parts[0] == 'todos' and parts[2] in ('invites', 'archive', 'unarchive')) or
                (parts[0] == 'invites' and parts[2] in ('accept', 'decline')))
    return len(parts) == 5 and parts[0] == 'todos' and parts[2] == 'invites' and parts[4] == 'withdraw'


def uses_collab_errors(method, path, body):
    # A parsed POST /todos opts into collaboration codes only with `invitees`.
    # Oversized requests cannot be parsed, so that branch uses collab_path.
    if method == 'POST' and path == '/todos':
        return isinstance(body, dict) and 'invitees' in body
    return collab_path(method, path)


def integrity_problem(exc):
    """Split retryable uniqueness races from server-side data faults."""
    message = str(exc)
    if 'UNIQUE constraint failed' in message or 'PRIMARY KEY' in message:
        return 409, '数据冲突，请重试', 'request_conflict'
    return 503, '数据服务暂不可用，请重试', 'service_unavailable'


def weak_etag_match(header, etag):
    """RFC 7232 weak comparison over a comma-separated If-None-Match value."""
    if not header or not etag:
        return False
    for candidate in header.split(','):
        candidate = candidate.strip()
        if candidate == '*':
            return True
        if candidate[:2].upper() == 'W/':
            candidate = candidate[2:].strip()
        if candidate == etag:
            return True
    return False


def batched_migration(db, statement, description):
    """Run LIMITed writes in independent transactions until they stop changing rows."""
    total = 0
    while True:
        with db:
            changed = db.execute(statement).rowcount
        total += changed
        if changed < ORPHAN_BATCH:
            break
    if total:
        print(f'Startup migration: {description}: {total} row(s)', file=sys.stderr)
    return total


def cleanup_orphans(db):
    # An old server deletes Todos without knowing the collaboration tables.
    for table in ('targeted_invites', 'todo_archives', 'member_joined', 'todo_scopes'):
        batched_migration(
            db,
            f'DELETE FROM {table} WHERE rowid IN (SELECT rowid FROM {table} '
            f'WHERE todo NOT IN (SELECT id FROM todos) LIMIT {ORPHAN_BATCH})',
            f'removed orphan rows from {table}',
        )


def backfill_member_invites(db):
    # PR #21 could add a member without resolving an older declined/expired invite.
    batched_migration(
        db,
        "UPDATE targeted_invites SET status='accepted',responded_at=NULL "
        'WHERE rowid IN (SELECT i.rowid FROM targeted_invites i JOIN members m '
        "ON m.todo=i.todo AND m.user_id=i.invitee "
        "WHERE NOT (i.status='accepted' AND i.responded_at IS NULL) "
        f'LIMIT {ORPHAN_BATCH})',
        'accepted historical invites for existing members',
    )


def backfill_todo_scopes(db):
    # PRD 11.2: any historical sharing evidence makes a Todo standalone for good.
    # The NOT EXISTS filter keeps each batch limited to rows that will really be
    # inserted, so ignored rows cannot end a batch early.
    batched_migration(
        db,
        "INSERT OR IGNORE INTO todo_scopes(todo,kind,shared_at,migrated) "
        "SELECT t.id,'standalone',NULL,1 FROM todos t "
        "WHERE NOT EXISTS (SELECT 1 FROM todo_scopes s WHERE s.todo=t.id) AND ("
        "EXISTS (SELECT 1 FROM members m WHERE m.todo=t.id AND m.user_id<>t.owner) OR "
        "EXISTS (SELECT 1 FROM targeted_invites i WHERE i.todo=t.id) OR "
        "EXISTS (SELECT 1 FROM invitations v WHERE v.todo=t.id) OR "
        "EXISTS (SELECT 1 FROM items i WHERE i.todo=t.id AND i.creator IS NOT NULL AND i.creator<>t.owner) OR "
        "EXISTS (SELECT 1 FROM item_records r JOIN items i ON i.id=r.item "
        "WHERE i.todo=t.id AND r.actor<>t.owner)) "
        f'LIMIT {ORPHAN_BATCH}',
        'classified historical shared todos as standalone',
    )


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
    def __init__(self, path, beta_config=None, beta_object_store=None):
        self.path = str(path)
        with contextlib.closing(self.connect()) as db:
            db.execute('PRAGMA journal_mode=WAL')
            db.executescript(SCHEMA + COLLAB_SCHEMA + RECORDS_SCHEMA)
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
            # Keep the migration short: cleanup and backfill use their own
            # per-batch transactions so a big database does not hold the lock.
            cleanup_orphans(db)
            backfill_member_invites(db)
            backfill_todo_scopes(db)
        self.beta = BetaService(self.path, beta_config, beta_object_store)
        self.beta.initialize()

    def connect(self):
        db = sqlite3.connect(self.path, timeout=10)
        db.row_factory = sqlite3.Row
        db.execute('PRAGMA foreign_keys=ON')
        return db

    def session_user(self, token):
        if not token:
            return None
        with contextlib.closing(self.connect()) as db:
            return db.execute(
                'SELECT u.id,COALESCE(p.name,u.name) AS name FROM sessions s '
                'JOIN users u ON u.id=s.user_id LEFT JOIN user_profiles p ON p.user_id=u.id '
                'WHERE s.token=? AND s.until>?', (digest(token), time.time())).fetchone()

    def beta_login(self, form):
        try:
            result = self.authenticate('/login', form)
        except Problem as exc:
            return BetaService.login_page(str(exc))
        cookie = ('__Host-togetherkeep_beta=' + result['token'] +
                  '; Path=/; Max-Age=2592000; HttpOnly; Secure; SameSite=Strict')
        return BetaHTTPResponse(303, 'text/plain; charset=utf-8', headers={
            'Location': '/beta', 'Set-Cookie': cookie, 'Cache-Control': 'no-store'})

    def beta_request(self, method, path, token, body, query):
        parts = path.split('/')
        if method == 'POST' and path == '/internal-releases/ci/releases':
            self.beta.require_ci(token)
            return self.beta.create_release(body)
        if method == 'POST' and path == '/internal-releases/ci/delete':
            self.beta.require_ci(token)
            return self.beta.delete_release(body)
        if (method == 'POST' and len(parts) == 6 and parts[1] == 'internal-releases' and
                parts[2] == 'ci' and parts[3] == 'artifacts' and parts[5] in ('upload', 'complete', 'fail')):
            self.beta.require_ci(token)
            artifact_id, action = parts[4], parts[5]
            if action == 'upload':
                return self.beta.upload_url(artifact_id, body)
            if action == 'complete':
                return self.beta.complete(artifact_id, body)
            return self.beta.fail(artifact_id, body)
        if method == 'GET' and path == '/internal-releases':
            return self.beta.releases_for(self.session_user(token))
        if method == 'GET' and path == '/beta':
            user = self.session_user(token)
            return self.beta.page(user) if user else BetaService.login_page()
        if (method == 'GET' and len(parts) == 5 and parts[1] == 'internal-releases' and
                parts[2] == 'artifacts'):
            if parts[4] == 'download':
                return self.beta.download(self.session_user(token), parts[3])
            if parts[4] == 'manifest':
                ticket = parse_qs(query).get('ticket', [''])[0]
                return self.beta.manifest(ticket)
        return None

    def request(self, method, path, token, body, query=''):
        beta_handled = (path == '/beta' or path.startswith('/internal-releases'))
        if beta_handled:
            response = self.beta_request(method, path, token, body, query)
            if response is not None:
                return response
        if (method, path) == ('GET', '/health'):
            return {'status': 'ok'}
        if method == 'POST' and path in ('/register', '/login'):
            return self.authenticate(path, body)
        preview = method == 'POST' and path == '/invites/preview'
        with contextlib.closing(self.connect()) as db, db:
            # The preview is the one POST that only reads, so it never takes the write lock.
            db.execute('BEGIN' if preview or method not in ('POST', 'PATCH') else 'BEGIN IMMEDIATE')
            now = time.time()
            session = digest(token)
            user = db.execute('SELECT u.id,COALESCE(p.name,u.name) AS name FROM sessions s '
                              'JOIN users u ON u.id=s.user_id LEFT JOIN user_profiles p ON p.user_id=u.id '
                              'WHERE s.token=? AND s.until>?', (session, now)).fetchone()
            if not user:
                raise Problem(401, '请重新登录')
            caller = AccountRequest(db, user, session, now)
            if preview:
                return caller.preview_invite(body)
            if method == 'GET' and path == '/state':
                return caller.state()
            if path == '/me' and method in ('GET', 'PATCH'):
                return caller.profile(body if method == 'PATCH' else {})
            if method == 'GET':
                if path == '/collaborators/recent':
                    return caller.recent_collaborators()
                if path == '/invites':
                    return caller.incoming_invites()
                parts = path.split('/')
                if len(parts) == 4 and parts[1] == 'todos' and parts[2] and parts[3] == 'records':
                    return caller.item_records(parts[2], parse_qs(query))
                if len(parts) == 4 and parts[1] == 'users' and parts[2]:
                    if parts[3] == 'profile':
                        return caller.collaborator_profile(parts[2])
                    if parts[3] == 'avatar':
                        return caller.avatar(parts[2])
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
                except sqlite3.IntegrityError as exc:
                    # Only a duplicate name is expected here; surface real data faults.
                    message = str(exc)
                    if 'UNIQUE constraint failed' not in message and 'PRIMARY KEY' not in message:
                        raise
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
        self.now_ms = int(now * 1000)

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

    def avatar(self, user_id):
        row = self.db.execute(
            'SELECT p.avatar FROM user_profiles p WHERE p.user_id=? AND p.avatar IS NOT NULL AND ('
            'p.user_id=? OR EXISTS (SELECT 1 FROM members mine JOIN members theirs ON theirs.todo=mine.todo '
            'WHERE mine.user_id=? AND theirs.user_id=p.user_id) OR EXISTS ('
            'SELECT 1 FROM targeted_invites i JOIN todos t ON t.id=i.todo '
            'WHERE i.status=\'pending\' AND i.expires_at>? AND ('
            '(i.inviter=? AND i.invitee=p.user_id) OR (i.invitee=? AND i.inviter=p.user_id))))',
            (user_id, self.uid, self.uid, self.now_ms, self.uid, self.uid),
        ).fetchone()
        if row is None:
            raise Problem(404, '头像不存在', 'avatar_not_found')
        prefix, encoded = row['avatar'].split(',', 1)
        return prefix.split(':', 1)[1].split(';', 1)[0], base64.b64decode(encoded)

    def recent_collaborators(self):
        rows = self.db.execute(
            f'SELECT {PERSON_COLUMNS},MAX(t.created_at) AS lastCollaboratedAt '
            'FROM members mine JOIN todos t ON t.id=mine.todo JOIN members theirs ON theirs.todo=t.id '
            + PERSON_JOIN.format(key='theirs.user_id') +
            'WHERE mine.user_id=? AND theirs.user_id<>? GROUP BY u.id '
            'ORDER BY lastCollaboratedAt DESC,name,u.id LIMIT 20',
            (self.uid, self.uid),
        )
        return {'collaborators': [dict(person(row), lastCollaboratedAt=row['lastCollaboratedAt']) for row in rows]}

    def incoming_invites(self):
        rows = self.db.execute(
            f'SELECT {PERSON_COLUMNS},i.id AS invite_id,t.id AS todo_id,t.title,i.created_at,i.expires_at '
            'FROM targeted_invites i JOIN todos t ON t.id=i.todo ' + PERSON_JOIN.format(key='i.inviter') +
            "WHERE i.invitee=? AND i.status='pending' AND i.expires_at>? ORDER BY i.created_at DESC,i.rowid DESC",
            (self.uid, self.now_ms),
        )
        return {'invites': [{'id': row['invite_id'], 'todo': {'id': row['todo_id'], 'title': row['title']},
                             'inviter': person(row), 'createdAt': row['created_at'], 'expiresAt': row['expires_at']}
                            for row in rows]}

    def invite_details(self, row):
        status = row['status']
        if status == 'pending' and row['expires_at'] <= self.now_ms:
            status = 'expired'
        return {'id': row['invite_id'], 'invitee': person(row), 'inviterId': row['inviter'], 'status': status,
                'createdAt': row['created_at'], 'expiresAt': row['expires_at'], 'respondedAt': row['responded_at']}

    def todo_invites(self, tid, invitee=None):
        query = (
            f'SELECT {PERSON_COLUMNS},i.id AS invite_id,i.inviter,i.status,i.created_at,i.expires_at,i.responded_at '
            'FROM targeted_invites i ' + PERSON_JOIN.format(key='i.invitee') +
            "WHERE i.todo=? AND i.status<>'accepted'"
        )
        if invitee is not None:
            return self.invite_details(self.db.execute(query + ' AND i.invitee=?', (tid, invitee)).fetchone())
        rows = self.db.execute(query + ' ORDER BY i.created_at DESC,i.rowid DESC', (tid,))
        return [self.invite_details(row) for row in rows]

    def item_record_summaries(self, tid):
        """Per item: how many records exist, and the most recently appended one."""
        counts = {row['item']: row['total'] for row in self.db.execute(
            'SELECT item,COUNT(*) AS total FROM item_records '
            'WHERE item IN (SELECT id FROM items WHERE todo=?) GROUP BY item', (tid,))}
        latest = {}
        for row in self.db.execute(
            'SELECT r.item,r.id,r.actor,r.action,r.at,COALESCE(p.name,u.name) AS actor_name '
            'FROM item_records r JOIN items i ON i.id=r.item JOIN users u ON u.id=r.actor '
            'LEFT JOIN user_profiles p ON p.user_id=u.id '
            'WHERE i.todo=? AND r.rowid=(SELECT MAX(rowid) FROM item_records WHERE item=r.item)', (tid,)):
            latest[row['item']] = check_record(row)
        return counts, latest

    def item_records(self, tid, query):
        self.member_todo(tid)
        iid = field({'itemId': query.get('itemId', [''])[0]}, 'itemId', 128, '事项 ID')
        if not self.db.execute('SELECT 1 FROM items WHERE todo=? AND id=?', (tid, iid)).fetchone():
            raise Problem(404, '事项不存在')
        rows = self.db.execute(
            'SELECT r.id,r.actor,r.action,r.at,COALESCE(p.name,u.name) AS actor_name '
            'FROM item_records r JOIN users u ON u.id=r.actor LEFT JOIN user_profiles p ON p.user_id=u.id '
            'WHERE r.item=? ORDER BY r.rowid', (iid,))
        return {'records': [check_record(row) for row in rows]}

    def snapshot(self, todo):
        tid = todo['id']
        members = self.db.execute(
            f'SELECT {PERSON_COLUMNS},j.joined_at FROM members m ' + PERSON_JOIN.format(key='m.user_id') +
            'LEFT JOIN member_joined j ON j.todo=m.todo AND j.user_id=m.user_id WHERE m.todo=? ORDER BY m.rowid',
            (tid,),
        )
        creator = self.db.execute(f'SELECT {PERSON_COLUMNS} FROM users u '
                                  'LEFT JOIN user_profiles p ON p.user_id=u.id WHERE u.id=?',
                                  (todo['owner'],)).fetchone()
        archive = self.db.execute('SELECT archived_at FROM todo_archives WHERE todo=? AND user_id=?',
                                  (tid, self.uid)).fetchone()
        scope = self.db.execute('SELECT kind FROM todo_scopes WHERE todo=?', (tid,)).fetchone()
        items = self.db.execute('SELECT id,text,done,version,created_at AS createdAt,creator AS creatorId FROM items '
                                'WHERE todo=? ORDER BY rowid', (tid,))
        counts, latest = self.item_record_summaries(tid)
        lease = self.active_lease(tid)
        lock = {'userId': lease['user_id'], 'name': lease['name'],
                'mine': lease['session'] == self.session} if lease else None
        return {'id': tid, 'title': todo['title'], 'titleVersion': todo['title_version'],
                'ownerId': todo['owner'], 'createdAt': todo['created_at'],
                'scopeKind': scope['kind'] if scope else 'personal',
                'creator': person(creator),
                'members': [dict(person(row), joinedAt=row['joined_at']) for row in members],
                'invites': self.todo_invites(tid),
                'archivedByMe': archive is not None, 'archivedAt': archive['archived_at'] if archive else None,
                'items': [dict(row, done=bool(row['done']), recordCount=counts.get(row['id'], 0),
                               lastRecord=latest.get(row['id'])) for row in items], 'lock': lock}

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
        if len(parts) == 3 and parts[0] == 'invites' and parts[2] in ('accept', 'decline'):
            return self.respond_to_invite(parts[1], parts[2])
        if len(parts) == 5 and parts[0] == 'todos' and parts[2] == 'invites' and parts[4] == 'withdraw':
            self.member_todo(parts[1])
            # An expired row is still `pending` in storage; the inviter may withdraw it.
            deleted = self.db.execute("DELETE FROM targeted_invites WHERE todo=? AND id=? AND status='pending'",
                                      (parts[1], parts[3]))
            if not deleted.rowcount:
                raise missing_invite()
            return {}
        if len(parts) != 3 or parts[0] != 'todos':
            raise Problem(404, '接口不存在')
        _, tid, action = parts
        if action in ('delete', 'delete-item'):
            return self.delete(tid, action, body)
        todo = self.member_todo(tid)
        if action == 'invites':
            if todo['owner'] != self.uid:
                raise Problem(403, '仅创建者可以发送邀请')
            self.require_member_slot(tid)
            if 'username' in body:
                if 'userId' in body:
                    raise Problem(400, '请指定一个邀请对象')
                username = field(body, 'username', 40, '用户名')
                account = self.db.execute('SELECT id FROM users WHERE name=?', (username,)).fetchone()
                if not account:
                    raise Problem(400, '未找到此账号', 'invalid_invitee', invalidUserIds=[])
                uid = account['id']
            else:
                uid = field(body, 'userId', 128, '用户 ID', strip=False)
            if self.is_member(tid, uid):
                raise Problem(409, '对方已是成员', 'already_member')
            if not self.db.execute('SELECT 1 FROM users WHERE id=?', (uid,)).fetchone():
                raise invalid_invitees([uid])
            self.send_invite(tid, uid)
            return {'invite': self.todo_invites(tid, uid)}
        if action in ('archive', 'unarchive'):
            archived = action == 'archive'
            if archived:
                self.db.execute('INSERT OR IGNORE INTO todo_archives VALUES(?,?,?)', (tid, self.uid, self.now_ms))
            else:
                self.db.execute('DELETE FROM todo_archives WHERE todo=? AND user_id=?', (tid, self.uid))
            return {'archivedByMe': archived}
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
            updated = self.db.execute('UPDATE items SET done=? WHERE todo=? AND id=? AND done<>?',
                                      (done, tid, iid, int(done)))
            if not updated.rowcount:
                if not self.db.execute('SELECT 1 FROM items WHERE todo=? AND id=?', (tid, iid)).fetchone():
                    raise Problem(404, '事项不存在')
                return {}
            self.db.execute('INSERT INTO item_records VALUES(?,?,?,?,?)',
                            (new_id(), iid, self.uid, 'check' if done else 'uncheck', self.now_ms))
            return {}
        raise Problem(404, '接口不存在')

    def member_todo(self, tid):
        todo = self.db.execute('SELECT t.* FROM todos t JOIN members m ON m.todo=t.id '
                               'WHERE t.id=? AND m.user_id=?', (tid, self.uid)).fetchone()
        if not todo:
            raise Problem(403, '你没有访问这张 Todo 的权限')
        return todo

    def is_member(self, tid, uid):
        return self.db.execute('SELECT 1 FROM members WHERE todo=? AND user_id=?', (tid, uid)).fetchone() is not None

    def require_member_slot(self, tid):
        # All callers are inside the request's BEGIN IMMEDIATE transaction.
        count = self.db.execute('SELECT COUNT(*) FROM members WHERE todo=?', (tid,)).fetchone()[0]
        if count >= MAX_MEMBERS:
            raise Problem(409, '成员已满（最多 50 人）', 'members_full')

    def add_member(self, tid):
        self.db.execute('INSERT INTO members VALUES(?,?)', (tid, self.uid))
        self.db.execute('INSERT OR REPLACE INTO member_joined VALUES(?,?,?)', (tid, self.uid, self.now_ms))
        # An older server could have removed the prior membership while rolled back.
        self.db.execute('DELETE FROM todo_archives WHERE todo=? AND user_id=?', (tid, self.uid))

    def mark_standalone(self, tid):
        # The first successful invite or code classifies the Todo for good; nothing reverts it.
        self.db.execute("INSERT OR IGNORE INTO todo_scopes(todo,kind,shared_at,migrated) VALUES(?,'standalone',?,0)",
                        (tid, self.now_ms))

    def send_invite(self, tid, uid):
        self.db.execute(
            'INSERT INTO targeted_invites(id,todo,inviter,invitee,created_at,expires_at) VALUES(?,?,?,?,?,?) '
            "ON CONFLICT(todo,invitee) DO UPDATE SET status='pending',created_at=excluded.created_at,"
            'expires_at=excluded.expires_at,responded_at=NULL',
            (new_id(), tid, self.uid, uid, self.now_ms, self.now_ms + INVITE_SECONDS * 1000),
        )
        self.mark_standalone(tid)

    def respond_to_invite(self, invite_id, action):
        invite = self.db.execute('SELECT i.* FROM targeted_invites i JOIN todos t ON t.id=i.todo '
                                 'WHERE i.id=? AND i.invitee=?', (invite_id, self.uid)).fetchone()
        if invite is None:
            raise missing_invite()
        tid = invite['todo']
        accepted = action == 'accept'
        status = 'accepted' if accepted else 'declined'
        result = {'id': tid} if accepted else {}
        if invite['status'] == status:
            if accepted and not self.is_member(tid, self.uid):
                raise missing_invite()
            return result
        if invite['status'] != 'pending':
            raise missing_invite()
        if invite['expires_at'] <= self.now_ms:
            raise Problem(409, '邀请已过期', 'invite_expired')
        if accepted and not self.is_member(tid, self.uid):
            self.require_member_slot(tid)
            self.add_member(tid)
        self.db.execute('UPDATE targeted_invites SET status=?,responded_at=? WHERE id=?',
                        (status, None if accepted else self.now_ms, invite_id))
        return result

    def manage_members(self, todo, action, body):
        if todo['owner'] != self.uid:
            raise Problem(403, '仅创建者可以管理成员')
        tid = todo['id']
        if action == 'invite':
            code = secrets.token_hex(8).upper()
            self.db.execute('DELETE FROM invitations WHERE until<=?', (self.now,))
            self.db.execute('INSERT INTO invitations VALUES(?,?,?)', (digest(code), tid, self.now + INVITE_SECONDS))
            self.mark_standalone(tid)
            return {'code': code}
        uid = field(body, 'userId', 128, '成员 ID')
        if uid == self.uid:
            raise Problem(400, '创建者必须保留在清单中')
        removed = self.db.execute('DELETE FROM members WHERE todo=? AND user_id=?', (tid, uid))
        if removed.rowcount:
            self.db.execute('DELETE FROM member_joined WHERE todo=? AND user_id=?', (tid, uid))
            self.db.execute('DELETE FROM todo_archives WHERE todo=? AND user_id=?', (tid, uid))
            self.db.execute('DELETE FROM targeted_invites WHERE todo=? AND invitee=?', (tid, uid))
        self.db.execute('DELETE FROM leases WHERE todo=? AND session IN (SELECT token FROM sessions WHERE user_id=?)',
                        (tid, uid))
        return {}

    def join(self, body):
        code = digest(field(body, 'code', 128, '邀请码').upper())
        invite = self.db.execute('SELECT todo FROM invitations WHERE code=? AND until>?', (code, self.now)).fetchone()
        if not invite:
            raise Problem(404, '邀请码无效、已使用或已过期')
        tid = invite['todo']
        if not self.is_member(tid, self.uid):
            # /join is a legacy endpoint: a full Todo returns 409 with `error` only.
            self.require_member_slot(tid)
            self.add_member(tid)
            self.db.execute('DELETE FROM invitations WHERE code=?', (code,))
        # Any successful join resolves the targeted invite: it may still be pending
        # after expiring, or declined before the invitee used this link code.
        self.db.execute("UPDATE targeted_invites SET status='accepted',responded_at=NULL "
                        'WHERE todo=? AND invitee=?', (tid, self.uid))
        return {'id': tid}

    def preview_invite(self, body):
        """Show what a link code grants. Strictly read-only: the code stays usable."""
        if body.keys() != {'code'}:
            raise Problem(400, '请求只能包含邀请码')
        code = digest(field(body, 'code', 128, '邀请码').upper())
        invite = self.db.execute('SELECT todo,until FROM invitations WHERE code=? AND until>?',
                                 (code, self.now)).fetchone()
        todo = self.db.execute('SELECT id,title,owner FROM todos WHERE id=?',
                               (invite['todo'],)).fetchone() if invite else None
        owner = self.db.execute('SELECT u.id,COALESCE(p.name,u.name) AS name FROM users u '
                                'LEFT JOIN user_profiles p ON p.user_id=u.id WHERE u.id=?',
                                (todo['owner'],)).fetchone() if todo else None
        if owner is None:
            raise Problem(404, '邀请码无效或已过期', 'invite_invalid')
        # The code holder is not a member yet, so an avatar URL would 404 for them.
        return {'kind': 'directCode', 'todo': {'id': todo['id'], 'title': todo['title']},
                'inviter': {'id': owner['id'], 'name': owner['name'], 'avatarUrl': None},
                'expiresAt': int(invite['until'] * 1000), 'scope': 'single',
                'alreadyMember': self.is_member(todo['id'], self.uid)}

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
            self.db.execute('DELETE FROM targeted_invites WHERE todo=?', (tid,))
            self.db.execute('DELETE FROM todo_archives WHERE todo=?', (tid,))
            self.db.execute('DELETE FROM member_joined WHERE todo=?', (tid,))
            self.db.execute('DELETE FROM todo_scopes WHERE todo=?', (tid,))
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
        content = ['/todos', title]
        invitees = None
        if 'invitees' in body:
            values = body['invitees']
            if not isinstance(values, list) or len(values) > MAX_MEMBERS or any(
                    not isinstance(value, str) for value in values):
                raise Problem(400, 'invitees 必须是最多包含 50 个用户 ID 的数组')
            invitees = sorted(set(values))
            content.append(invitees)
        signature = digest(json.dumps(content, ensure_ascii=False))
        if rid:
            receipt = self.receipt(rid, signature)
            if receipt is not None:
                return receipt
        if invitees:
            placeholders = ','.join('?' for _ in invitees)
            valid = {row['id'] for row in self.db.execute(
                f'SELECT id FROM users WHERE id IN ({placeholders}) AND id<>?', (*invitees, self.uid))}
            invalid = [uid for uid in invitees if uid not in valid]
            if invalid:
                raise invalid_invitees(invalid)
        tid = new_id()
        self.db.execute('INSERT INTO todos(id,owner,title,created_at) VALUES(?,?,?,?)',
                        (tid, self.uid, title, self.now_ms))
        self.add_member(tid)
        result = {'id': tid}
        if invitees is not None:
            if invitees:
                self.require_member_slot(tid)
                for uid in invitees:
                    self.send_invite(tid, uid)
            result['invites'] = self.todo_invites(tid)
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
        path = ''
        body = None
        try:
            target = urlsplit(self.path)
            path = target.path
            self.connection.settimeout(15)
            length = int(self.headers.get('Content-Length', '0'))
            is_login = (self.command, path) == ('POST', '/beta/login')
            limit = 16000 if is_login else (360000 if (self.command, path) == ('PATCH', '/me') else 256000)
            if not 0 <= length <= limit:
                # The body is not parsed yet, so classify the path instead of the payload.
                code = 'request_too_large' if collab_path(self.command, path) else None
                raise Problem(413, '请求正文过大', code)
            raw_body = self.rfile.read(length) if length else b''
            if is_login:
                values = parse_qs(raw_body.decode('utf-8'), keep_blank_values=True)
                body = {key: values.get(key, [''])[0] for key in ('username', 'password')}
            else:
                body = json.loads(raw_body.decode('utf-8')) if length else {}
                if not isinstance(body, dict):
                    raise Problem(400, '请提交 JSON 对象')
            auth = self.headers.get('Authorization', '')
            token = auth[7:] if auth.startswith('Bearer ') else ''
            if not token and (path == '/beta' or
                              (path.startswith('/internal-releases') and
                               not path.startswith('/internal-releases/ci/'))):
                cookies = SimpleCookie()
                cookies.load(self.headers.get('Cookie', ''))
                if '__Host-togetherkeep_beta' in cookies:
                    token = cookies['__Host-togetherkeep_beta'].value
            if is_login:
                response = self.server.store.beta_login(body)
            else:
                response = self.server.store.request(self.command, path, token, body, target.query)
            status = 200
        except (Problem, BetaError) as exc:
            if path == '/beta':
                status = exc.status
                response = BetaService.html_response(
                    '<section><h2>无法查看内测发布</h2><p class="error">' + str(exc) + '</p></section>',
                    '内部测试分发', exc.status)
            else:
                status, response = exc.status, {'error': str(exc)}
            if isinstance(exc, BetaError) and isinstance(response, dict):
                default_codes = {400: 'bad_request', 401: 'unauthorized', 403: 'forbidden',
                                 404: 'not_found', 409: 'request_conflict', 503: 'service_unavailable'}
                response['code'] = exc.code or default_codes.get(status, 'bad_request')
            elif isinstance(response, dict) and (uses_collab_errors(self.command, path, body) or
                                                 exc.code == 'request_too_large'):
                default_codes = {400: 'bad_request', 401: 'unauthorized', 403: 'forbidden',
                                 404: 'not_found', 409: 'request_conflict', 413: 'request_too_large',
                                 423: 'locked', 503: 'service_unavailable'}
                code = exc.code or default_codes.get(status)
                if code is not None:
                    response['code'] = code
                response.update(exc.details)
        except (ValueError, UnicodeError):
            status, response = 400, {'error': '请求格式无效'}
            if uses_collab_errors(self.command, path, body) or path.startswith('/internal-releases'):
                response['code'] = 'bad_request'
        except sqlite3.IntegrityError as exc:
            status, message, code = integrity_problem(exc)
            print('Database integrity error:', exc, file=sys.stderr)
            response = {'error': message}
            if uses_collab_errors(self.command, path, body) or path.startswith('/internal-releases'):
                response['code'] = code
        except sqlite3.OperationalError as exc:
            print('Database operation:', exc, file=sys.stderr)
            status, response = 503, {'error': '数据服务暂不可用，请重试'}
            if uses_collab_errors(self.command, path, body) or path.startswith('/internal-releases'):
                response['code'] = 'service_unavailable'
        if isinstance(response, BetaHTTPResponse):
            self.send_response(response.status)
            self.send_header('Content-Type', response.content_type)
            self.send_header('Content-Length', str(len(response.data)))
            for name, value in response.headers.items():
                self.send_header(name, value)
            self.end_headers()
            if response.data:
                self.wfile.write(response.data)
            return
        cache = 'private, max-age=300' if isinstance(response, tuple) else 'no-store'
        etag = None
        if isinstance(response, tuple):
            content_type, data = response
            etag = '"' + hashlib.sha256(data).hexdigest() + '"'
        else:
            content_type, data = 'application/json; charset=utf-8', json.dumps(response, ensure_ascii=False).encode()
        if etag is not None and weak_etag_match(self.headers.get('If-None-Match', ''), etag):
            self.send_response(304)
            self.send_header('ETag', etag)
            self.send_header('Cache-Control', cache)
            self.end_headers()
            return
        self.send_response(status)
        self.send_header('Content-Type', content_type)
        self.send_header('Content-Length', str(len(data)))
        self.send_header('Cache-Control', cache)
        if etag is not None:
            self.send_header('ETag', etag)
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
