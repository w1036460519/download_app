#!/usr/bin/env python3
"""原生库同步脚本：将 Rust 引擎构建产物分发到 download_app 各平台宿主目录。

执行示例（download_app 目录下）：

  # 自动检测当前宿主平台并同步（macOS/Linux/Windows）
  python3 scripts/fetch_native_libs.py

  # 同步全平台  正式版
  python3 scripts/fetch_native_libs.py --platform all

  # 同步全平台  调试版
  python3 scripts/fetch_native_libs.py --platform all --debug

  # macOS
  python3 scripts/fetch_native_libs.py --platform macos --debug

  # iOS
  python3 scripts/fetch_native_libs.py --platform ios --debug

  # Android
  python3 scripts/fetch_native_libs.py --platform android --debug

  # Windows
  python3 scripts/fetch_native_libs.py --platform windows --debug

  # Linux
  python3 scripts/fetch_native_libs.py --platform linux --debug


用法模型（每次执行都会真实执行一次同步动作）：

- 默认（无参数）  Release 模式：从 GitHub Release 下载当前宿主平台的库并覆盖安装。
- --debug         下载 main 最近一次覆盖全部所选目标的成功调试构建，需要 COMMAND 的 Actions 读取权限。
- --platform P    选择目标平台（auto / all / macos / ios / android / linux / windows），默认 auto。

远程下载只从环境变量 COMMAND 读取 GitHub 令牌。
公开仓库匿名可用；闭源后配置仅授予 Rust 引擎仓库只读（Contents: Read）的
fine-grained PAT 即可，GitHub Actions 场景通过仓库 Secrets 注入环境变量。

退出码：0 成功；1 失败（源缺失、网络错误、产物不齐）。
"""

from __future__ import annotations

import argparse
import hashlib
import io
import json
import mmap
import os
import re
import shutil
import ssl
import sys
import tarfile
import tempfile
import urllib.error
import urllib.request
from collections.abc import Callable, Iterator
from contextlib import ExitStack, contextmanager
from pathlib import Path

# 引擎仓库（可通过环境变量覆盖，便于 fork 开发）
ENGINE_REPO = os.environ.get("ENGINE_REPO") or "w1036460519/download_engine"

# 平台 → 安装目标列表
# asset : Release 资产名后缀（kernel-v{ver}-{asset}.tar.gz）
# lib   : 压缩包 内的库文件名
# dest  : 相对 app 根目录的安装路径
INSTALL_TARGETS: dict[str, list[dict[str, str]]] = {
    "macos": [
        {
            "asset": "macos-universal",
            "lib": "download-kernel-macos-universal.dylib",
            "dest": "macos/Runner/download-kernel-macos-universal.dylib",
        },
    ],
    "ios": [
        {
            "asset": "ios-arm64",
            "lib": "download-kernel-ios-arm64.a",
            "dest": "ios/native/download-kernel-ios-arm64.a",
        },
        {
            "asset": "ios-simulator-universal",
            "lib": "download-kernel-ios-simulator-universal.a",
            "dest": "ios/native/download-kernel-ios-simulator-universal.a",
        },
    ],
    "android": [
        {
            "asset": "android-arm64",
            "lib": "download-kernel-android-arm64.so",
            "dest": "android/app/src/main/jniLibs/arm64-v8a/libdownload_kernel.so",
        },
        {
            "asset": "android-x64",
            "lib": "download-kernel-android-x64.so",
            "dest": "android/app/src/main/jniLibs/x86_64/libdownload_kernel.so",
        },
    ],
    "linux": [
        {
            "asset": "linux-x64",
            "lib": "download-kernel-linux-x64.so",
            "dest": "linux/native/download-kernel-linux-x64.so",
        },
        {
            "asset": "linux-arm64",
            "lib": "download-kernel-linux-arm64.so",
            "dest": "linux/native/download-kernel-linux-arm64.so",
        },
    ],
    "windows": [
        {
            "asset": "windows-x64",
            "lib": "download-kernel-windows-x64.dll",
            "dest": "windows/native/download-kernel-windows-x64.dll",
        },
        {
            "asset": "windows-arm64",
            "lib": "download-kernel-windows-arm64.dll",
            "dest": "windows/native/download-kernel-windows-arm64.dll",
        },
    ],
}


def log(level: str, message: str) -> None:
    """统一日志格式：英文大写标签 + 中文内容。"""
    print(f"[{level}] {message}")


