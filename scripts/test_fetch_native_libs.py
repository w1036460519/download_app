import hashlib
import io
import json
import tarfile
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import fetch_native_libs as fetch


def archive(*names, data=b"engine_start\0engine_get_port\0engine_stop\0"):
    buffer = io.BytesIO()
    with tarfile.open(fileobj=buffer, mode="w:gz") as tar:
        for name in names:
            member = tarfile.TarInfo(name)
            member.size = len(data)
            tar.addfile(member, io.BytesIO(data))
    return buffer.getvalue()


class EngineReleaseTest(unittest.TestCase):
    @patch.object(fetch, "gh_api")
    def test_default_version_only_accepts_the_pinned_release(self, api):
        version = (Path(fetch.__file__).resolve().parents[1] / ".engine-version").read_text().strip()
        tag = f"kernel-v{version}"
        api.return_value = json.dumps({"tag_name": tag}).encode()
        self.assertEqual(fetch.find_engine_release(None, None)["tag_name"], tag)
        api.assert_called_once_with(f"https://api.github.com/repos/{fetch.ENGINE_REPO}/releases/tags/{tag}", None)
        for overrides in [{"draft": True}, {"prerelease": True}, {"tag_name": "kernel-v999.0.0"}]:
            api.return_value = json.dumps({"tag_name": tag, **overrides}).encode()
            with self.assertRaises(RuntimeError):
                fetch.find_engine_release(None, None)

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
            self.assertEqual(dest.read_bytes(), b"engine_start\0engine_get_port\0engine_stop\0")


class BatchInstallTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.app = Path(temp.name).resolve() / "app"
        self.targets = [t for items in fetch.INSTALL_TARGETS.values() for t in items]
        self.data = {t["lib"]: b"engine_start\0engine_get_port\0engine_stop\0" + t["lib"].encode() for t in self.targets}
        self.log = self.enterContext(patch.object(fetch, "log"))

    def previous(self, target):
        dest = self.app / target["dest"]
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(b"previous")
        return dest

    def run_debug(self, *args):
        bodies = {name: archive(name, data=data) for name, data in self.data.items()}
        items = [dict(name=name + ".tar.gz", archive_download_url=name,
                      digest="sha256:" + hashlib.sha256(body).hexdigest())
                 for name, body in bodies.items()]
        with (patch.object(fetch, "__file__", str(self.app / "scripts/fetch_native_libs.py")),
              patch.object(fetch.sys, "argv", ["sync", "--debug", *args]),
              patch.object(fetch, "find_debug_build", return_value=("debug", items)),
              patch.object(fetch, "gh_api", side_effect=lambda url, token: bodies[url])):
            fetch.main()

    def test_debug_installs_all_nine_targets(self):
        self.assertEqual(len({item["dest"] for item in self.targets}), 9)
        self.run_debug("--platform", "all")
        for item in self.targets:
            self.assertEqual((self.app / item["dest"]).read_bytes(), self.data[item["lib"]])

    def assert_failed_cleanly(self):
        self.assertFalse(any(call.args[0] == "OK" for call in self.log.call_args_list))
        self.assertEqual(list(self.app.rglob(".kernel-sync-*")), [])

    def test_debug_all_preserves_previous_platforms_when_last_library_is_missing_or_invalid(self):
        dest = self.previous(self.targets[0])
        last = self.targets[-1]["lib"]
        del self.data[last]
        with self.assertRaisesRegex(RuntimeError, "缺少附件"):
            self.run_debug("--platform", "all")
        self.data[last] = b"engine_start\0"
        with self.assertRaisesRegex(ValueError, "engine_stop"):
            self.run_debug("--platform", "all")
        self.assertEqual(dest.read_bytes(), b"previous")
        for target in self.targets[1:]:
            self.assertFalse((self.app / target["dest"]).exists())
        self.assert_failed_cleanly()

    def test_debug_arch_only_updates_selected_target(self):
        x64, arm = fetch.INSTALL_TARGETS["windows"]
        dest = self.previous(x64)
        del self.data[x64["lib"]]
        self.run_debug("--platform", "windows", "--arch", "arm64")
        self.assertEqual(dest.read_bytes(), b"previous")
        self.assertEqual((self.app / arm["dest"]).read_bytes(), self.data[arm["lib"]])

    @patch.object(fetch, "gh_api")
    def test_bad_digest_on_second_arch_never_replaces_first(self, api):
        targets = fetch.INSTALL_TARGETS["android"]
        first, second = map(self.previous, targets)
        tag = "kernel-v0.1.1"
        assets = []
        bodies = {}
        for target in targets:
            url = "https://example.invalid/" + target["asset"]
            bodies[url] = archive(target["lib"])
            assets.append({"url": url, "name": f"{tag}-{target['asset']}.tar.gz",
                           "digest": "sha256:" + hashlib.sha256(bodies[url]).hexdigest()})

        def download(url, token, accept):
            self.assertEqual(first.read_bytes(), b"previous")
            return bodies[url]

        api.side_effect = download
        release = {"tag_name": tag, "assets": assets}
        bodies[assets[1]["url"]] = b"changed"
        with self.assertRaises(SystemExit):
            fetch.sync_from_release(self.app, release, None, targets)
        self.assertEqual(api.call_count, 2)
        self.assertEqual(first.read_bytes(), b"previous")
        self.assertEqual(second.read_bytes(), b"previous")
        self.assert_failed_cleanly()

    def test_replace_failure_restores_previous_and_removes_new_files(self):
        a, b, c = self.targets[:3]
        first = self.previous(a)
        second = self.app / b["dest"]
        third = self.previous(c)
        replace = Path.replace

        def fail_last(src, dest):
            if dest == third:
                self.assertEqual(first.read_bytes(), self.data[a["lib"]])
                self.assertTrue(second.is_file())
                raise PermissionError("busy")
            return replace(src, dest)

        with patch.object(Path, "replace", fail_last), self.assertRaises(PermissionError):
            self.run_debug("--platform", "all")
        self.assertEqual(first.read_bytes(), b"previous")
        self.assertFalse(second.exists())
        self.assertEqual(third.read_bytes(), b"previous")
        self.assert_failed_cleanly()

    def test_rollback_failure_reports_and_retains_backup(self):
        targets = fetch.INSTALL_TARGETS["ios"]
        first, second = map(self.previous, targets)
        replace = Path.replace

        def fail_rollback(src, dest):
            if dest == second or src.name == "old":
                raise PermissionError("busy")
            return replace(src, dest)

        with patch.object(Path, "replace", fail_rollback), self.assertRaises(RuntimeError) as caught:
            self.run_debug("--platform", "ios")
        backup, = first.parent.glob(".kernel-sync-*/old")
        self.assertEqual(backup.read_bytes(), b"previous")
        self.assertIn(str(backup.parent), str(caught.exception))
        self.assertIn(str(first), str(caught.exception))
        self.assertEqual(second.read_bytes(), b"previous")


