"""离线测试版本归并，不访问 GitHub。"""
import hashlib
import json
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from package_release import windows_version
from publish_release import RELEASES, publish, upload_asset


class PublishTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.folder = Path(tmp.name)
        self.releases = {}
        self.assets = {}
        self.calls = []
        mock = patch('publish_release.gh', self.gh)
        mock.start()
        self.addCleanup(mock.stop)
        self.list_reads = 0
        self.stale_reads = 0
        self.upload = patch('publish_release.upload_asset', self.upload_asset)
        self.upload.start()
        self.addCleanup(self.upload.stop)
        sleeper = patch('publish_release.time.sleep')
        self.sleep = sleeper.start()
        self.addCleanup(sleeper.stop)
        for name in ['轻取.apk', '轻取-ios-unsigned.ipa', '轻取-macos.zip',
                     '轻取-linux.tar.gz', '轻取-1.0.0-windows-setup.exe']:
            (self.folder / name).write_bytes(name.encode())

    def gh(self, *args):
        self.assertEqual(args[0], 'api')
        if args[1] == '--paginate':
            self.list_reads += 1
            return json.dumps([[], list(self.releases.values())])
        if args[1] == '--method' and args[2] == 'POST':
            self.assertEqual(args[3], RELEASES)
            tag = next(v.split('=', 1)[1] for v in args if v.startswith('tag_name='))
            self.assertNotIn(tag, self.releases)
            self.assertIn('draft=true', args)
            self.calls.append(('create', tag))
            self.releases[tag] = dict(id=len(self.releases)+10, tag_name=tag, draft=True,
                                      prerelease=True, assets=[])
            self.assets[tag] = {}
            return json.dumps(self.releases[tag])
        if args[1] == '--method':
            self.assertEqual(args[2], 'PATCH')
            self.assertIn('draft=false', args)
            release = self.by_id(int(args[3].split('/')[-1]))
            self.calls.append(('edit', release['tag_name']))
            release['draft'] = False
        else:
            release = self.by_id(int(args[1].split('/')[-1]))
            if self.stale_reads:
                self.stale_reads -= 1
                return json.dumps(dict(release, assets=[]))
        return json.dumps(release)

    def by_id(self, release_id):
        return next(r for r in self.releases.values() if r['id'] == release_id)

    def upload_asset(self, release_id, path, label, old):
        release = self.by_id(release_id)
        tag = release['tag_name']
        self.calls.append(('upload', tag))
        if old:
            del self.assets[tag][old['name']]
        self.assets[tag][label] = path.read_bytes()
        release['assets'] = [
            dict(id=i, name=name, label=name, digest='sha256:' + hashlib.sha256(data).hexdigest())
            for i, (name, data) in enumerate(self.assets[tag].items(), 1)]

    def build(self, target='all', mode='draft', version='1.0.0+1'):
        spec = self.folder / 'pubspec.yaml'
        spec.write_text(f'version: {version}\n')
        publish(self.folder, windows_version(spec)[0], target, mode, 'abc')

    def test_merge_and_skip_identical(self):
        self.build()
        self.calls.clear()
        self.build(version='1.0.0+2')
        self.assertEqual(self.calls, [])
        (self.folder / '轻取.apk').write_bytes(b'new')
        self.build('android', 'prerelease')
        self.assertEqual([c for c, _ in self.calls], ['upload', 'upload', 'edit'])
        assets = self.assets['v1.0.0']
        self.assertEqual(len(assets), 6)
        self.assertEqual(assets['QingQu.apk'], b'new')
        self.assertTrue(all(name.isascii() for name in assets))
        self.assertIn('QingQu-1.0.0-windows-setup.exe', assets)
        manifest = assets['SHA256SUMS.txt'].decode().splitlines()
        self.assertEqual(len(manifest), 5)
        for line in manifest:
            digest, name = line.split('  ')
            self.assertEqual(digest, hashlib.sha256(assets[name]).hexdigest())

    def test_incremental_and_new_version(self):
        self.build('windows', 'prerelease')
        self.build('linux', 'prerelease')
        self.build('android', 'draft', '1.0.1+1')
        self.assertEqual(set(self.releases), {'v1.0.0', 'v1.0.1'})
        self.assertEqual(len(self.assets['v1.0.0']), 3)
        self.assertEqual(len(self.assets['v1.0.1']), 2)

    def test_protect_public_and_stable(self):
        self.build('windows', 'prerelease')
        self.calls.clear()
        with self.assertRaises(RuntimeError):
            self.build('android', 'draft')
        self.releases['v1.0.0']['prerelease'] = False
        with self.assertRaises(RuntimeError):
            self.build('android', 'prerelease')
        self.assertEqual(self.calls, [])

    def test_missing_package(self):
        (self.folder / '轻取-ios-unsigned.ipa').unlink()
        with self.assertRaises(ValueError):
            self.build()
        self.assertEqual(self.calls, [])

    def test_draft_created_once_despite_delayed_assets(self):
        self.stale_reads = 2
        self.build('windows', 'prerelease')
        self.assertEqual(self.list_reads, 1)
        self.assertEqual(self.sleep.call_count, 2)
        self.assertEqual([c for c, _ in self.calls], ['create', 'upload', 'upload', 'edit'])

    def test_unverified_assets_leave_draft(self):
        self.stale_reads = 10
        with self.assertRaisesRegex(RuntimeError, '远端校验未通过'):
            self.build('windows', 'prerelease')
        self.assertTrue(self.releases['v1.0.0']['draft'])
        self.assertEqual(self.list_reads, 1)

    def test_reuse_draft_without_recreating(self):
        self.build('windows')
        self.calls.clear()
        self.build('windows', 'prerelease')
        self.assertEqual(self.calls, [('edit', 'v1.0.0')])

    def test_retry_read_does_not_repeat_mutations(self):
        def transient(*args):
            if args == ('api', RELEASES + '/10') and not self.sleep.called:
                raise subprocess.CalledProcessError(1, 'gh')
            return self.gh(*args)

        with patch('publish_release.gh', transient):
            self.build('windows', 'prerelease')
        self.sleep.assert_called_once_with(1)
        self.assertEqual([c for c, _ in self.calls], ['create', 'upload', 'upload', 'edit'])

    def test_duplicate_drafts_are_not_modified(self):
        self.build('windows')
        self.releases['duplicate'] = dict(self.releases['v1.0.0'], id=22)
        self.calls.clear()
        with self.assertRaisesRegex(RuntimeError, '多份 Release'):
            self.build('windows', 'prerelease')
        self.assertEqual(self.calls, [])

    @patch.dict('os.environ', GH_TOKEN='test', GITHUB_REPOSITORY='sample/app')
    @patch('publish_release.http.client.HTTPSConnection')
    @patch('publish_release.gh')
    def test_upload_targets_exact_release_and_asset(self, cli, connection):
        from urllib.parse import urlsplit, parse_qs
        path = self.folder / '轻取.apk'
        path.write_bytes(b'apk')
        client = connection.return_value
        client.getresponse.return_value.status = 201
        client.getresponse.return_value.read.return_value = json.dumps({'name': 'QingQu.apk'}).encode()
        upload_asset(42, path, 'QingQu.apk', {'id': 81})
        cli.assert_called_once_with('api','--method','DELETE',RELEASES+'/assets/81')
        method, url = client.request.call_args.args
        self.assertEqual(method, 'POST')
        self.assertEqual(urlsplit(url).path, '/repos/sample/app/releases/42/assets')
        self.assertEqual(parse_qs(urlsplit(url).query), {'label':['QingQu.apk'], 'name':['QingQu.apk']})
        self.assertEqual(client.request.call_args.kwargs['headers']['Content-Length'], '3')
        client.close.assert_called_once()

    def test_same_version_replaces_old_attachment_even_if_digest_matches(self):
        self.build('windows')
        name = 'QingQu-1.0.0-windows-setup.exe'
        previous = '-1.0.0-windows-setup.exe'
        assets = self.assets['v1.0.0']
        assets[previous] = assets.pop(name)
        asset = next(a for a in self.releases['v1.0.0']['assets'] if a['name'] == name)
        asset.update(name=previous, label='轻取-1.0.0-windows-setup.exe')
        self.build('windows')
        self.assertNotIn(previous, assets)
        self.assertIn(name, assets)
        self.assertIn(name, assets['SHA256SUMS.txt'].decode())
