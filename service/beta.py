"""Private, store-independent internal application distribution."""
import base64
import hashlib
import hmac
import html
import os
import re
import secrets
import sqlite3
import time
import uuid
from contextlib import closing
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path
from urllib.parse import quote
from xml.sax.saxutils import escape as xml_escape

PLATFORMS = ('android', 'ios', 'harmony')
PLATFORM_LABELS = {'android': 'Android', 'ios': 'iOS', 'harmony': 'HarmonyOS'}
EXTENSIONS = {'android': '.apk', 'ios': '.ipa', 'harmony': '.hap'}
CONTENT_TYPES = {
    'android': 'application/vnd.android.package-archive',
    'ios': 'application/octet-stream',
    'harmony': 'application/octet-stream',
}
MAX_ARTIFACT_BYTES = 500 * 1024 * 1024
UPLOAD_SECONDS = 60 * 60
DOWNLOAD_SECONDS = 10 * 60
FAILURE_RETENTION_MS = 30 * 24 * 3600 * 1000
SUCCESSFUL_ARTIFACTS_PER_PLATFORM = 3
SEMVER = re.compile(
    r'^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)'
    r'(?:-(?:0|[1-9]\d*|\d*[A-Za-z-][0-9A-Za-z-]*)'
    r'(?:\.(?:0|[1-9]\d*|\d*[A-Za-z-][0-9A-Za-z-]*))*)?'
    r'(?:\+[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?$'
)
SHA256 = re.compile(r'^[0-9a-f]{64}$')

BETA_SCHEMA = """
CREATE TABLE IF NOT EXISTS beta_releases(
 id TEXT PRIMARY KEY, run_id TEXT UNIQUE NOT NULL, version TEXT NOT NULL,
 build_number INTEGER NOT NULL, commit_hash TEXT NOT NULL, created_at INTEGER NOT NULL,
 UNIQUE(version,build_number));
CREATE TABLE IF NOT EXISTS beta_artifacts(
 id TEXT PRIMARY KEY, release_id TEXT NOT NULL REFERENCES beta_releases(id) ON DELETE CASCADE,
 platform TEXT NOT NULL CHECK(platform IN ('android','ios','harmony')),
 status TEXT NOT NULL CHECK(status IN ('uploading','publishing','available','failed','deleting')),
 object_key TEXT UNIQUE NOT NULL, upload_key TEXT, upload_expires_at INTEGER, upload_id TEXT,
 size INTEGER, sha256 TEXT, error TEXT, created_at INTEGER NOT NULL,
 updated_at INTEGER NOT NULL, available_at INTEGER,
 UNIQUE(release_id,platform));
CREATE INDEX IF NOT EXISTS beta_artifacts_by_platform
 ON beta_artifacts(platform,status,available_at DESC);
CREATE TABLE IF NOT EXISTS beta_download_tickets(
 token TEXT PRIMARY KEY, artifact_id TEXT NOT NULL REFERENCES beta_artifacts(id) ON DELETE CASCADE,
 expires_at INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS beta_tickets_by_expiry ON beta_download_tickets(expires_at);
CREATE TABLE IF NOT EXISTS beta_pending_objects(
 object_key TEXT PRIMARY KEY, delete_after INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS beta_pending_objects_by_expiry ON beta_pending_objects(delete_after);
"""


class BetaError(Exception):
    def __init__(self, status, message, code=None):
        super().__init__(message)
        self.status = status
        self.code = code


class BetaHTTPResponse:
    def __init__(self, status, content_type, data=b'', headers=None):
        self.status = status
        self.content_type = content_type
        self.data = data
        self.headers = headers or {}


@dataclass(frozen=True)
class BetaConfig:
    tester_ids: frozenset = frozenset()
    ci_token: str = ''
    public_base_url: str = ''
    s3_endpoint: str = ''
    s3_region: str = ''
    s3_bucket: str = ''
    s3_access_key: str = ''
    s3_secret_key: str = ''
    s3_prefix: str = 'internal-releases'

    @classmethod
    def from_env(cls):
        testers = frozenset(value.strip() for value in os.environ.get('BETA_TESTER_IDS', '').split(',')
                            if value.strip())
        prefix = os.environ.get('BETA_S3_PREFIX', 'internal-releases').strip('/')
        return cls(
            tester_ids=testers,
            ci_token=os.environ.get('BETA_CI_TOKEN', ''),
            public_base_url=os.environ.get('BETA_PUBLIC_BASE_URL', '').rstrip('/'),
            s3_endpoint=os.environ.get('BETA_S3_ENDPOINT', ''),
            s3_region=os.environ.get('BETA_S3_REGION', ''),
            s3_bucket=os.environ.get('BETA_S3_BUCKET', ''),
            s3_access_key=os.environ.get('BETA_S3_ACCESS_KEY_ID', ''),
            s3_secret_key=os.environ.get('BETA_S3_SECRET_ACCESS_KEY', ''),
            s3_prefix=prefix or 'internal-releases',
        )


