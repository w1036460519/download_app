"""离线测试版本归并，不访问 GitHub。"""
import hashlib
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from package_release import windows_version
from publish_release import publish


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
        for name in ['轻取.apk', '轻取-ios-unsigned.ipa', '轻取-macos.zip',
                     '轻取-linux.tar.gz', '轻取-1.0.0-windows-setup.exe']:
            (self.folder / name).write_bytes(name.encode())

    def gh(self, *args):
        if args[0] == 'api':
            return json.dumps([[], list(self.releases.values())])
        _, command, tag, *flags = args
        self.calls.append((command, tag))
        if command == 'create':
            self.assertNotIn(tag, self.releases)
            self.assertIn('--draft', flags)
            self.releases[tag] = dict(tag_name=tag, draft=True, prerelease=True, assets=[])
            self.assets[tag] = {}
        elif command == 'upload':
            path = Path(flags[0].split('#')[0])
            self.assets[tag][path.name] = path.read_bytes()
            self.releases[tag]['assets'] = [
                dict(name=name, digest='sha256:' + hashlib.sha256(data).hexdigest())
                for name, data in self.assets[tag].items()]
        elif command == 'edit':
            self.assertIn('--draft=false', flags)
            self.releases[tag]['draft'] = False
        else:
            self.fail(command)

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
