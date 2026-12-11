"""Exercise private internal releases through the real HTTP service."""
import base64
import hashlib
import importlib.util
import json
import os
import re
import time
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch
from urllib.error import HTTPError
from urllib.parse import unquote, urlencode
from urllib.request import build_opener, HTTPRedirectHandler, Request, urlopen

from test_collaboration import CollaborationFixture
from server import Database
from beta import BetaConfig, MAX_ARTIFACT_BYTES


CLIENT_PATH = Path(__file__).resolve().parents[1] / '.github' / 'ci' / 'beta_client.py'
CLIENT_SPEC = importlib.util.spec_from_file_location('beta_client', CLIENT_PATH)
beta_client = importlib.util.module_from_spec(CLIENT_SPEC)
CLIENT_SPEC.loader.exec_module(beta_client)


class FakeObjectStore:
    def __init__(self):
        self.objects = {}
        self.deleted = []
        self.download_expiries = []
        self.upload_expiries = []

    def presign_put(self, key, size, content_type, expires, sha256):
        self.upload_expiries.append(expires)
        return 'https://objects.example/upload/' + key

    def presign_get(self, key, filename, content_type, expires):
        self.download_expiries.append(expires)
        return 'https://objects.example/download/' + key + '?filename=' + filename

    def head(self, key):
        content = self.objects[key]
        return {'size': len(content), 'etag': hashlib.sha256(content).hexdigest(),
                'checksum': base64.b64encode(hashlib.sha256(content).digest()).decode('ascii')}

    def copy(self, source_key, destination_key, source_etag):
        if hashlib.sha256(self.objects[source_key]).hexdigest() != source_etag:
            from beta import BetaError
            raise BetaError(409, 'source changed during copy')
        self.objects[destination_key] = self.objects[source_key]

    def delete(self, key):
        self.deleted.append(key)
        self.objects.pop(key, None)


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


class BetaFixture(CollaborationFixture):
    def setUp(self):
        super().setUp()
        self.owner_id = self.ok('/state', token=self.owner)['user']['id']
        self.objects = FakeObjectStore()
        self.ci_token = 'test-ci-token-that-is-not-a-user-session'
        config = BetaConfig(
            tester_ids=frozenset({self.owner_id}), ci_token=self.ci_token,
            public_base_url='https://service.example', s3_bucket='private-test-bucket',
        )
        self.server.store = Database(self.server.store.path, config, self.objects)

    def create(self, run_id='run-1', version='0.1.0', build=1, platforms=None):
        return self.ok('/internal-releases/ci/releases', {
            'runId': run_id, 'version': version, 'buildNumber': build,
            'commit': 'abcdef1234567890abcdef1234567890abcdef12',
            'platforms': platforms or ['android'],
        }, self.ci_token)

    @staticmethod
    def artifact(release, platform='android'):
        return next(item for item in release['artifacts'] if item['platform'] == platform)

    def publish(self, run_id='run-1', version='0.1.0', build=1, platform='android', content=b'signed-package'):
        release = self.create(run_id, version, build, [platform])
        artifact = self.artifact(release, platform)
        artifact_id = artifact['artifactId']
        upload = self.ok('/internal-releases/ci/artifacts/' + artifact_id + '/upload',
                         {'size': len(content), 'sha256': hashlib.sha256(content).hexdigest()}, self.ci_token)
        self.assertEqual(upload['expiresAt'] > int(time.time() * 1000), True)
        with self.server.store.connect() as db:
            key = db.execute('SELECT upload_key FROM beta_artifacts WHERE id=?', (artifact_id,)).fetchone()[0]
        self.objects.objects[key] = content
        completed = self.ok('/internal-releases/ci/artifacts/' + artifact_id + '/complete', {
            'uploadId': upload['uploadId'], 'size': len(content), 'sha256': hashlib.sha256(content).hexdigest(),
        }, self.ci_token)['artifact']
        self.assertEqual(completed['status'], 'available')
        with self.server.store.connect() as db:
            final_key = db.execute('SELECT object_key FROM beta_artifacts WHERE id=?', (artifact_id,)).fetchone()[0]
        return release['releaseId'], artifact_id, final_key

    def raw(self, path, data=None, headers=None, method=None, follow=True):
        request = Request(self.address + path, data=data, method=method, headers=headers or {})
        opener = build_opener() if follow else build_opener(NoRedirect)
        try:
            response = opener.open(request, timeout=10)
        except HTTPError as exc:
            response = exc
        with response:
            return response.code, response.headers, response.read()