def ssl_context() -> ssl.SSLContext:
    """构建 CA 校验上下文：certifi 优先，回退 macOS 系统证书包。

    python.org 发行版解释器未注册系统证书，直接 urlopen 会报
    CERTIFICATE_VERIFY_FAILED；此处显式加载证书包，绝不关闭校验。
    """
    candidates: list[str] = []
    try:
        import certifi
        candidates.append(certifi.where())
    except ImportError:
        pass
    if sys.platform == "darwin" and Path("/etc/ssl/cert.pem").is_file():
        candidates.append("/etc/ssl/cert.pem")
    for cafile in candidates:
        try:
            return ssl.create_default_context(cafile=cafile)
        except OSError:
            continue
    return ssl.create_default_context()


def gh_api(url: str, token: str | None, accept: str = "application/vnd.github+json") -> bytes:
    """请求 GitHub API，返回原始响应体。404 时给出闭源场景的明确提示。"""
    request = urllib.request.Request(url, headers={
        "User-Agent": "download-app-native-libs-sync",
        "Accept": accept,
    })
    if token:
        request.add_unredirected_header("Authorization", f"Bearer {token}")
    try:
        with urllib.request.urlopen(request, timeout=60, context=ssl_context()) as response:
            return response.read()
    except urllib.error.HTTPError as e:
        if e.code == 401:
            raise RuntimeError("GitHub 认证失败，请检查 COMMAND 是否有效") from e
        if e.code in (403, 404) and "/actions/" in url and e.headers.get("X-RateLimit-Remaining") != "0":
            raise RuntimeError(f"Actions 返回 {e.code}，请检查构建产物是否存在及 COMMAND 的 Actions 读取权限") from e
        if e.code == 404:
            raise RuntimeError(
                "GitHub 返回 404，请检查仓库、版本或资产是否存在。"
                "私有依赖需要为 COMMAND 授予目标仓库的 Contents 读取权限"
            ) from e
        if e.code == 429 or (e.code == 403 and (
            e.headers.get("X-RateLimit-Remaining") == "0"
            or b"rate limit" in e.read().lower()
        )):
            if not token:
                raise RuntimeError("GitHub API 匿名限流，请配置 COMMAND 环境变量") from e
            delay = e.headers.get("Retry-After")
            retry = f"请在 {delay} 秒后重试" if delay and delay.isdigit() else "请稍后重试"
            raise RuntimeError(f"GitHub API 已认证请求被限流，{retry}") from e
        if e.code == 403:
            raise RuntimeError("GitHub 拒绝访问，请检查 COMMAND 的仓库读取权限") from e
        raise RuntimeError(f"GitHub API 请求失败，HTTP {e.code}") from e
    except urllib.error.URLError as e:
        raise RuntimeError(f"GitHub API 网络错误：{e.reason}") from e


def _validate_library(src: Path, name: str) -> None:
    """检查暂存文件，目标平台打包或启动测试再验证真实导出。"""
    if not src.stat().st_size:
        raise ValueError(f"下载引擎为空：{name}")
    with src.open("rb") as stream, mmap.mmap(stream.fileno(), 0, access=mmap.ACCESS_READ) as data:
        for symbol in (b"engine_start", b"engine_stop", b"engine_get_port"):
            if data.find(symbol + b"\0") == -1:
                raise ValueError(f"{name} 缺少 {symbol.decode()}，请同步支持 HTTP 接口的引擎版本")


@contextmanager
def _stage_install() -> Iterator[Callable[[Path], Path]]:
    """所有目标都准备就绪后逐个替换。任一替换失败时恢复本次已替换的目标。"""
    pending: list[tuple[Path, Path]] = []
    failed: dict[Path, str] = {}

    def discard(work: Path) -> None:
        # 只有回滚失败的目标需要保留对应的原库，其他临时文件照常回收。
        if work not in failed:
            shutil.rmtree(work)

    with ExitStack() as cleanup:
        def stage(dest: Path) -> Path:
            # 与目标处于同一文件系统，替换和回滚均可直接重命名。
            dest.parent.mkdir(parents=True, exist_ok=True)
            work = Path(tempfile.mkdtemp(dir=dest.parent, prefix=".kernel-sync-"))
            cleanup.callback(discard, work)
            pending.append((work, dest))
            return work / "new"

        yield stage
        for work, dest in pending:
            _validate_library(work / "new", str(dest))
            if os.path.lexists(dest):
                shutil.copy2(dest, work / "old", follow_symlinks=False)

        try:
            for work, dest in pending:
                (work / "new").replace(dest)
        except BaseException as error:
            for work, dest in reversed(pending):
                # 成功替换后暂存文件才消失，未开始或替换失败的路径保持原样。
                if (work / "new").exists():
                    continue
                try:
                    if os.path.lexists(work / "old"):
                        (work / "old").replace(dest)
                    else:
                        dest.unlink(missing_ok=True)
                except OSError as restore:
                    failed[work] = f"{dest}（暂存目录 {work}，{restore}）"
            if failed:
                raise RuntimeError("同步失败，未能恢复 " + "、".join(failed.values())) from error
            raise


