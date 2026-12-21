import hashlib
import io
import json
import tarfile
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import fetch_native_libs as fetch


def archive(*names):
    buffer = io.BytesIO()
    with tarfile.open(fileobj=buffer, mode="w:gz") as tar:
        for name in names:
            member = tarfile.TarInfo(name)
            data = b"engine_start\0engine_stop\0"
            member.size = len(data)
            tar.addfile(member, io.BytesIO(data))
    return buffer.getvalue()


class EngineReleaseTest(unittest.TestCase):
    @patch.object(fetch, "gh_api")
    def test_only_stable_engine_releases_are_selected(self, api):
        def release(tag, draft=False, prerelease=False):
            return {"tag_name": tag, "draft": draft, "prerelease": prerelease}

        api.return_value = json.dumps([
            release("engine-v9.9.9"),
            release("torrent-v2.1.3"),
            release("wrapper-v0.1.1"),
            release("kernel-v0.2.0", draft=True),
            release("kernel-v0.1.3", prerelease=True),
            release("kernel-v0.1.2"),
        ]).encode()
        self.assertEqual(fetch.find_engine_release(None, None)["tag_name"], "kernel-v0.1.2")

    @patch.object(fetch, "gh_api")
    def test_pinned_tag_uses_engine_repo(self, api):
        with patch.object(fetch, "ENGINE_REPO", "example/download_engine"):
            api.return_value = b'{"tag_name":"kernel-v0.1.2"}'
            fetch.find_engine_release("kernel-v0.1.2", None)
            api.assert_called_once_with(
                "https://api.github.com/repos/example/download_engine/releases/tags/kernel-v0.1.2", None
            )
            with self.assertRaises(RuntimeError):
                fetch.find_engine_release("wrapper-v0.1.1", None)

    @patch.object(fetch, "log")
    @patch.object(fetch, "gh_api")
    def test_corrupt_asset_or_unsafe_archive_does_not_replace_library(self, api, _log):
        target = fetch.INSTALL_TARGETS["macos"][0]
        name = target["lib"]
        asset = {"name": "kernel-v0.1.0-macos-universal.tar.gz", "url": "https://example.invalid"}
        release = {"tag_name": "kernel-v0.1.0", "assets": [asset]}
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            dest = root / target["dest"]
            dest.parent.mkdir(parents=True)
            dest.write_bytes(b"previous")
            for body, valid in ((archive(name), False), (archive("../"+name), True),
                                (archive(name, "other"), True), (archive("wrong"), True)):
                api.return_value = body
                asset["digest"] = "sha256:" + hashlib.sha256(body if valid else b"altered").hexdigest()
                with self.assertRaises(SystemExit):
                    fetch.sync_from_release(root, release, None, [target])
                self.assertEqual(dest.read_bytes(), b"previous")
            api.return_value = archive(name)
            asset["digest"] = "sha256:" + hashlib.sha256(api.return_value).hexdigest()
            fetch.sync_from_release(root, release, None, [target])
            self.assertEqual(dest.read_bytes(), b"engine_start\0engine_stop\0")

    @patch.object(fetch, "log")
    def test_local_package_installs_all_nine_targets(self, _log):
        targets = [item for items in fetch.INSTALL_TARGETS.values() for item in items]
        self.assertEqual(len({item["dest"] for item in targets}), 9)
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            package = root / "target/package"
            package.mkdir(parents=True)
            for item in targets:
                self.assertTrue(item["lib"].startswith("download-kernel-"))
                (package / item["lib"]).write_bytes(b"engine_start\0engine_stop\0" + item["lib"].encode())
            fetch.sync_from_local(root, package, targets)
            for item in targets:
                self.assertEqual((root / item["dest"]).read_bytes(), (package / item["lib"]).read_bytes())
