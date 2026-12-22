"""Exercise the release checks without requiring a Flutter SDK."""
import os
import stat
import subprocess
import tarfile
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest.mock import patch

from fetch_native_libs import INSTALL_TARGETS, install_file
from package_release import (ANDROID, PROJECT, check_apk, check_apple_engine, check_bundle, package_apple,
                             package_universal, package_windows, windows_version)


def elf(arch):
    return b'\x7fELF\x02\x01' + bytes(12) + bytes([183 if arch == 'arm64' else 62, 0])


class PackageTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)

    def test_native_sync_rejects_incompatible_library_before_copy(self):
        lib = self.root / 'download.dll'
        destination = self.root / 'native' / lib.name
        for data in (b'', b'init\0destroy\0', b'engine_start\0', b'_engine_stop\0'):
            lib.write_bytes(data)
            with self.assertRaises(ValueError):
                install_file(lib, destination)
            self.assertFalse(destination.exists())
        lib.write_bytes(b'_engine_start\0_engine_stop\0')
        install_file(lib, destination)
        self.assertEqual(destination.read_bytes(), lib.read_bytes())

    def test_desktop_sync_uses_native_directory(self):
        for target in ('linux', 'windows'):
            entries = INSTALL_TARGETS[target]
            self.assertEqual({entry['asset'] for entry in entries}, {f'{target}-x64', f'{target}-arm64'})
            for entry in entries:
                self.assertEqual(entry['dest'], f"{target}/native/{entry['lib']}")

    def test_ios_linker_preserves_only_lifecycle_entries(self):
        flags = (PROJECT / 'ios/Flutter/native.xcconfig').read_text().split()
        self.assertEqual({flag for flag in flags if flag.startswith('-Wl,-u,_')},
                         {'-Wl,-u,_engine_start', '-Wl,-u,_engine_stop'})

    @patch('package_release.subprocess.check_output')
    def test_apple_exports_required_on_each_arch(self, nm):
        nm.return_value = '_engine_start\n_engine_stop\n'
        check_apple_engine('Runner', ['arm64'])
        nm.side_effect = [nm.return_value, '_engine_start\n']
        with self.assertRaisesRegex(ValueError, 'x86_64.*_engine_stop'):
            check_apple_engine('engine.dylib', ['arm64', 'x86_64'])

    def apk(self, omit=None):
        path = self.root / 'app.apk'
        with zipfile.ZipFile(path, 'w') as apk:
            for abi, arch in ANDROID.items():
                for lib in ['libapp.so', 'libflutter.so', 'libdownload_kernel.so']:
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
            check_apk(self.apk(omit='libdownload_kernel.so'))

    def test_reject_legacy_engines(self):
        for name in ('download-android-arm64.so', 'download-kernel-android-arm64.so'):
            apk = self.apk()
            with zipfile.ZipFile(apk, 'a') as package:
                package.writestr(f'lib/arm64-v8a/{name}', elf('arm64'))
            with self.assertRaisesRegex(ValueError, '旧版下载库'):
                check_apk(apk)

        for target, ext in [('windows', 'dll'), ('linux', 'so')]:
            root = self.make_bundle(target, 'x64')
            engine = check_bundle(root, target, 'x64')
            (engine.parent / f'download-{target}-x64.{ext}').write_bytes(b'old')
            with self.assertRaisesRegex(ValueError, '旧版下载库'):
                check_bundle(root, target, 'x64')

        for target, name in [('macos', 'download-macos-universal.dylib'), ('ios', 'download-ios-arm64.a')]:
            app = self.root / f'{target}.app'
            app.mkdir()
            (app / name).write_bytes(b'old')
            with self.assertRaisesRegex(ValueError, '旧版下载库'):
                package_apple(app, target, self.root)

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

    def make_bundle(self, target, arch):
        root = self.root / target / arch
        windows = target == 'windows'
        name = f"download-kernel-{target}-{arch}.{'dll' if windows else 'so'}"
        header = elf(arch)
        if windows:
            machine = {'arm64': 0xAA64, 'x64': 0x8664}[arch]
            header = b'MZ' + bytes(58) + (64).to_bytes(4, 'little') + b'PE\0\0' + machine.to_bytes(2, 'little')
        for filename in ('data/icudtl.dat', 'data/flutter_assets/AssetManifest.bin',
                         'download_app.exe' if windows else 'download_app',
                         'flutter_windows.dll' if windows else 'lib/libflutter_linux_gtk.so',
                         'data/app.so' if windows else 'lib/libapp.so',
                         name if windows else f'lib/{name}'):
            path = root / filename
            path.parent.mkdir(exist_ok=True, parents=True)
            path.write_bytes(elf(arch) if filename.endswith(".so") and filename.startswith("data/") else header)
            if filename == 'download_app':
                path.chmod(0o755)
        return root

    def test_desktop_bundles(self):
        for target in ('linux', 'windows'):
            for arch in ('arm64', 'x64'):
                with self.subTest(target=target, arch=arch):
                    root = self.make_bundle(target, arch)
                    engine = check_bundle(root, target, arch)
                    engine.write_bytes(elf('x64' if arch == 'arm64' else 'arm64'))
                    with self.assertRaises(ValueError):
                        check_bundle(root, target, arch)
                    engine.unlink()
                    with self.assertRaises(FileNotFoundError):
                        check_bundle(root, target, arch)

    @patch('package_release.find_iscc', return_value='ISCC.exe')
    @patch('package_release.subprocess.run')
    def test_windows_universal(self, run, _compiler):
        x64 = self.make_bundle('windows', 'x64')
        arm = self.make_bundle('windows', 'arm64')
        version, _ = windows_version(PROJECT / 'pubspec.yaml')
        output = self.root / f'轻取-{version}-windows-setup.exe'
        output.write_bytes(b'MZ')
        with patch('package_release.desktop_bundle', side_effect=lambda t, a: self.root / t / a):
            self.assertEqual(package_universal('windows', self.root), output)
            args = run.call_args.args[0]
            self.assertIn(f'/DBundle={x64}', args)
            self.assertIn(f'/DArmBundle={arm}', args)
            self.assertIn('/DSetupArch=x64compatible or arm64', args)
            (arm / 'download_app.exe').write_bytes((x64 / 'download_app.exe').read_bytes())
            with self.assertRaises(ValueError):
                package_universal('windows', self.root)
            run.assert_called_once()

    @unittest.skipIf(os.name == 'nt', 'Linux shell launcher')
    def test_linux_universal(self):
        self.make_bundle('linux', 'arm64')
        with patch('package_release.desktop_bundle', side_effect=lambda t, a: self.root / t / a):
            with self.assertRaises(FileNotFoundError):
                package_universal('linux', self.root)
            self.make_bundle('linux', 'x64')
            package = package_universal('linux', self.root)
        folder = self.root / '安装 目录'
        with tarfile.open(package) as tar:
            tar.extractall(folder, filter='data')
        root = folder / 'bundle'
        for arch in ('arm64', 'x64'):
            check_bundle(root / arch, 'linux', arch)
            binary = root / arch / 'download_app'
            self.assertTrue(os.access(binary, os.X_OK))
            binary.write_text(f'#!/bin/sh\necho {arch} "$#" "$1"\n')
        uname = self.root / 'uname'
        uname.write_text('#!/bin/sh\necho "$TEST_MACHINE"\n')
        uname.chmod(0o755)
        env = {**os.environ, 'PATH': f"{self.root}:{os.environ['PATH']}"}
        for cpu, arch in [('x86_64', 'x64'), ('aarch64', 'arm64'), ('arm64', 'arm64'), ('i686', None)]:
            result = subprocess.run([root / 'download_app', 'a b'], env={**env, 'TEST_MACHINE': cpu},
                                    capture_output=True, text=True)
            if arch:
                self.assertEqual(result.stdout.strip(), f'{arch} 1 a b', result.stderr)
            else:
                self.assertNotEqual(result.returncode, 0)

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