def find_engine_release(tag: str | None, token: str | None) -> dict:
    """本地和 CI 默认使用同一版本。缺失时直接报错，避免误装接口不兼容的库。"""
    if not tag:
        version = (Path(__file__).resolve().parents[1] / ".engine-version").read_text(encoding="utf-8").strip()
        tag = f"kernel-v{version}"
    if not re.fullmatch(r"kernel-v[0-9]+\.[0-9]+\.[0-9]+", tag):
        raise RuntimeError(f"无效的 Kernel Release tag：{tag}")
    log("INFO", f"请求引擎版本 {tag}")
    url = f"https://api.github.com/repos/{ENGINE_REPO}/releases/tags/{tag}"
    release = json.loads(gh_api(url, token))
    if release.get("tag_name") != tag or release.get("draft") or release.get("prerelease"):
        raise RuntimeError(f"指定版本未正式发布 {tag}")
    return release


def find_debug_build(targets: list[dict[str, str]], token: str | None) -> tuple[str, list[dict]]:
    """只选同一次成功的手动调试构建，禁止跨提交拼装各平台的库。"""
    if not token:
        raise RuntimeError("拉取调试版需要配置 COMMAND，并授予引擎仓库 Actions 读取权限")
    base = f"https://api.github.com/repos/{ENGINE_REPO}/actions"
    names = {t["lib"] + ".tar.gz" for t in targets}
    titles = {"Kernel debug / all"}
    platforms = {t["asset"].split("-", 1)[0] for t in targets}
    if len(platforms) == 1:
        titles.add("Kernel debug / " + next(iter(platforms)))
    # GitHub 按筛选条件最多返回 1000 次运行。
    for page in range(1, 11):
        url = (f"{base}/workflows/build.yml/runs?branch=main&event=workflow_dispatch"
               f"&status=success&per_page=100&page={page}")
        runs = json.loads(gh_api(url, token))["workflow_runs"]
        for run in runs:
            if run["display_title"] not in titles:
                continue
            run_id = run["id"]
            items = json.loads(gh_api(f"{base}/runs/{run_id}/artifacts?per_page=100", token))["artifacts"]
            assets = {a["name"]: a for a in items if not a["expired"] and a["name"] in names}
            if assets.keys() != names:
                log("INFO", f"跳过调试构建 {run_id}，产物过期或缺少 " + ", ".join(sorted(names - assets.keys())))
                continue
            label = f"调试构建 {run_id}，提交 {run['head_sha'][:12]}"
            log("INFO", label)
            # archive: false 直接上传 tar.gz，REST 下载端点仍以 /zip 结尾。
            return label, [dict(a, archive_download_url=f"{base}/artifacts/{a['id']}/zip") for a in assets.values()]
        if len(runs) < 100:
            break
    raise RuntimeError("没有可用的调试版，请在 main 运行 Build Download Kernel，选择对应平台或 all，取消勾选发布")


def _download_asset(asset: dict, token: str | None, library: str, staged: Path) -> None:
    """单次只保留一个压缩包，校验摘要和唯一成员后写到暂存目录。"""
    # Actions 的 /zip 用 GitHub API 默认请求头；Release 需要显式请求二进制内容。
    if "archive_download_url" in asset:
        body = gh_api(asset["archive_download_url"], token)
    else:
        body = gh_api(asset["url"], token, accept="application/octet-stream")
    if "sha256:" + hashlib.sha256(body).hexdigest() != asset.get("digest"):
        raise RuntimeError(f"{asset['name']} 缺少 SHA-256 或校验失败")
    with tarfile.open(fileobj=io.BytesIO(body), mode="r:gz") as tar:
        members = tar.getmembers()
        if len(members) != 1 or not members[0].isfile() or members[0].name != library:
            raise RuntimeError(f"压缩包必须只包含 {library}")
        with tar.extractfile(members[0]) as source, staged.open("wb") as out:
            shutil.copyfileobj(source, out)


