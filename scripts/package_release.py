#!/usr/bin/env python3
"""构建并校验轻取发布包。示例：python3 scripts/package_release.py linux"""

import argparse
import os
import platform
import plistlib
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import zipfile
from pathlib import Path

PROJECT = Path(__file__).resolve().parents[1]
OUTPUT = PROJECT / "build" / "distribution"
ANDROID = {"arm64-v8a": "arm64", "x86_64": "x64"}


def reject_legacy_engines(paths):
    # 增量构建可能保留旧文件，即使新引擎校验通过也不能一起发布。
    for path in paths:
        name = Path(path).name.lower()
        if name.startswith(('download-android-', 'download-kernel-android-', 'download-ios-',
                            'download-macos-', 'download-windows-', 'download-linux-')) and name.endswith(
                ('.so', '.a', '.dylib', '.dll')):
            raise ValueError(f"发布包混入旧版下载库：{path}")


def check_binary(stream, arch, windows=False):
    header = stream.read(4096)
    if windows:
        offset = int.from_bytes(header[60:64], "little")
        machine = {"arm64": 0xAA64, "x64": 0x8664}[arch]
        if (header[:2] == b"MZ" and header[offset:offset + 4] == b"PE\0\0"
                and int.from_bytes(header[offset + 4:offset + 6], "little") == machine):
            return
    elif (header[:6] == b"\x7fELF\x02\x01"
          and int.from_bytes(header[18:20], "little") == {"arm64": 183, "x64": 62}[arch]):
        return
    raise ValueError(f"原生库格式或架构不正确，预期 {arch}：{stream.name}")


def check_apk(apk, debug=False):
    with zipfile.ZipFile(apk) as package:
        reject_legacy_engines(package.namelist())
        abis = {p.split('/')[1] for p in package.namelist() if p.startswith('lib/') and p.endswith('.so')}
        if abis != set(ANDROID):
            raise ValueError(f"APK 架构不匹配：{sorted(abis)}，预期 {sorted(ANDROID)}")
        for abi, arch in ANDROID.items():
            files = ['libflutter.so', 'libdownload_kernel.so']
            if not debug:
                files.append('libapp.so')
            for lib in files:
                with package.open(f'lib/{abi}/{lib}') as stream:
                    check_binary(stream, arch)
        corrupt = package.testzip()
        if corrupt:
            raise ValueError(f"APK 文件损坏：{corrupt}")


def check_bundle(bundle, target, arch):
    reject_legacy_engines(bundle.rglob('*'))
    windows = target == "windows"
    libdir = bundle if windows else bundle / "lib"
    engine = libdir / f"download-kernel-{target}-{arch}.{'dll' if windows else 'so'}"
    executable = bundle / ("download_app.exe" if windows else "download_app")
    flutter = libdir / ("flutter_windows.dll" if windows else "libflutter_linux_gtk.so")
    aot = bundle / "data/app.so" if windows else libdir / "libapp.so"
    required = [
        executable, flutter, aot, engine,
        bundle / "data/icudtl.dat",
        bundle / "data/flutter_assets/AssetManifest.bin",
    ]
    for path in required:
        if not path.is_file() or not path.stat().st_size:
            raise FileNotFoundError(f"发布目录缺少有效文件：{path}")
    # Flutter 在 Windows 和 Linux 上均输出 ELF 格式的 Dart AOT 快照。
    with aot.open('rb') as stream:
        check_binary(stream, arch)
    for path in (executable, flutter, engine):
        with path.open('rb') as stream:
            check_binary(stream, arch, windows)
    other = 'arm64' if arch == 'x64' else 'x64'
    if (libdir / f"download-kernel-{target}-{other}.{'dll' if windows else 'so'}").exists():
        raise ValueError(f"构建目录混入另一架构的下载库：{libdir}")
    return engine


def check_apple_engine(engine, archs):
    for arch in archs:
        symbols = subprocess.check_output(
            ['xcrun', 'nm', '-arch', arch, '-gUj', engine], text=True)
        missing = {'_engine_start', '_engine_get_port', '_engine_stop'} - set(symbols.split())
        if missing:
            raise ValueError(f"{engine} ({arch}) 缺少下载引擎导出符号：{sorted(missing)}")


