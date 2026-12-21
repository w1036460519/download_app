#!/usr/bin/env python3
"""原生库同步脚本：将 Rust 引擎构建产物分发到 download_app 各平台宿主目录。

执行示例（download_app 目录下）：

  # 自动检测当前宿主平台并同步（macOS/Linux/Windows）
  python3 scripts/fetch_native_libs.py

  # 同步全平台
  python3 scripts/fetch_native_libs.py --platform all


用法模型（每次执行都会真实执行一次同步动作）：

- 默认（无参数）  Release 模式：从 GitHub Release 下载当前宿主平台的库并覆盖安装。
- --local [DIR]   调试模式：从本地引擎的 target/package 目录复制覆盖（默认取
                  ../download_engine/target/package，可指定其他目录）。无网络依赖，
                  引擎重编译后执行一次即完成同步。
- --platform P    选择目标平台（auto / all / macos / ios / android / linux / windows），默认 auto。

Token 解析链（闭源后需要）：--token > $ENGINE_TOKEN > $GITHUB_TOKEN > $GH_TOKEN > `gh auth token` > 匿名。
公开仓库匿名可用；闭源后配置仅授予 Rust 引擎仓库只读（Contents: Read）的
fine-grained PAT 即可，GitHub Actions 场景通过仓库 Secrets 注入环境变量。

退出码：0 成功；1 失败（源缺失、网络错误、产物不齐）。
"""

from __future__ import annotations

import argparse
import hashlib
import json
import mmap
import os
import re
import shutil
import ssl
import subprocess
import sys
import tarfile
import tempfile
import urllib.error
import urllib.request
from pathlib import Path

# 引擎仓库（可通过环境变量覆盖，便于 fork 开发）
ENGINE_REPO = os.environ.get("ENGINE_REPO") or "w1036460519/download_engine"

# 平台 → 安装目标列表
# asset : Release 资产名后缀（kernel-v{ver}-{asset}.tar.gz）
# lib   : 压缩包/target/package 内的库文件名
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


def resolve_token(explicit: str | None) -> str | None:
    """解析 GitHub token：参数 > 环境变量 > gh CLI 凭证 > 匿名。"""
    if explicit:
        return explicit
    for env_name in ("ENGINE_TOKEN", "GITHUB_TOKEN", "GH_TOKEN"):
        value = os.environ.get(env_name)
        if value:
            return value
    try:
        result = subprocess.run(
            ["gh", "auth", "token"],
            capture_output=True, text=True, timeout=10, check=False,
        )
        if result.returncode == 0 and result.stdout.strip():
            return result.stdout.strip()
    except (OSError, subprocess.TimeoutExpired):
        pass
    return None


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
            raise RuntimeError("GitHub 认证失败，请检查 ENGINE_TOKEN 是否有效") from e
        if e.code == 404:
            raise RuntimeError(
                "GitHub 返回 404，请检查仓库、版本或资产是否存在。"
                "私有依赖需要为 ENGINE_TOKEN 授予目标仓库的 Contents 读取权限"
            ) from e
        if e.code == 429 or (e.code == 403 and (
            e.headers.get("X-RateLimit-Remaining") == "0"
            or b"rate limit" in e.read().lower()
        )):
            if not token:
                raise RuntimeError("GitHub API 匿名限流，请配置 GITHUB_TOKEN 环境变量") from e
            delay = e.headers.get("Retry-After")
            retry = f"请在 {delay} 秒后重试" if delay and delay.isdigit() else "请稍后重试"
            raise RuntimeError(f"GitHub API 已认证请求被限流，{retry}") from e
        if e.code == 403:
            raise RuntimeError("GitHub 拒绝访问，请检查 ENGINE_TOKEN 的仓库读取权限") from e
        raise RuntimeError(f"GitHub API 请求失败，HTTP {e.code}") from e
    except urllib.error.URLError as e:
        raise RuntimeError(f"GitHub API 网络错误：{e.reason}") from e


def install_file(src: Path, dest: Path) -> None:
    """同步前快速排除旧版库，目标平台打包或启动测试再验证真实导出。"""
    if not src.stat().st_size:
        raise ValueError(f"下载引擎为空：{src.name}")
    with src.open("rb") as stream, mmap.mmap(stream.fileno(), 0, access=mmap.ACCESS_READ) as data:
        for name in (b"engine_start", b"engine_stop"):
            if data.find(name + b"\0") == -1:
                raise ValueError(f"{src.name} 缺少 {name.decode()}，请同步支持 HTTP 接口的引擎版本")
    dest.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=dest.parent) as staging:
        tmp = Path(staging) / dest.name
        shutil.copy2(src, tmp)
        tmp.replace(dest)


def sync_from_local(app_root: Path, dist_dir: Path, targets: list[dict[str, str]]) -> None:
    """--local 调试模式：从本地 target/package 逐个复制覆盖。"""
    for target in targets:
        src = dist_dir / target["lib"]
        if not src.is_file():
            log("ERROR", f"本地产物缺失：{src}（请先构建 Rust 引擎并准备 target/package 目录）")
            sys.exit(1)
        install_file(src, app_root / target["dest"])
        log("OK", f"已同步 {target['dest']}（本地 target/package）")


