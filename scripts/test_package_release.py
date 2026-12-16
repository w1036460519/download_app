"""Exercise the release checks without requiring a Flutter SDK."""
import stat
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest.mock import patch

from package_release import (ANDROID, PROJECT, check_apk, check_bundle, package_apple,
                             package_windows, windows_version)


def elf(arch):
    return b'\x7fELF\x02\x01' + bytes(12) + bytes([183 if arch == 'arm64' else 62, 0])


class PackageTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)

    def apk(self, omit=None):
        path = self.root / 'app.apk'
        with zipfile.ZipFile(path, 'w') as apk:
            for abi, arch in ANDROID.items():
                for lib in ['libapp.so', 'libflutter.so', f'download-android-{arch}.so']:
                    if lib != omit:
                        apk.writestr(f'lib/{abi}/{lib}', elf(arch))
        return path

    def test_android_extra_abi(self):
        path = self.apk()
        check_apk(path)
        with zipfile.ZipFile(path, 'a') as apk:
            apk.writestr('lib/armeabi-v7a/libflutter.so', b'old')
        with self.assertRaises(ValueError):
            check_apk(path)

    def test_android_missing_engine(self):
        with self.assertRaises(KeyError):
            check_apk(self.apk(omit='download-android-x64.so'))

    def test_windows_version(self):
        spec = self.root / 'pubspec.yaml'
        spec.write_text('version: 1.2.3-beta.2+42\n', encoding='utf-8')
        self.assertEqual(windows_version(spec), ('1.2.3-beta.2', '1.2.3.42'))
        for invalid in ('1.2.3+65536', '1.2.3/invalid', 'unknown'):
            spec.write_text(f'version: {invalid}', encoding='utf-8')
            with self.assertRaises(ValueError):
                windows_version(spec)

    @patch('package_release.find_iscc', return_value='ISCC.exe')
    @patch('package_release.subprocess.run')
    def test_windows_installer(self, run, _compiler):
        version, numeric = windows_version(PROJECT / 'pubspec.yaml')
        bundle = self.root / '轻取 Release'
        for arch, allowed in [('x64', 'x64compatible'), ('arm64', 'arm64')]:
            name = f'轻取-{version}-windows-{arch}-setup'
            installer = self.root / f'{name}.exe'
            installer.write_bytes(b'MZ')
            self.assertEqual(package_windows(bundle, arch, self.root), installer)
            args = run.call_args.args[0]
            self.assertIn(f'/DSetupArch={allowed}', args)
            self.assertIn(f'/DBundle={bundle}', args)
            self.assertIn(f'/DFileVersion={numeric}', args)
            self.assertIn(f'/DSetupName={name}', args)
            self.assertTrue(args[-1].is_file())
            installer.write_bytes(b'bad')
            with self.assertRaises(ValueError):
                package_windows(bundle, arch, self.root)

    def test_desktop_bundles(self):
        for target in ['linux', 'windows']:
            windows = target == 'windows'
            for arch in ['arm64', 'x64']:
                with self.subTest(target=target, arch=arch):
                    root = self.root / target / arch
                    for name in ['data/icudtl.dat', 'data/flutter_assets/AssetManifest.bin',
                                 'download_app.exe' if windows else 'download_app',
                                 'data/app.so' if windows else 'lib/libapp.so',
                                 'flutter_windows.dll' if windows else 'lib/libflutter_linux_gtk.so']:
                        path = root / name
                        path.parent.mkdir(exist_ok=True, parents=True)
                        path.write_bytes(b'test')
                    with self.assertRaises(FileNotFoundError):
                        check_bundle(root, target, arch)
                    name = f"download-{target}-{arch}.{'dll' if windows else 'so'}"
                    engine = (root if windows else root / 'lib') / name
                    engine.write_bytes(elf('x64' if arch == 'arm64' else 'arm64'))
                    with self.assertRaises(ValueError):
                        check_bundle(root, target, arch)
                    with (PROJECT / target / 'runner' / name).open('rb') as source:
                        engine.write_bytes(source.read(4096))
                    self.assertEqual(check_bundle(root, target, arch), engine)

    @unittest.skipUnless(sys.platform == 'darwin', 'Requires macOS ditto')
    @patch('package_release.check_apple_bundle')
    def test_apple_archives(self, validate):
        for target, executable, prefix in [
            ('ios', 'Runner', 'Payload/Runner.app/'),
            ('macos', 'Contents/MacOS/download_app', 'download_app.app/'),
        ]:
            with self.subTest(target=target):
                app = self.root / ('Runner.app' if target == 'ios' else 'download_app.app')
                binary = app / executable
                binary.parent.mkdir(parents=True)
                binary.write_bytes(b'test')
                binary.chmod(0o755)
                if target == 'macos':
                    (app / 'link').symlink_to(executable)
                archive = package_apple(app, target, self.root)
                validate.assert_called_with(app, target)
                with zipfile.ZipFile(archive) as package:
                    info = package.getinfo(prefix + executable)
                    self.assertTrue((info.external_attr >> 16) & stat.S_IXUSR)
                    if target == 'macos':
                        link = package.getinfo(prefix + 'link')
                        self.assertTrue(stat.S_ISLNK(link.external_attr >> 16))
                        self.assertEqual(package.read(link), executable.encode())

    def test_apple_missing_bundle(self):
        for target in ('ios', 'macos'):
            with self.assertRaises(FileNotFoundError):
                package_apple(self.root / 'missing.app', target, self.root)