def check_apple_bundle(app, target):
    reject_legacy_engines(app.rglob('*'))
    ios = target == 'ios'
    contents = app if ios else app / 'Contents'
    with (contents / 'Info.plist').open('rb') as stream:
        executable = plistlib.load(stream)['CFBundleExecutable']
    binary = (contents if ios else contents / 'MacOS') / executable
    frameworks = contents / 'Frameworks'
    engine = binary if ios else frameworks / 'download-kernel-macos-universal.dylib'
    flutter = 'Flutter' if ios else 'FlutterMacOS'
    aot = frameworks / 'App.framework'
    resources = aot if ios else aot / 'Resources'
    for path in [binary, engine, frameworks / f'{flutter}.framework' / flutter,
                 aot / 'App', resources / 'flutter_assets/AssetManifest.bin']:
        if not path.is_file() or not path.stat().st_size:
            raise FileNotFoundError(f"发布目录缺少有效文件：{path}")
    if (resources / 'flutter_assets/kernel_blob.bin').exists():
        raise ValueError(f"不能使用 Flutter Debug 包：{app}")
    archs = subprocess.check_output(['xcrun', 'lipo', '-archs', binary], text=True).split()
    expected = {'arm64'} if ios else {'arm64', 'x86_64'}
    if not expected.issubset(archs):
        raise ValueError(f"缺少架构 {sorted(expected - set(archs))}：{binary}")
    for path in {engine, aot / 'App', frameworks / f'{flutter}.framework' / flutter}:
        subprocess.run(['xcrun', 'lipo', path, '-verify_arch', *archs], check=True)
    check_apple_engine(engine, archs)
    if not ios:
        subprocess.run(['codesign', '--verify', '--deep', '--strict', app], check=True)


def package_apple(app, target, staging):
    check_apple_bundle(app, target)
    if target == 'ios':
        source = staging / 'Payload'
        source.mkdir()
        shutil.copytree(app, source / app.name, symlinks=True)
        artifact = staging / '轻取-ios-unsigned.ipa'
    else:
        source = app
        artifact = staging / '轻取-macos.zip'
    # ditto 保留 macOS Framework 的符号链接和可执行权限。
    subprocess.run(['ditto', '-c', '-k', '--norsrc', '--keepParent', source, artifact], check=True)
    with zipfile.ZipFile(artifact) as archive:
        if archive.testzip():
            raise ValueError(f"压缩包损坏：{artifact}")
    return artifact


def windows_version(pubspec):
    match = re.search(
        r"^version:[ \t]*['\"]?(\d+\.\d+\.\d+)(-[0-9A-Za-z.-]+)?(?:\+(\d+))?['\"]?[ \t]*(?:#.*)?$",
        pubspec.read_text(encoding='utf-8'), re.MULTILINE)
    if not match:
        raise ValueError("无法读取 pubspec.yaml 的版本号")
    base, suffix, build = match.groups()
    numeric = f"{base}.{build or '0'}"
    if any(int(part) > 65535 for part in numeric.split('.')):
        raise ValueError(f"Windows 版本号各段必须在 0 到 65535 之间：{numeric}")
    return base + (suffix or ''), numeric


def find_iscc():
    compiler = shutil.which('ISCC.exe')
    if compiler:
        return compiler
    for key in ('ProgramFiles(x86)', 'ProgramFiles', 'LOCALAPPDATA'):
        if not os.environ.get(key):
            continue
        root = Path(os.environ[key])
        if key == 'LOCALAPPDATA':
            root /= 'Programs'
        for path in sorted(root.glob('Inno Setup */ISCC.exe'), reverse=True):
            if path.is_file():
                return str(path)
    raise FileNotFoundError("找不到 ISCC.exe，请安装 Inno Setup 6.3 或更高版本")


def package_windows(bundle, arch, staging, arm_bundle=None):
    version, numeric = windows_version(PROJECT / 'pubspec.yaml')
    if arm_bundle is not None:
        name = f"轻取-{version}-windows-setup"
        setup_arch = 'x64compatible or arm64'
    else:
        name = f"轻取-{version}-windows-{arch}-setup"
        setup_arch = {'x64': 'x64compatible', 'arm64': 'arm64'}[arch]
    subprocess.run([
        find_iscc(), '/Qp', f'/O{staging}', f'/DBundle={bundle}',
        *([f'/DArmBundle={arm_bundle}'] if arm_bundle is not None else []),
        f'/DAppVersion={version}', f'/DFileVersion={numeric}',
        f'/DSetupName={name}', f'/DSetupArch={setup_arch}',
        PROJECT / 'windows/setup.iss',
    ], check=True)
    artifact = staging / f'{name}.exe'
    with artifact.open('rb') as stream:
        if stream.read(2) != b'MZ':
            raise ValueError(f"安装程序格式错误：{artifact}")
    return artifact