class InternalReleaseAPI(BetaFixture):
    def test_tester_login_cookie_and_page_authorization(self):
        code, headers, page = self.raw('/beta')
        self.assertEqual(code, 200)
        self.assertEqual(headers['Content-Type'], 'text/html; charset=utf-8')
        self.assertIn('内测人员登录', page.decode())
        self.assertEqual(headers['Cache-Control'], 'no-store')
        self.assertEqual(self.call('/internal-releases')[0], 401)
        self.assertEqual(self.call('/internal-releases', token=self.peer)[0], 403)
        self.assertEqual(self.ok('/internal-releases', token=self.owner), {'releases': []})

        form = urlencode({'username': '林夏', 'password': 'sample-1'}).encode()
        code, headers, _ = self.raw('/beta/login', form, {'Content-Type': 'application/x-www-form-urlencoded'},
                                    follow=False)
        self.assertEqual(code, 303)
        self.assertEqual(headers['Location'], '/beta')
        cookie = headers['Set-Cookie']
        self.assertIn('HttpOnly', cookie)
        self.assertIn('Secure', cookie)
        self.assertIn('SameSite=Strict', cookie)
        self.assertNotIn('togetherkeep_beta=', self.raw('/beta')[2].decode())
        code, headers, page = self.raw('/beta', headers={'Cookie': cookie.split(';', 1)[0]})
        self.assertEqual(code, 200)
        self.assertIn('内测账号：林夏', page.decode())
        self.assertEqual(headers['X-Content-Type-Options'], 'nosniff')

        form = urlencode({'username': '林夏', 'password': 'wrong-password'}).encode()
        code, _, page = self.raw('/beta/login', form, {'Content-Type': 'application/x-www-form-urlencoded'})
        self.assertEqual(code, 401)
        self.assertIn('用户名或密码错误', page.decode())

    def test_ci_upload_completion_is_authorized_idempotent_and_independent(self):
        invalid = {'runId': 'bad', 'version': '1.0', 'buildNumber': 1,
                   'commit': 'abcdef1', 'platforms': ['android']}
        self.assertEqual(self.call('/internal-releases/ci/releases', invalid)[0], 401)
        self.assertEqual(self.call('/internal-releases/ci/releases', invalid, self.ci_token)[0], 400)
        created = self.create(platforms=['android', 'ios', 'harmony'])
        self.assertEqual({item['status'] for item in created['artifacts']}, {'uploading'})
        self.assertEqual(self.create(platforms=['android', 'ios', 'harmony']), created)
        body = {'runId': 'run-1', 'version': '0.1.0', 'buildNumber': 1,
                'commit': 'abcdef1234567890abcdef1234567890abcdef12', 'platforms': ['android']}
        self.assertEqual(self.call('/internal-releases/ci/releases', body, self.ci_token)[0], 409)

    def test_upload_checks_size_hash_and_available_immutability(self):
        created = self.create()
        artifact_id = self.artifact(created)['artifactId']
        path = '/internal-releases/ci/artifacts/' + artifact_id
        self.assertEqual(self.call(path + '/upload', {'size': 0}, self.ci_token)[0], 400)
        self.assertEqual(self.call(path + '/upload', {'size': MAX_ARTIFACT_BYTES + 1}, self.ci_token)[0], 400)
        upload = self.ok(path + '/upload', {'size': 4, 'sha256': hashlib.sha256(b'four').hexdigest()},
                         self.ci_token)
        self.assertEqual(upload['contentType'], 'application/vnd.android.package-archive')
        self.assertEqual(self.objects.upload_expiries, [3600])
        self.assertEqual(self.call(path + '/complete', {'size': 4, 'sha256': 'x'}, self.ci_token)[0], 400)
        with self.server.store.connect() as db:
            key = db.execute('SELECT upload_key FROM beta_artifacts WHERE id=?', (artifact_id,)).fetchone()[0]
        self.objects.objects[key] = b'xxx'
        self.assertEqual(self.call(path + '/complete', {'uploadId': upload['uploadId'], 'size': 4,
                                                         'sha256': '0' * 64}, self.ci_token)[0], 409)
        upload = self.ok(path + '/upload', {'size': 4, 'sha256': hashlib.sha256(b'four').hexdigest()},
                         self.ci_token)
        with self.server.store.connect() as db:
            key = db.execute('SELECT upload_key FROM beta_artifacts WHERE id=?', (artifact_id,)).fetchone()[0]
        self.objects.objects[key] = b'four'
        body = {'uploadId': upload['uploadId'], 'size': 4, 'sha256': hashlib.sha256(b'four').hexdigest()}
        self.assertEqual(self.ok(path + '/complete', body, self.ci_token)['artifact']['status'], 'available')
        self.assertEqual(self.ok(path + '/complete', body, self.ci_token)['artifact']['status'], 'available')
        self.assertEqual(self.call(path + '/upload', {'size': 4, 'sha256': hashlib.sha256(b'four').hexdigest()},
                                   self.ci_token)[0], 409)
        self.assertEqual(self.call(path + '/complete', dict(body, sha256='1' * 64), self.ci_token)[0], 409)
        self.assertEqual(self.call(path + '/fail', {'message': 'late failure'}, self.ci_token)[0], 409)

    def test_failed_platform_does_not_hide_available_platform(self):
        release = self.create(platforms=['android', 'ios'])
        android = self.artifact(release, 'android')['artifactId']
        ios = self.artifact(release, 'ios')['artifactId']
        self.ok('/internal-releases/ci/artifacts/' + ios + '/fail', {'message': '签名失败'}, self.ci_token)
        releases = self.ok('/internal-releases', token=self.owner)['releases']
        self.assertEqual(len(releases), 1)
        states = {item['platform']: item['status'] for item in releases[0]['artifacts']}
        self.assertEqual(states, {'android': 'uploading', 'ios': 'failed', 'harmony': 'not_selected'})
        upload = self.ok('/internal-releases/ci/artifacts/' + android + '/upload',
                {'size': 3, 'sha256': hashlib.sha256(b'apk').hexdigest()}, self.ci_token)
        with self.server.store.connect() as db:
            key = db.execute('SELECT upload_key FROM beta_artifacts WHERE id=?', (android,)).fetchone()[0]
        self.objects.objects[key] = b'apk'
        self.ok('/internal-releases/ci/artifacts/' + android + '/complete',
                {'uploadId': upload['uploadId'], 'size': 3, 'sha256': hashlib.sha256(b'apk').hexdigest()},
                self.ci_token)
        states = {item['platform']: item['status']
                  for item in self.ok('/internal-releases', token=self.owner)['releases'][0]['artifacts']}
        self.assertEqual(states, {'android': 'available', 'ios': 'failed', 'harmony': 'not_selected'})

    def test_android_redirect_and_ios_manifest_use_short_lived_private_urls(self):
        self.publish('android-run', '0.1.0', 1, 'android', b'apk')
        _, ios_id, _ = self.publish('ios-run', '0.1.0', 2, 'ios', b'ipa')
        releases = self.ok('/internal-releases', token=self.owner)['releases']
        android = next(item for release in releases for item in release['artifacts']
                       if item['platform'] == 'android' and item['status'] == 'available')
        ios = next(item for release in releases for item in release['artifacts']
                   if item['platform'] == 'ios' and item['status'] == 'available')
        self.assertNotIn('downloadUrl', ios)
        code, _, _ = self.raw(android['downloadUrl'], follow=False)
        self.assertEqual(code, 401)
        code, headers, _ = self.raw(android['downloadUrl'], headers={'Authorization': 'Bearer ' + self.owner},
                                    follow=False)
        self.assertEqual(code, 302)
        self.assertTrue(headers['Location'].startswith('https://objects.example/download/internal-releases/'))
        self.assertEqual(self.objects.download_expiries[-1], 600)
        self.assertEqual(self.call(android['downloadUrl'], token=self.peer)[0], 403)
        self.assertEqual(self.call('/internal-releases/artifacts/' + ios_id + '/download', token=self.owner)[0], 400)

        _, _, page = self.raw('/beta', headers={'Authorization': 'Bearer ' + self.owner})
        match = re.search(r'href="(itms-services://[^"]+)"', page.decode().replace('&amp;', '&'))
        self.assertIsNotNone(match)
        manifest_url = unquote(match.group(1).split('&url=', 1)[1])
        path = manifest_url[len('https://service.example'):]
        code, headers, manifest = self.raw(path)
        self.assertEqual(code, 200)
        self.assertEqual(headers['Content-Type'], 'text/xml; charset=utf-8')
        self.assertIn(b'<string>com.togetherkeep.ios</string>', manifest)
        self.assertIn(b'https://objects.example/download/', manifest)
        self.assertEqual(self.raw('/internal-releases/artifacts/' + ios_id + '/manifest?ticket=invalid')[0], 401)

    def test_harmony_page_contains_download_and_computer_install_instructions(self):
        self.publish(platform='harmony')
        _, _, page = self.raw('/beta', headers={'Authorization': 'Bearer ' + self.owner})
        text = page.decode()
        self.assertIn('下载 HAP', text)
        self.assertIn('hdc install', text)
        self.assertIn('安装未知应用', text)

    def test_retention_deletes_only_oldest_successful_artifact(self):
        published = [self.publish('run-' + str(number), '0.1.' + str(number), number, content=bytes([number]))
                     for number in range(1, 5)]
        with self.server.store.connect() as db:
            rows = db.execute("SELECT id FROM beta_artifacts WHERE platform='android' AND status='available'").fetchall()
            old = db.execute('SELECT status FROM beta_artifacts WHERE id=?', (published[0][1],)).fetchone()
        self.assertEqual(len(rows), 3)
        self.assertIsNone(old)
        with self.server.store.connect() as db:
            db.execute('UPDATE beta_pending_objects SET delete_after=1 WHERE object_key=?', (published[0][2],))
        self.ok('/internal-releases', token=self.owner)
        self.assertIn(published[0][2], self.objects.deleted)
        release_ids = {release['id'] for release in self.ok('/internal-releases', token=self.owner)['releases']}
        self.assertNotIn(published[0][0], release_ids)

    def test_manual_delete_is_platform_scoped_and_latest_falls_back(self):
        first_release, first_android, _ = self.publish('first', '0.1.0', 1, 'android', b'first')
        second_release, second_android, _ = self.publish('second', '0.2.0', 2, 'android', b'second')
        # Add iOS to the second release through an independent release is not allowed; use a shared run instead.
        shared = self.create('shared', '0.3.0', 3, ['android', 'ios'])
        self.assertEqual(len(shared['artifacts']), 2)
        self.ok('/internal-releases/ci/delete', {'releaseId': second_release, 'platform': 'android'}, self.ci_token)
        releases = self.ok('/internal-releases', token=self.owner)['releases']
        available = [item for release in releases for item in release['artifacts'] if item['status'] == 'available']
        self.assertEqual([item['artifactId'] for item in available], [first_android])
        _, _, page = self.raw('/beta', headers={'Authorization': 'Bearer ' + self.owner})
        self.assertIn('0.1.0', page.decode())
        self.assertEqual(self.call('/internal-releases/ci/delete',
                                   {'releaseId': second_release, 'platform': 'ios'}, self.ci_token)[0], 404)

    def test_real_ci_client_matches_service_contract(self):
        package = Path(self.temp.name) / 'TogetherKeep.apk'
        package.write_bytes(b'client-contract-package')

        def put(upload_url, content_type, path, size, checksum_sha256):
            self.assertEqual(content_type, 'application/vnd.android.package-archive')
            self.assertEqual(path.stat().st_size, size)
            expected = base64.b64encode(hashlib.sha256(path.read_bytes()).digest()).decode('ascii')
            self.assertEqual(checksum_sha256, expected)
            key = unquote(upload_url.split('/upload/', 1)[1])
            self.objects.objects[key] = path.read_bytes()

        environment = {'BETA_SERVICE_URL': self.address, 'BETA_CI_TOKEN': self.ci_token}
        with patch.dict(os.environ, environment), patch.object(beta_client, '_put', side_effect=put):
            release_id = beta_client.create_release(SimpleNamespace(
                run_id='real-client-run', version='1.0.0-beta.1', build_number=9,
                commit='abcdef1234567890abcdef1234567890abcdef12', platforms='android', output=None))
            release = self.ok('/internal-releases', token=self.owner)['releases'][0]
            artifact_id = release['artifacts'][0]['artifactId']
            beta_client.upload_artifact(SimpleNamespace(artifact_id=artifact_id, file=str(package)))
            artifact = self.ok('/internal-releases', token=self.owner)['releases'][0]['artifacts'][0]
            self.assertEqual(artifact['status'], 'available')
            self.assertEqual(artifact['sha256'], hashlib.sha256(package.read_bytes()).hexdigest())
            beta_client.delete_release(SimpleNamespace(release_id=release_id, platform='android'))
        self.assertEqual(self.ok('/internal-releases', token=self.owner), {'releases': []})

    def test_ci_client_signs_content_length_type_and_checksum_headers(self):
        package = Path(self.temp.name) / 'checksum.apk'
        content = b'checksum-header-contract'
        package.write_bytes(content)
        checksum = base64.b64encode(hashlib.sha256(content).digest()).decode('ascii')
        with patch.object(beta_client, '_open', return_value=None) as opened:
            beta_client._put('https://objects.example/signed-put', 'application/vnd.android.package-archive',
                             package, len(content), checksum)
        request = opened.call_args[0][0]
        headers = {name.lower(): value for name, value in request.header_items()}
        self.assertEqual(headers['content-length'], str(len(content)))
        self.assertEqual(headers['content-type'], 'application/vnd.android.package-archive')
        self.assertEqual(headers['x-amz-checksum-sha256'], checksum)

    def test_old_upload_attempt_cannot_replace_available_or_deleted_object(self):
        created = self.create()
        artifact_id = self.artifact(created)['artifactId']
        path = '/internal-releases/ci/artifacts/' + artifact_id
        first = self.ok(path + '/upload', {'size': 3, 'sha256': hashlib.sha256(b'old').hexdigest()},
                        self.ci_token)
        with self.server.store.connect() as db:
            first_key = db.execute('SELECT upload_key FROM beta_artifacts WHERE id=?', (artifact_id,)).fetchone()[0]
        self.objects.objects[first_key] = b'old'
        second = self.ok(path + '/upload', {'size': 3, 'sha256': hashlib.sha256(b'new').hexdigest()},
                         self.ci_token)
        self.assertNotEqual(first['uploadId'], second['uploadId'])
        with self.server.store.connect() as db:
            current_key = db.execute('SELECT upload_key FROM beta_artifacts WHERE id=?', (artifact_id,)).fetchone()[0]
        self.assertNotEqual(first_key, current_key)
        self.objects.objects[current_key] = b'new'
        old_complete = {'uploadId': first['uploadId'], 'size': 3,
                        'sha256': hashlib.sha256(b'old').hexdigest()}
        self.assertEqual(self.call(path + '/complete', old_complete, self.ci_token)[0], 409)
        new_complete = {'uploadId': second['uploadId'], 'size': 3,
                        'sha256': hashlib.sha256(b'new').hexdigest()}
        self.ok(path + '/complete', new_complete, self.ci_token)
        with self.server.store.connect() as db:
            final_key = db.execute('SELECT object_key FROM beta_artifacts WHERE id=?', (artifact_id,)).fetchone()[0]
        self.assertNotEqual(final_key, current_key)
        self.objects.objects[first_key] = b'changed-by-old-url'
        self.objects.objects[current_key] = b'replayed-current-url'
        self.assertEqual(self.objects.objects[final_key], b'new')
        release_id = created['releaseId']
        self.ok('/internal-releases/ci/delete', {'releaseId': release_id}, self.ci_token)
        self.assertNotIn(final_key, self.objects.objects)
        self.objects.objects[current_key] = b'recreated-by-old-url'
        self.assertEqual(self.call('/internal-releases/artifacts/' + artifact_id + '/download',
                                   token=self.owner)[0], 404)
        with self.server.store.connect() as db:
            db.execute('UPDATE beta_pending_objects SET delete_after=1 WHERE object_key=?', (current_key,))
        self.ok('/internal-releases', token=self.owner)
        self.assertNotIn(current_key, self.objects.objects)

    def test_copy_window_replay_fails_instead_of_publishing_changed_bytes(self):
        created = self.create('copy-window')
        artifact_id = self.artifact(created)['artifactId']
        path = '/internal-releases/ci/artifacts/' + artifact_id
        upload = self.ok(path + '/upload', {'size': 4, 'sha256': hashlib.sha256(b'good').hexdigest()},
                         self.ci_token)
        with self.server.store.connect() as db:
            row = db.execute('SELECT object_key,upload_key FROM beta_artifacts WHERE id=?', (artifact_id,)).fetchone()
        source, final = row['upload_key'], row['object_key']
        self.objects.objects[source] = b'good'
        original_copy = self.objects.copy

        def replay_during_copy(source_key, destination_key, source_etag):
            self.objects.objects[source_key] = b'evil'
            return original_copy(source_key, destination_key, source_etag)

        body = {'uploadId': upload['uploadId'], 'size': 4, 'sha256': hashlib.sha256(b'good').hexdigest()}
        with patch.object(self.objects, 'copy', side_effect=replay_during_copy):
            self.assertEqual(self.call(path + '/complete', body, self.ci_token)[0], 409)
        self.assertNotIn(final, self.objects.objects)
        with self.server.store.connect() as db:
            self.assertEqual(db.execute('SELECT status FROM beta_artifacts WHERE id=?',
                                        (artifact_id,)).fetchone()[0], 'failed')

    def test_late_previous_copy_cannot_overwrite_new_generation(self):
        created = self.create('generation')
        artifact_id = self.artifact(created)['artifactId']
        path = '/internal-releases/ci/artifacts/' + artifact_id
        first = self.ok(path + '/upload', {'size': 3, 'sha256': hashlib.sha256(b'old').hexdigest()},
                        self.ci_token)
        with self.server.store.connect() as db:
            row = db.execute('SELECT object_key,upload_key FROM beta_artifacts WHERE id=?', (artifact_id,)).fetchone()
        first_final, first_temp = row['object_key'], row['upload_key']
        self.objects.objects[first_temp] = b'old'
        old_etag = self.objects.head(first_temp)['etag']
        with self.server.store.connect() as db:
            db.execute("UPDATE beta_artifacts SET status='failed' WHERE id=?", (artifact_id,))
        second = self.ok(path + '/upload', {'size': 3, 'sha256': hashlib.sha256(b'new').hexdigest()},
                         self.ci_token)
        with self.server.store.connect() as db:
            row = db.execute('SELECT object_key,upload_key FROM beta_artifacts WHERE id=?', (artifact_id,)).fetchone()
        second_final, second_temp = row['object_key'], row['upload_key']
        self.assertNotEqual(first_final, second_final)
        self.objects.objects[second_temp] = b'new'
        body = {'uploadId': second['uploadId'], 'size': 3, 'sha256': hashlib.sha256(b'new').hexdigest()}
        self.ok(path + '/complete', body, self.ci_token)
        self.objects.copy(first_temp, first_final, old_etag)
        self.assertEqual(self.objects.objects[second_final], b'new')
        old_body = {'uploadId': first['uploadId'], 'size': 3, 'sha256': hashlib.sha256(b'old').hexdigest()}
        self.assertEqual(self.call(path + '/complete', old_body, self.ci_token)[0], 409)
        with self.server.store.connect() as db:
            current = db.execute('SELECT object_key FROM beta_artifacts WHERE id=?', (artifact_id,)).fetchone()[0]
        self.assertEqual(current, second_final)

    def test_cookie_cannot_authenticate_existing_mutation_api(self):
        form = urlencode({'username': '林夏', 'password': 'sample-1'}).encode()
        _, headers, _ = self.raw('/beta/login', form, {'Content-Type': 'application/x-www-form-urlencoded'},
                                 follow=False)
        cookie = headers['Set-Cookie'].split(';', 1)[0]
        body = json.dumps({'title': 'must stay unauthorized'}).encode()
        code, _, _ = self.raw('/todos', body, {'Cookie': cookie, 'Content-Type': 'application/json'})
        self.assertEqual(code, 401)

    def test_failed_retry_resumes_without_replacing_available_artifact(self):
        release = self.create(platforms=['android', 'ios'])
        android = self.artifact(release, 'android')['artifactId']
        ios = self.artifact(release, 'ios')['artifactId']
        self.ok('/internal-releases/ci/artifacts/' + ios + '/fail', {'message': 'profile expired'}, self.ci_token)
        retried = self.create(platforms=['android', 'ios'])
        states = {item['platform']: item['status'] for item in retried['artifacts']}
        self.assertEqual(states, {'android': 'uploading', 'ios': 'uploading'})
        upload = self.ok('/internal-releases/ci/artifacts/' + android + '/upload',
                {'size': 3, 'sha256': hashlib.sha256(b'apk').hexdigest()}, self.ci_token)
        with self.server.store.connect() as db:
            key = db.execute('SELECT upload_key FROM beta_artifacts WHERE id=?', (android,)).fetchone()[0]
        self.objects.objects[key] = b'apk'
        complete_body = {'uploadId': upload['uploadId'], 'size': 3, 'sha256': hashlib.sha256(b'apk').hexdigest()}
        self.ok('/internal-releases/ci/artifacts/' + android + '/complete', complete_body, self.ci_token)
        retried = self.create(platforms=['android', 'ios'])
        states = {item['platform']: item['status'] for item in retried['artifacts']}
        self.assertEqual(states, {'android': 'available', 'ios': 'uploading'})

    def test_old_failure_object_is_physically_cleaned_by_later_release(self):
        created = self.create('old-failure')
        artifact_id = self.artifact(created)['artifactId']
        with self.server.store.connect() as db:
            key = db.execute('SELECT object_key FROM beta_artifacts WHERE id=?', (artifact_id,)).fetchone()[0]
        self.objects.objects[key] = b'partial'
        self.ok('/internal-releases/ci/artifacts/' + artifact_id + '/fail', {'message': 'interrupted'}, self.ci_token)
        with self.server.store.connect() as db:
            db.execute('UPDATE beta_artifacts SET updated_at=?,upload_expires_at=1 WHERE id=?',
                       (int(time.time() * 1000) - 31 * 24 * 3600 * 1000, artifact_id,))
        self.create('new-release', '0.2.0', 2)
        with self.server.store.connect() as db:
            db.execute('UPDATE beta_pending_objects SET delete_after=1 WHERE object_key=?', (key,))
        self.ok('/internal-releases', token=self.owner)
        self.assertIn(key, self.objects.deleted)
        self.assertNotIn(key, self.objects.objects)
        with self.server.store.connect() as db:
            self.assertIsNone(db.execute('SELECT 1 FROM beta_artifacts WHERE id=?', (artifact_id,)).fetchone())

    def test_expired_upload_and_old_failure_are_not_downloadable(self):
        created = self.create()
        artifact_id = self.artifact(created)['artifactId']
        with self.server.store.connect() as db:
            db.execute('UPDATE beta_artifacts SET upload_expires_at=1 WHERE id=?', (artifact_id,))
        releases = self.ok('/internal-releases', token=self.owner)['releases']
        self.assertEqual(releases[0]['artifacts'][0]['status'], 'failed')
        self.assertEqual(self.call('/internal-releases/artifacts/' + artifact_id + '/download', token=self.owner)[0], 404)
        with self.server.store.connect() as db:
            db.execute('UPDATE beta_artifacts SET updated_at=? WHERE id=?',
                       (int(time.time() * 1000) - 31 * 24 * 3600 * 1000, artifact_id))
        self.assertEqual(self.ok('/internal-releases', token=self.owner), {'releases': []})