class DebugBuildTest(unittest.TestCase):
    @patch.object(fetch, "gh_api")
    def test_debug_uses_one_complete_run_and_checks_downloads(self, api):
        targets = fetch.INSTALL_TARGETS["android"]
        bodies = [archive(t["lib"]) for t in targets]
        assets = [dict(id=i, name=t["lib"] + ".tar.gz", expired=False,
                       digest="sha256:" + hashlib.sha256(bodies[i]).hexdigest())
                  for i, t in enumerate(targets)]
        runs = [dict(id=i, display_title="Kernel " + title, head_sha="abcdef")
                for i, title in enumerate(("release / all", "debug / ios", "debug / android",
                                           "debug / android", "debug / all"))]
        api.side_effect = [json.dumps({"workflow_runs": runs}),
                           json.dumps({"artifacts": assets[:1]}),
                           json.dumps({"artifacts": [dict(assets[0], expired=True), assets[1]]}),
                           json.dumps({"artifacts": assets}), *bodies]
        label, items = fetch.find_debug_build(targets, "token")
        self.assertIn("abcdef", label)
        self.assertIn("branch=main", api.call_args_list[0].args[0])
        self.assertIn("status=success", api.call_args_list[0].args[0])
        self.assertIn("/runs/4/artifacts", api.call_args.args[0])
        with tempfile.TemporaryDirectory() as tmp:
            fetch.sync_assets(Path(tmp), label, items, "token", targets)
            for t in targets:
                self.assertIn(b"engine_start", (Path(tmp) / t["dest"]).read_bytes())
        self.assertTrue(api.call_args.args[0].endswith("/artifacts/1/zip"))
        self.assertNotIn("accept", api.call_args.kwargs)

    @patch.object(fetch, "gh_api")
    def test_debug_no_release_fallback_or_cross_platform_mix(self, api):
        targets = [t for group in fetch.INSTALL_TARGETS.values() for t in group]
        with self.assertRaisesRegex(RuntimeError, "COMMAND"):
            fetch.find_debug_build(targets, None)
        api.assert_not_called()
        api.return_value = json.dumps({"workflow_runs": [
            {"display_title": "Kernel debug / ios"}, {"display_title": "Kernel release / all"}]})
        with self.assertRaisesRegex(RuntimeError, "没有可用"):
            fetch.find_debug_build(targets, "token")
        api.assert_called_once()