def desktop_bundle(target, arch):
    leaf = 'runner/Release' if target == 'windows' else 'release/bundle'
    return PROJECT / 'build' / target / arch / leaf


def package_universal(target, staging):
    bundles = {arch: desktop_bundle(target, arch) for arch in ('x64', 'arm64')}
    for arch, bundle in bundles.items():
        check_bundle(bundle, target, arch)
    if target == 'windows':
        return package_windows(bundles['x64'], 'x64', staging, bundles['arm64'])

    artifact = staging / '轻取-linux.tar.gz'
    with tarfile.open(artifact, 'w:gz') as tar:
        launcher = PROJECT / 'linux/launch.sh'
        info = tar.gettarinfo(str(launcher), arcname='bundle/download_app')
        info.mode = 0o755
        with launcher.open('rb') as stream:
            tar.addfile(info, stream)
        for arch, bundle in bundles.items():
            tar.add(bundle, arcname=f'bundle/{arch}')
    return artifact


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("platform", choices=("android", "windows", "linux", "ios", "macos"))
    parser.add_argument("--flutter", default="flutter", help="Flutter 可执行文件")
    parser.add_argument("--skip-build", action="store_true", help="只校验和打包现有构建")
    parser.add_argument("--arch", choices=("x64", "arm64"), help="指定已有桌面构建的架构")
    parser.add_argument("--universal", action="store_true", help="合并已有 x64 和 arm64 桌面构建")
    args = parser.parse_args()
    target = args.platform
    if args.universal:
        if args.arch or target not in ('linux', 'windows'):
            parser.error("--universal 仅用于 Windows、Linux，不能与 --arch 同时使用")
        args.skip_build = True
    if args.arch and (not args.skip_build or target not in ('linux', 'windows')):
        parser.error("--arch 仅用于 Windows、Linux 的 --skip-build")
    try:
        arch = args.arch or {"x86_64": "x64", "amd64": "x64", "arm64": "arm64",
                             "aarch64": "arm64"}.get(platform.machine().lower())
        if target != 'android' and not arch:
            raise ValueError(f"不支持的架构：{platform.machine()}")
        if not args.skip_build:
            flutter = shutil.which(args.flutter)
            if not flutter:
                raise FileNotFoundError(args.flutter)
            command = [flutter, "build", "apk" if target == "android" else target, "--release"]
            if target == "android":
                command.append("--target-platform=android-arm64,android-x64")
            elif target == 'ios':
                command.append("--no-codesign")
            subprocess.run(command, cwd=PROJECT, check=True)

        OUTPUT.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=OUTPUT) as temp:
            staging = Path(temp)
            if args.universal:
                artifact = package_universal(target, staging)
            elif target == "android":
                apk = PROJECT / "build/app/outputs/flutter-apk/app-release.apk"
                check_apk(apk)
                artifact = staging / "轻取.apk"
                shutil.copyfile(apk, artifact)
            elif target in ('ios', 'macos'):
                app = PROJECT / ('build/ios/iphoneos/Runner.app' if target == 'ios' else
                                 'build/macos/Build/Products/Release/download_app.app')
                artifact = package_apple(app, target, staging)
            else:
                windows = target == 'windows'
                bundle = desktop_bundle(target, arch)
                check_bundle(bundle, target, arch)
                if windows:
                    artifact = package_windows(bundle, arch, staging)
                else:
                    name = f"轻取-{target}-{arch}"
                    artifact = Path(shutil.make_archive(str(staging / name), 'gztar',
                                                        root_dir=bundle.parent, base_dir=bundle.name))
            artifact.replace(OUTPUT / artifact.name)
            print(OUTPUT / artifact.name)
    except (OSError, KeyError, ValueError, zipfile.BadZipFile, tarfile.TarError, subprocess.CalledProcessError) as error:
        print(f"打包失败：{error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