def sync_from_release(app_root: Path, release: dict, token: str | None,
                      targets: list[dict[str, str]]) -> None:
    """下载指定 Kernel Release 的全部选中资产，校验通过后统一安装。"""
    tag = release["tag_name"]
    sync_assets(app_root, tag, release.get("assets", []), token, targets, release_tag=tag)


def sync_assets(app_root: Path, label: str, items: list[dict], token: str | None,
                targets: list[dict[str, str]], *, release_tag: str | None = None) -> None:
    """两种来源仅附件命名不同，复用校验、暂存及整批回滚。"""
    assets = {a["name"]: a for a in items}
    names = [f"{release_tag}-{t['asset']}.tar.gz" if release_tag else t["lib"] + ".tar.gz"
             for t in targets]
    missing = [name for name in names if name not in assets]
    if missing:
        raise RuntimeError("所选版本缺少附件 " + ", ".join(missing))

    with _stage_install() as stage:
        for target, asset_name in zip(targets, names):
            try:
                _download_asset(assets[asset_name], token, target["lib"], stage(app_root / target["dest"]))
            except (KeyError, RuntimeError, tarfile.TarError, OSError, EOFError) as e:
                log("ERROR", f"下载/解压 {asset_name} 失败：{e}")
                sys.exit(1)
    for target in targets:
        log("OK", f"已同步 {target['dest']}（{label}）")


def detect_platform() -> str:
    """按宿主系统推导目标平台。"""
    mapping = {"darwin": "macos", "linux": "linux", "win32": "windows"}
    platform = mapping.get(sys.platform)
    if platform not in INSTALL_TARGETS:
        log("ERROR", f"宿主系统 {sys.platform} 暂无安装目标，请用 --platform 显式指定")
        sys.exit(1)
    return platform


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.split("\n", 1)[0],
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--platform", default="auto",
                        choices=["auto", "all", *INSTALL_TARGETS.keys()],
                        help="目标平台（auto=当前宿主，all=全部已配置平台）")
    parser.add_argument("--arch", choices=("x64", "arm64"), help="选择桌面库架构或仅同步 iOS 真机 arm64")
    source = parser.add_mutually_exclusive_group()
    source.add_argument("--debug", action="store_true", help="从 main 最近成功且产物齐全的调试构建同步")
    source.add_argument("--tag", default=os.environ.get("ENGINE_TAG"), help="指定 Kernel Release tag（默认读取 .engine-version）")
    args = parser.parse_args()

    app_root = Path(__file__).resolve().parent.parent

    # 推导要同步的平台列表
    if args.platform == "all":
        platforms = list(INSTALL_TARGETS.keys())
    elif args.platform == "auto":
        platforms = [detect_platform()]
    else:
        platforms = [args.platform]

    if args.arch and not (platforms in (["windows"], ["linux"]) or
                          (platforms == ["ios"] and args.arch == "arm64")):
        parser.error("--arch 仅用于 Windows、Linux 或 iOS 真机 arm64")

    # --platform all 也只提交一批，避免后续平台失败时只更新前几个平台。
    targets = [t for platform in platforms for t in INSTALL_TARGETS[platform]
               if not args.arch or t["asset"] == f"{platform}-{args.arch}"]
    log("INFO", "平台: " + ", ".join(platforms))
    token = os.environ.get("COMMAND") or None
    if args.debug:
        label, items = find_debug_build(targets, token)
        sync_assets(app_root, label, items, token, targets)
        return
    if token is None:
        log("INFO", "未配置 COMMAND，按公开仓库匿名访问")
    else:
        log("INFO", "使用 COMMAND 访问 GitHub API")
    log("INFO", "模式: release")
    try:
        release = find_engine_release(args.tag, token)
    except (RuntimeError, json.JSONDecodeError) as e:
        log("ERROR", str(e))
        sys.exit(1)
    log("INFO", f"Release: {release['tag_name']}")
    sync_from_release(app_root, release, token, targets)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, RuntimeError) as error:
        log("ERROR", str(error))
        sys.exit(1)
