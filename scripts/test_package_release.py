"""Exercise the release checks without requiring a Flutter SDK."""
import tempfile
import unittest
import zipfile
from pathlib import Path

from package_release import ANDROID, PROJECT, check_apk, check_bundle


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