def find_engine_release(tag: str | None, token: str | None) -> dict:
    releases_url = f"https://api.github.com/repos/{ENGINE_REPO}/releases"
    if tag:
        if not re.fullmatch(r"kernel-v[0-9]+\.[0-9]+\.[0-9]+", tag):
            raise RuntimeError(f"需要 Kernel Release tag（kernel-v…），收到 {tag}")
        release = json.loads(gh_api(f"{releases_url}/tags/{tag}", token))
        if release.get("tag_name") != tag or release.get("draft") or release.get("prerelease"):
            raise RuntimeError(f"指定版本未正式发布 {tag}")
        return release

    # 同一个仓库还发布 libtorrent 等依赖，仓库的 latest 不一定属于下载引擎。
    page = 1
    while True:
        releases = json.loads(gh_api(f"{releases_url}?per_page=100&page={page}", token))
        for release in releases:
            if (re.fullmatch(r"kernel-v[0-9]+\.[0-9]+\.[0-9]+", release["tag_name"])
                    and not release["draft"] and not release["prerelease"]):
                return release
        if len(releases) < 100:
            raise RuntimeError("未找到已发布的 Kernel Release（kernel-v…）")
        page += 1


def sync_from_release(app_root: Path, release: dict, token: str | None,
                      targets: list[dict[str, str]]) -> None:
    """下载指定 Kernel Release 的资产并覆盖安装。"""
    assets = {a["name"]: a for a in release.get("assets", [])}
    tag = release["tag_name"]

    for target in targets:
        asset_name = f"{tag}-{target['asset']}.tar.gz"
        if asset_name not in assets:
            log("ERROR", f"Release {tag} 中未找到资产 {asset_name}")
            sys.exit(1)

        # 下载资产（优先走 API octet-stream 端点，闭源私有仓库同样可用）
        with tempfile.TemporaryDirectory() as tmp:
            archive = Path(tmp) / asset_name
            try:
                body = gh_api(assets[asset_name]["url"], token,
                              accept="application/octet-stream")
                digest = "sha256:" + hashlib.sha256(body).hexdigest()
                if digest != assets[asset_name].get("digest"):
                    raise RuntimeError(f"{asset_name} 缺少 SHA-256 或校验失败")
                archive.write_bytes(body)
                del body
                with tarfile.open(archive, "r:gz") as tar:
                    members = tar.getmembers()
                    if len(members) != 1 or not members[0].isfile() or members[0].name != target["lib"]:
                        raise RuntimeError(f"压缩包必须只包含 {target['lib']}")
                    member = members[0]
                    with tar.extractfile(member) as source, (Path(tmp) / target["lib"]).open("wb") as out:
                        shutil.copyfileobj(source, out)
            except (KeyError, RuntimeError, tarfile.TarError, OSError) as e:
                log("ERROR", f"下载/解压 {asset_name} 失败：{e}")
                sys.exit(1)
            src = Path(tmp) / target["lib"]
            if not src.is_file():
                log("ERROR", f"{asset_name} 内缺少 {target['lib']}")
                sys.exit(1)
            install_file(src, app_root / target["dest"])
            log("OK", f"已同步 {target['dest']}（{release.get('tag_name')}）")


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
    parser.add_argument("--local", nargs="?", const="", metavar="DIR",
                        help="调试模式：从本地引擎的 target/package 目录复制覆盖（默认取 "
                             "../download_engine/target/package，可指定其他目录）")
    parser.add_argument("--tag", default=os.environ.get("ENGINE_TAG"), help="钉住 Kernel Release tag（默认最新正式 Kernel Release）")
    parser.add_argument("--token", help="GitHub token（默认走环境变量 / gh CLI）")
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

    # 解析 token（Release 模式需要）
    token = None
    if args.local is None:
        token = resolve_token(args.token)
        if token is None:
            log("INFO", "未配置 token，按公开仓库匿名访问")
        else:
            log("INFO", "使用 Token 访问 GitHub API")
        log("INFO", "模式: release")
        try:
            release = find_engine_release(args.tag, token)
        except (RuntimeError, json.JSONDecodeError) as e:
            log("ERROR", str(e))
            sys.exit(1)
        log("INFO", f"Release: {release['tag_name']}")
    else:
        log("INFO", f"模式: local")

    if args.local is None:
        assets = {a["name"] for a in release.get("assets", [])}
        missing = [t["asset"] for platform in platforms for t in INSTALL_TARGETS[platform]
                   if (not args.arch or t["asset"] == f"{platform}-{args.arch}")
                   and f"{release['tag_name']}-{t['asset']}.tar.gz" not in assets]
        if missing:
            raise RuntimeError("所选版本缺少平台 " + ", ".join(missing))

    # 逐平台执行同步
    for platform in platforms:
        targets = INSTALL_TARGETS.get(platform)
        if targets is None:
            log("ERROR", f"平台 {platform} 的安装目标尚未配置")
            sys.exit(1)
        if args.arch:
            targets = [t for t in targets if t["asset"] == f"{platform}-{args.arch}"]
        log("INFO", f"平台: {platform}")

        if args.local is not None:
            local_dir = Path(args.local) if args.local else app_root.parent / "download_engine" / "target" / "package"
            sync_from_local(app_root, local_dir, targets)
        else:
            sync_from_release(app_root, release, token, targets)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, RuntimeError) as error:
        log("ERROR", str(error))
        sys.exit(1)