class S3Store:
    def __init__(self, config):
        self.config = config
        self._client = None

    def client(self):
        if self._client is None:
            if not all((self.config.s3_region, self.config.s3_bucket,
                        self.config.s3_access_key, self.config.s3_secret_key)):
                raise BetaError(503, '内测对象存储尚未配置', 'beta_storage_unavailable')
            if self.config.s3_endpoint and not self.config.s3_endpoint.startswith('https://'):
                raise BetaError(503, '内测对象存储必须使用 HTTPS', 'beta_storage_unavailable')
            try:
                import boto3
                from botocore.config import Config
                self._client = boto3.client(
                    's3', endpoint_url=self.config.s3_endpoint or None,
                    region_name=self.config.s3_region,
                    aws_access_key_id=self.config.s3_access_key,
                    aws_secret_access_key=self.config.s3_secret_key,
                    config=Config(signature_version='s3v4'),
                )
            except ImportError:
                raise BetaError(503, '服务缺少 S3 客户端依赖', 'beta_storage_unavailable')
        return self._client

    def presign_put(self, key, size, content_type, expires, sha256):
        checksum = base64.b64encode(bytes.fromhex(sha256)).decode('ascii')
        try:
            return self.client().generate_presigned_url(
                'put_object', Params={'Bucket': self.config.s3_bucket, 'Key': key,
                                      'ContentLength': size, 'ContentType': content_type,
                                      'ChecksumSHA256': checksum},
                ExpiresIn=expires, HttpMethod='PUT')
        except BetaError:
            raise
        except Exception:
            raise BetaError(503, '无法签发上传地址', 'beta_storage_unavailable')

    def presign_get(self, key, filename, content_type, expires):
        try:
            return self.client().generate_presigned_url(
                'get_object', Params={'Bucket': self.config.s3_bucket, 'Key': key,
                                      'ResponseContentType': content_type,
                                      'ResponseContentDisposition': 'attachment; filename="' + filename + '"'},
                ExpiresIn=expires, HttpMethod='GET')
        except BetaError:
            raise
        except Exception:
            raise BetaError(503, '无法签发下载地址', 'beta_storage_unavailable')

    def head(self, key):
        try:
            response = self.client().head_object(Bucket=self.config.s3_bucket, Key=key,
                                                 ChecksumMode='ENABLED')
            return {'size': response['ContentLength'], 'etag': response['ETag'],
                    'checksum': response.get('ChecksumSHA256')}
        except BetaError:
            raise
        except Exception as exc:
            response = getattr(exc, 'response', {})
            status = response.get('ResponseMetadata', {}).get('HTTPStatusCode')
            if status == 404:
                raise BetaError(409, '安装包尚未上传成功', 'beta_artifact_not_uploaded')
            raise BetaError(503, '无法核验对象存储中的安装包', 'beta_storage_unavailable')

    def copy(self, source_key, destination_key, source_etag):
        try:
            self.client().copy_object(
                Bucket=self.config.s3_bucket, Key=destination_key,
                CopySource={'Bucket': self.config.s3_bucket, 'Key': source_key},
                CopySourceIfMatch=source_etag)
        except BetaError:
            raise
        except Exception:
            raise BetaError(503, '无法固定已上传的安装包', 'beta_storage_unavailable')

    def delete(self, key):
        try:
            self.client().delete_object(Bucket=self.config.s3_bucket, Key=key)
        except BetaError:
            raise
        except Exception:
            raise BetaError(503, '安装包清理暂未完成', 'beta_storage_unavailable')


class BetaService:
    def __init__(self, database_path, config=None, object_store=None):
        self.database_path = str(database_path)
        self.config = config or BetaConfig.from_env()
        self.store = object_store or S3Store(self.config)

    def connect(self):
        db = sqlite3.connect(self.database_path, timeout=10)
        db.row_factory = sqlite3.Row
        db.execute('PRAGMA foreign_keys=ON')
        return db

    def initialize(self):
        with closing(self.connect()) as db:
            db.executescript(BETA_SCHEMA)
            columns = {row['name'] for row in db.execute('PRAGMA table_info(beta_artifacts)')}
            for column in ('upload_id', 'upload_key'):
                if column not in columns:
                    db.execute('ALTER TABLE beta_artifacts ADD COLUMN ' + column + ' TEXT')
            now = int(time.time() * 1000)
            with db:
                db.execute("UPDATE beta_artifacts SET status='failed',error='上传已超时',updated_at=? "
                           "WHERE status IN ('uploading','publishing') AND upload_expires_at<=?", (now, now))
                db.execute('DELETE FROM beta_download_tickets WHERE expires_at<=?', (now,))

    def require_ci(self, token):
        expected = hashlib.sha256(self.config.ci_token.encode('utf-8')).digest()
        supplied = hashlib.sha256(token.encode('utf-8')).digest()
        if not self.config.ci_token or not hmac.compare_digest(supplied, expected):
            raise BetaError(401, '发布凭据无效', 'beta_ci_unauthorized')

    def require_tester(self, user):
        if user is None:
            raise BetaError(401, '请重新登录', 'unauthorized')
        if user['id'] not in self.config.tester_ids:
            raise BetaError(403, '当前账号不在内测名单中', 'beta_not_tester')

    @staticmethod
    def release_input(body):
        version = body.get('version')
        run_id = body.get('runId')
        commit = body.get('commit')
        build_number = body.get('buildNumber')
        platforms = body.get('platforms')
        if not isinstance(version, str) or not SEMVER.fullmatch(version):
            raise BetaError(400, '版本号必须是有效的语义化版本', 'beta_invalid_release')
        if not isinstance(run_id, str) or not 1 <= len(run_id) <= 128:
            raise BetaError(400, '工作流运行标识无效', 'beta_invalid_release')
        if not isinstance(commit, str) or not re.fullmatch(r'[0-9a-fA-F]{7,64}', commit):
            raise BetaError(400, '代码提交标识无效', 'beta_invalid_release')
        if type(build_number) is not int or not 1 <= build_number <= 2_000_000_000:
            raise BetaError(400, '构建号无效', 'beta_invalid_release')
        if (not isinstance(platforms, list) or not platforms or
                any(platform not in PLATFORMS for platform in platforms) or
                len(set(platforms)) != len(platforms)):
            raise BetaError(400, '发布平台无效', 'beta_invalid_release')
        return run_id, version, build_number, commit.lower(), tuple(platforms)

    def create_release(self, body):
        run_id, version, build_number, commit, platforms = self.release_input(body)
        now = int(time.time() * 1000)
        expired_objects = self.maintenance(now)
        self.delete_rows(expired_objects)
        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE')
            release = db.execute('SELECT * FROM beta_releases WHERE run_id=?', (run_id,)).fetchone()
            if release and (release['version'] != version or release['build_number'] != build_number or
                            release['commit_hash'] != commit):
                raise BetaError(409, '同一工作流运行不能更改发布内容', 'beta_release_conflict')
            if release:
                release_id = release['id']
                existing = {row['platform'] for row in db.execute(
                    'SELECT platform FROM beta_artifacts WHERE release_id=?', (release_id,))}
                if existing != set(platforms):
                    raise BetaError(409, '同一工作流运行不能更改发布平台', 'beta_release_conflict')
                db.execute("UPDATE beta_artifacts SET status='uploading',error=NULL,upload_expires_at=?,updated_at=? "
                           "WHERE release_id=? AND status='failed'",
                           (now + UPLOAD_SECONDS * 1000, now, release_id))
            else:
                release_id = str(uuid.uuid4())
                db.execute('INSERT INTO beta_releases VALUES(?,?,?,?,?,?)',
                           (release_id, run_id, version, build_number, commit, now))
                for platform in platforms:
                    artifact_id = str(uuid.uuid4())
                    key = '/'.join((self.config.s3_prefix, release_id,
                                    artifact_id + EXTENSIONS[platform]))
                    db.execute(
                        'INSERT INTO beta_artifacts(id,release_id,platform,status,object_key,'
                        'upload_expires_at,created_at,updated_at) VALUES(?,?,?,?,?,?,?,?)',
                        (artifact_id, release_id, platform, 'uploading', key,
                         now + UPLOAD_SECONDS * 1000, now, now))
            rows = db.execute('SELECT * FROM beta_artifacts WHERE release_id=? ORDER BY platform',
                              (release_id,)).fetchall()
            return {'releaseId': release_id, 'artifacts': [self.artifact_json(row) for row in rows]}

    def artifact_for_ci(self, db, artifact_id):
        row = db.execute('SELECT a.*,r.version,r.build_number FROM beta_artifacts a '
                         'JOIN beta_releases r ON r.id=a.release_id WHERE a.id=?', (artifact_id,)).fetchone()
        if row is None:
            raise BetaError(404, '平台产物不存在', 'beta_artifact_not_found')
        return row

    def upload_url(self, artifact_id, body):
        size = body.get('size')
        sha256 = body.get('sha256')
        if type(size) is not int or not 1 <= size <= MAX_ARTIFACT_BYTES:
            raise BetaError(400, '安装包大小无效或超过 500 MiB', 'beta_invalid_artifact')
        if not isinstance(sha256, str) or not SHA256.fullmatch(sha256):
            raise BetaError(400, 'SHA-256 无效', 'beta_invalid_artifact')
        now = int(time.time() * 1000)
        upload_id = str(uuid.uuid4())
        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE')
            artifact = self.artifact_for_ci(db, artifact_id)
            if artifact['status'] == 'available':
                raise BetaError(409, '可下载产物不可覆盖', 'beta_release_conflict')
            if artifact['status'] not in ('uploading', 'failed'):
                raise BetaError(409, '平台产物当前不可上传', 'beta_release_conflict')
            if artifact['upload_key']:
                db.execute('INSERT OR REPLACE INTO beta_pending_objects VALUES(?,?)',
                           (artifact['upload_key'], max(now, artifact['upload_expires_at'] or now)))
            db.execute('INSERT OR REPLACE INTO beta_pending_objects VALUES(?,?)',
                       (artifact['object_key'], now + UPLOAD_SECONDS * 1000))
            upload_key = '/'.join((self.config.s3_prefix, 'uploads', artifact['release_id'],
                                   artifact_id, upload_id + EXTENSIONS[artifact['platform']]))
            final_key = '/'.join((self.config.s3_prefix, 'releases', artifact['release_id'],
                                  artifact_id, upload_id + EXTENSIONS[artifact['platform']]))
            db.execute("UPDATE beta_artifacts SET status='uploading',object_key=?,upload_key=?,upload_id=?,"
                       'upload_expires_at=?,updated_at=? WHERE id=?',
                       (final_key, upload_key, upload_id, now + UPLOAD_SECONDS * 1000, now, artifact_id))
        url = self.store.presign_put(upload_key, size, CONTENT_TYPES[artifact['platform']], UPLOAD_SECONDS,
                                     sha256)
        return {'uploadId': upload_id, 'uploadUrl': url, 'contentType': CONTENT_TYPES[artifact['platform']],
                'checksumSHA256': base64.b64encode(bytes.fromhex(sha256)).decode('ascii'),
                'expiresAt': now + UPLOAD_SECONDS * 1000}

    def complete(self, artifact_id, body):
        size = body.get('size')
        sha256 = body.get('sha256')
        upload_id = body.get('uploadId')
        if type(size) is not int or not 1 <= size <= MAX_ARTIFACT_BYTES:
            raise BetaError(400, '安装包大小无效或超过 500 MiB', 'beta_invalid_artifact')
        if not isinstance(upload_id, str) or not upload_id:
            raise BetaError(400, '上传尝试标识无效', 'beta_invalid_artifact')
        if not isinstance(sha256, str) or not SHA256.fullmatch(sha256):
            raise BetaError(400, 'SHA-256 无效', 'beta_invalid_artifact')
        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE')
            artifact = self.artifact_for_ci(db, artifact_id)
            if artifact['status'] == 'available':
                if (artifact['upload_id'] == upload_id and artifact['size'] == size and
                        artifact['sha256'] == sha256):
                    return {'artifact': self.artifact_json(artifact)}
                raise BetaError(409, '可下载产物不可覆盖', 'beta_release_conflict')
            if (artifact['status'] != 'uploading' or artifact['upload_id'] != upload_id or
                    not artifact['upload_key']):
                raise BetaError(409, '平台产物当前不可完成或上传尝试已过期', 'beta_release_conflict')
            db.execute("UPDATE beta_artifacts SET status='publishing',updated_at=? WHERE id=?",
                       (int(time.time() * 1000), artifact_id))
        try:
            uploaded = self.store.head(artifact['upload_key'])
            uploaded_size = uploaded['size']
            if type(uploaded_size) is not int or uploaded_size != size:
                raise BetaError(409, '对象存储中的安装包大小不一致', 'beta_artifact_mismatch')
            expected_checksum = base64.b64encode(bytes.fromhex(sha256)).decode('ascii')
            if uploaded.get('checksum') != expected_checksum:
                raise BetaError(409, '对象存储中的 SHA-256 校验和不一致', 'beta_artifact_mismatch')
            source_etag = uploaded.get('etag')
            if not isinstance(source_etag, str) or not source_etag:
                raise BetaError(503, '对象存储未返回源对象校验标识', 'beta_storage_unavailable')
            self.store.copy(artifact['upload_key'], artifact['object_key'], source_etag)
        except Exception as exc:
            with closing(self.connect()) as db, db:
                db.execute("UPDATE beta_artifacts SET status='failed',error='发布核验失败',updated_at=? "
                           "WHERE id=? AND status='publishing' AND upload_id=?",
                           (int(time.time() * 1000), artifact_id, upload_id))
            if isinstance(exc, BetaError):
                raise
            raise BetaError(503, '无法固定已上传的安装包', 'beta_storage_unavailable')
        now = int(time.time() * 1000)
        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE')
            current = self.artifact_for_ci(db, artifact_id)
            if (current['status'] != 'publishing' or current['upload_id'] != upload_id or
                    current['upload_key'] != artifact['upload_key'] or
                    current['object_key'] != artifact['object_key']):
                raise BetaError(409, '平台产物状态已变化，请重试', 'beta_release_conflict')
            db.execute('INSERT OR REPLACE INTO beta_pending_objects VALUES(?,?)',
                       (current['upload_key'], max(now, current['upload_expires_at'] or now)))
            db.execute("UPDATE beta_artifacts SET status='available',upload_key=NULL,size=?,sha256=?,error=NULL,"
                       'available_at=?,updated_at=? WHERE id=?', (size, sha256, now, now, artifact_id))
            rows = db.execute("SELECT * FROM beta_artifacts WHERE platform=? AND status='available' "
                              'ORDER BY available_at DESC,rowid DESC', (current['platform'],)).fetchall()
            expired = rows[SUCCESSFUL_ARTIFACTS_PER_PLATFORM:]
            for row in expired:
                db.execute("UPDATE beta_artifacts SET status='deleting',updated_at=? WHERE id=?", (now, row['id']))
            artifact = self.artifact_for_ci(db, artifact_id)
        self.delete_rows(expired)
        return {'artifact': self.artifact_json(artifact)}

    def fail(self, artifact_id, body):
        message = body.get('message', '构建或上传失败')
        if not isinstance(message, str) or not message.strip():
            raise BetaError(400, '失败原因无效', 'beta_invalid_artifact')
        now = int(time.time() * 1000)
        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE')
            artifact = self.artifact_for_ci(db, artifact_id)
            if artifact['status'] not in ('uploading', 'failed'):
                raise BetaError(409, '平台产物当前不可标记失败', 'beta_release_conflict')
            if 'uploadId' in body and body.get('uploadId') != artifact['upload_id']:
                raise BetaError(409, '上传尝试已变化，忽略旧失败通知', 'beta_release_conflict')
            db.execute("UPDATE beta_artifacts SET status='failed',error=?,updated_at=? WHERE id=?",
                       (message.strip()[:500], now, artifact_id))
            artifact = self.artifact_for_ci(db, artifact_id)
            return {'artifact': self.artifact_json(artifact)}

    def delete_release(self, body):
        release_id = body.get('releaseId')
        platform = body.get('platform')
        if not isinstance(release_id, str) or not release_id:
            raise BetaError(400, '发布标识无效', 'beta_invalid_release')
        if platform is not None and platform not in PLATFORMS:
            raise BetaError(400, '发布平台无效', 'beta_invalid_release')
        now = int(time.time() * 1000)
        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE')
            query = 'SELECT * FROM beta_artifacts WHERE release_id=?'
            params = [release_id]
            if platform:
                query += ' AND platform=?'
                params.append(platform)
            rows = db.execute(query, params).fetchall()
            if not rows:
                raise BetaError(404, '平台产物不存在', 'beta_artifact_not_found')
            if any(row['status'] == 'publishing' for row in rows):
                raise BetaError(409, '平台产物正在完成发布，请稍后删除', 'beta_release_conflict')
            for row in rows:
                db.execute("UPDATE beta_artifacts SET status='deleting',updated_at=? WHERE id=?", (now, row['id']))
        self.delete_rows(rows)
        return {}

    def delete_rows(self, rows):
        now = int(time.time() * 1000)
        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE')
            for row in rows:
                delete_after = now if row['status'] == 'available' else now + UPLOAD_SECONDS * 1000
                db.execute('INSERT OR REPLACE INTO beta_pending_objects VALUES(?,?)',
                           (row['object_key'], delete_after))
                if row['upload_key']:
                    db.execute('INSERT OR REPLACE INTO beta_pending_objects VALUES(?,?)',
                               (row['upload_key'], max(now, row['upload_expires_at'] or now)))
                db.execute("DELETE FROM beta_artifacts WHERE id=? AND status='deleting'", (row['id'],))
                db.execute('DELETE FROM beta_releases WHERE id=? AND NOT EXISTS '
                           '(SELECT 1 FROM beta_artifacts WHERE release_id=?)',
                           (row['release_id'], row['release_id']))
        self.cleanup_pending_objects()

    def cleanup_pending_objects(self):
        now = int(time.time() * 1000)
        with closing(self.connect()) as db:
            rows = db.execute('SELECT * FROM beta_pending_objects WHERE delete_after<=? LIMIT 100',
                              (now,)).fetchall()
        for row in rows:
            try:
                self.store.delete(row['object_key'])
            except BetaError:
                continue
            with closing(self.connect()) as db, db:
                db.execute('DELETE FROM beta_pending_objects WHERE object_key=?', (row['object_key'],))

    def maintenance(self, now):
        self.expire_uploads(now)
        with closing(self.connect()) as db, db:
            db.execute('BEGIN IMMEDIATE')
            rows = db.execute(
                "SELECT * FROM beta_artifacts WHERE status='deleting' OR "
                "(status='failed' AND updated_at<=?)",
                (now - FAILURE_RETENTION_MS,)).fetchall()
            for row in rows:
                db.execute("UPDATE beta_artifacts SET status='deleting',updated_at=? WHERE id=?", (now, row['id']))
            return rows

    def expire_uploads(self, now=None):
        now = now or int(time.time() * 1000)
        with closing(self.connect()) as db, db:
            db.execute("UPDATE beta_artifacts SET status='failed',error='上传已超时',updated_at=? "
                       "WHERE status IN ('uploading','publishing') AND upload_expires_at<=?", (now, now))
            db.execute('DELETE FROM beta_download_tickets WHERE expires_at<=?', (now,))

    @staticmethod
    def artifact_json(row):
        keys = ('id', 'platform', 'status', 'size', 'sha256', 'error', 'created_at', 'updated_at', 'available_at')
        result = {key: row[key] for key in keys if key in row.keys()}
        result.update({
            'artifactId': result.pop('id'),
            'createdAt': result.pop('created_at'),
            'updatedAt': result.pop('updated_at'),
            'availableAt': result.pop('available_at'),
            'sha256': result.pop('sha256'),
        })
        result['id'] = result['artifactId']
        return result

    def releases_for(self, user):
        self.require_tester(user)
        now = int(time.time() * 1000)
        self.expire_uploads(now)
        self.cleanup_pending_objects()
        with closing(self.connect()) as db:
            rows = db.execute(
                'SELECT a.*,r.version,r.build_number,r.commit_hash,r.created_at AS release_created_at '
                'FROM beta_artifacts a JOIN beta_releases r ON r.id=a.release_id '
                "WHERE a.status='available' OR (a.status='failed' AND a.updated_at>=?) "
                "OR (a.status='uploading' AND a.upload_expires_at>?) "
                "OR (a.status='publishing' AND a.upload_expires_at>?) "
                'ORDER BY r.created_at DESC,a.platform,a.updated_at DESC',
                (now - FAILURE_RETENTION_MS, now, now)).fetchall()
        counts = {platform: 0 for platform in PLATFORMS}
        selected = []
        for row in rows:
            platform = row['platform']
            if row['status'] == 'available':
                if counts[platform] >= SUCCESSFUL_ARTIFACTS_PER_PLATFORM:
                    continue
                counts[platform] += 1
            selected.append(row)
        releases = {}
        order = []
        for row in selected:
            release_id = row['release_id']
            if release_id not in releases:
                releases[release_id] = {
                    'id': release_id, 'version': row['version'], 'buildNumber': row['build_number'],
                    'commit': row['commit_hash'], 'createdAt': row['release_created_at'], 'artifacts': [],
                }
                order.append(release_id)
            artifact = self.artifact_json(row)
            if row['status'] == 'available' and row['platform'] != 'ios':
                artifact['downloadUrl'] = '/internal-releases/artifacts/' + row['id'] + '/download'
            releases[release_id]['artifacts'].append(artifact)
        for release_id in order:
            release = releases[release_id]
            selected_platforms = {artifact['platform'] for artifact in release['artifacts']}
            for platform in PLATFORMS:
                if platform not in selected_platforms:
                    release['artifacts'].append({
                        'artifactId': None, 'id': None, 'platform': platform, 'status': 'not_selected',
                        'size': None, 'sha256': None, 'error': None,
                        'createdAt': release['createdAt'], 'updatedAt': release['createdAt'],
                        'availableAt': None,
                    })
            release['artifacts'].sort(key=lambda artifact: PLATFORMS.index(artifact['platform']))
        return {'releases': [releases[release_id] for release_id in order]}

    def available_artifact(self, artifact_id):
        with closing(self.connect()) as db:
            row = db.execute('SELECT a.*,r.version,r.build_number FROM beta_artifacts a '
                             'JOIN beta_releases r ON r.id=a.release_id WHERE a.id=?', (artifact_id,)).fetchone()
        if row is None or row['status'] != 'available':
            raise BetaError(404, '安装包不存在或已删除', 'beta_artifact_not_found')
        return row

    def download(self, user, artifact_id):
        self.require_tester(user)
        row = self.available_artifact(artifact_id)
        if row['platform'] == 'ios':
            raise BetaError(400, 'iOS 请使用页面上的安装按钮', 'beta_ios_manifest_required')
        filename = 'TogetherKeep-%s-%s%s' % (row['platform'], row['version'], EXTENSIONS[row['platform']])
        url = self.store.presign_get(row['object_key'], filename, CONTENT_TYPES[row['platform']], DOWNLOAD_SECONDS)
        return BetaHTTPResponse(302, 'text/plain; charset=utf-8', headers={
            'Location': url, 'Cache-Control': 'no-store'})

    def issue_ticket(self, artifact_id):
        token = secrets.token_urlsafe(32)
        now = int(time.time() * 1000)
        with closing(self.connect()) as db, db:
            db.execute('DELETE FROM beta_download_tickets WHERE expires_at<=?', (now,))
            db.execute('INSERT INTO beta_download_tickets VALUES(?,?,?)',
                       (hashlib.sha256(token.encode()).hexdigest(), artifact_id,
                        now + DOWNLOAD_SECONDS * 1000))
        return token

    def manifest(self, token):
        if not token:
            raise BetaError(401, '安装授权已失效，请重新打开下载页', 'beta_download_expired')
        now = int(time.time() * 1000)
        with closing(self.connect()) as db:
            row = db.execute(
                'SELECT a.*,r.version,r.build_number,t.expires_at FROM beta_download_tickets t '
                'JOIN beta_artifacts a ON a.id=t.artifact_id JOIN beta_releases r ON r.id=a.release_id '
                "WHERE t.token=? AND t.expires_at>? AND a.status='available' AND a.platform='ios'",
                (hashlib.sha256(token.encode()).hexdigest(), now)).fetchone()
        if row is None:
            raise BetaError(401, '安装授权已失效，请重新打开下载页', 'beta_download_expired')
        filename = 'TogetherKeep-ios-%s.ipa' % row['version']
        url = self.store.presign_get(row['object_key'], filename, CONTENT_TYPES['ios'], DOWNLOAD_SECONDS)
        values = {
            'url': xml_escape(url), 'bundle': 'com.togetherkeep.ios',
            'version': xml_escape(str(row['build_number'])),
            'title': xml_escape('TogetherKeep ' + row['version']),
        }
        data = ('<?xml version="1.0" encoding="UTF-8"?>\n'
                '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" '
                '"http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n'
                '<plist version="1.0"><dict><key>items</key><array><dict>'
                '<key>assets</key><array><dict><key>kind</key><string>software-package</string>'
                '<key>url</key><string>%(url)s</string></dict></array>'
                '<key>metadata</key><dict><key>bundle-identifier</key><string>%(bundle)s</string>'
                '<key>bundle-version</key><string>%(version)s</string><key>kind</key><string>software</string>'
                '<key>title</key><string>%(title)s</string></dict></dict></array></dict></plist>' % values
                ).encode('utf-8')
        return BetaHTTPResponse(200, 'text/xml; charset=utf-8', data, {'Cache-Control': 'no-store'})

    def page(self, user):
        self.require_tester(user)
        releases = self.releases_for(user)['releases']
        by_platform = {platform: [] for platform in PLATFORMS}
        for release in releases:
            for artifact in release['artifacts']:
                by_platform[artifact['platform']].append((release, artifact))
        sections = []
        for platform in PLATFORMS:
            entries = by_platform[platform]
            available = [entry for entry in entries if entry[1]['status'] == 'available']
            available.sort(key=lambda entry: (entry[1]['availableAt'] or 0, entry[0]['createdAt']), reverse=True)
            latest = available[0] if available else None
            cards = []
            if latest:
                cards.append(self.release_card(platform, *latest, latest=True))
            else:
                cards.append('<p class="empty">当前没有可下载版本。</p>')
            if entries:
                items = []
                for release, artifact in entries:
                    status = {'available': '可下载', 'failed': '失败', 'uploading': '上传中',
                              'publishing': '发布中', 'not_selected': '未选择'}[artifact['status']]
                    action = self.download_action(platform, release, artifact) if artifact['status'] == 'available' else ''
                    items.append('<li><span><strong>%s (%s)</strong> · %s<br><small>%s</small></span>%s</li>' % (
                        html.escape(release['version']), release['buildNumber'], status,
                        html.escape(self.format_time(release['createdAt'])), action))
                cards.append('<details><summary>发布记录</summary><ul class="history">' + ''.join(items) + '</ul></details>')
            if platform == 'harmony':
                cards.append('<div class="note"><strong>HarmonyOS 电脑安装</strong><br>'
                             '设备须开启调试并已加入调试 Profile。下载后在电脑执行 '
                             '<code>hdc install TogetherKeep-harmony-版本号.hap</code>。</div>')
            elif platform == 'ios':
                cards.append('<p class="note">仅支持 UDID 已加入 Ad Hoc Profile 的设备。新增设备后需重新签名发布。</p>')
            elif platform == 'android':
                cards.append('<p class="note">下载后请允许浏览器“安装未知应用”。覆盖安装要求签名证书一致。</p>')
            sections.append('<section id="%s"><h2>%s</h2>%s</section>' %
                            (platform, PLATFORM_LABELS[platform], ''.join(cards)))
        content = ('<nav><a href="#android">Android</a><a href="#ios">iOS</a>'
                   '<a href="#harmony">HarmonyOS</a></nav>' + ''.join(sections))
        return self.html_response(content, '内测账号：' + user['name'])

    def release_card(self, platform, release, artifact, latest=False):
        action = self.download_action(platform, release, artifact, primary=True)
        sha = html.escape(artifact['sha256'] or '')
        return ('<div class="latest"><span class="badge">最新可下载</span>'
                '<h3>%s <small>Build %s</small></h3><p>提交 <code>%s</code> · %s</p>'
                '<p class="hash">SHA-256<br><code>%s</code></p>%s</div>') % (
                    html.escape(release['version']), release['buildNumber'],
                    html.escape(release['commit'][:12]), html.escape(self.format_time(release['createdAt'])), sha, action)

    def download_action(self, platform, release, artifact, primary=False):
        label = {'android': '下载并安装 APK', 'ios': '安装 iOS 应用', 'harmony': '下载 HAP'}[platform]
        css = ' class="button"' if primary else ''
        if platform == 'ios':
            if not self.config.public_base_url.startswith('https://'):
                raise BetaError(503, 'iOS 安装要求配置受信任的 BETA_PUBLIC_BASE_URL', 'beta_public_url_required')
            ticket = self.issue_ticket(artifact['artifactId'])
            manifest_url = self.config.public_base_url + '/internal-releases/artifacts/' + \
                artifact['artifactId'] + '/manifest?ticket=' + quote(ticket)
            href = 'itms-services://?action=download-manifest&url=' + quote(manifest_url, safe='')
        else:
            href = '/internal-releases/artifacts/' + artifact['artifactId'] + '/download'
        return '<a%s href="%s">%s</a>' % (css, html.escape(href, quote=True), label)

    @staticmethod
    def format_time(value):
        return datetime.fromtimestamp(value / 1000, timezone.utc).strftime('%Y-%m-%d %H:%M UTC')

    @staticmethod
    def html_response(content, account, status=200):
        template = Path(__file__).with_name('beta_page.html').read_text(encoding='utf-8')
        page = template.replace('{{CONTENT}}', content).replace('{{ACCOUNT}}', html.escape(account))
        return BetaHTTPResponse(status, 'text/html; charset=utf-8', page.encode('utf-8'),
                                {'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff',
                                 'Referrer-Policy': 'no-referrer', 'Content-Security-Policy':
                                     "default-src 'self'; style-src 'unsafe-inline'; form-action 'self'; "
                                     "frame-ancestors 'none'; base-uri 'none'"})

    @classmethod
    def login_page(cls, message=''):
        notice = '<p class="error">' + html.escape(message) + '</p>' if message else ''
        content = ('<section class="login"><h2>内测人员登录</h2>' + notice +
                   '<form method="post" action="/beta/login">'
                   '<label>用户名<input name="username" autocomplete="username" maxlength="40" required></label>'
                   '<label>密码<input type="password" name="password" autocomplete="current-password" '
                   'maxlength="128" required></label><button type="submit">登录</button></form>'
                   '<p class="note">仅内测名单中的 TogetherKeep 账号可查看安装包。</p></section>')
        return cls.html_response(content, '内部测试分发', 401 if message else 200)
