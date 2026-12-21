"""在 Windows CI 的临时目录中验证安装、覆盖安装、下载引擎和卸载。"""
import os
import shutil
import subprocess
import tempfile
from pathlib import Path

from package_release import OUTPUT, PROJECT, check_bundle, windows_version


def main():
    if os.name != 'nt' or os.environ.get('GITHUB_ACTIONS') != 'true':
        raise RuntimeError("安装测试只在 Windows Actions Runner 上运行")
    version, _ = windows_version(PROJECT / 'pubspec.yaml')
    setup = OUTPUT / f'轻取-{version}-windows-setup.exe'
    flags = ['/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART']
    with tempfile.TemporaryDirectory() as tmp:
        install = Path(tmp) / '轻取 CI'
        command = [setup, *flags, f'/DIR={install}', '/TASKS=desktopicon']
        subprocess.run(command, check=True, timeout=180)
        try:
            check_bundle(install, 'windows', 'x64')
            subprocess.run(command, check=True, timeout=180)
            engine = check_bundle(install, 'windows', 'x64')
            if (install / 'download-kernel-windows-arm64.dll').exists():
                raise RuntimeError("x64 系统不应安装 ARM64 库")
            for dll in ['msvcp140.dll', 'vcruntime140.dll']:
                if not (install / dll).is_file():
                    raise FileNotFoundError(install / dll)
            flutter = shutil.which('flutter')
            if not flutter:
                raise FileNotFoundError('flutter')
            subprocess.run([flutter, 'test', '--concurrency=1', 'test/startup_ffi_test.dart',
                            'test/rust_ffi_test.dart', 'test/p2p_ffi_test.dart'],
                           cwd=PROJECT, check=True, timeout=300,
                           env={**os.environ, 'DW_LIB_PATH': str(engine)})
        finally:
            subprocess.run([install / 'unins000.exe', *flags], check=True, timeout=120)
        for name in ['download_app.exe', 'download-kernel-windows-x64.dll', 'flutter_windows.dll']:
            if (install / name).exists():
                raise RuntimeError(f'卸载后仍有残留文件：{name}')


if __name__ == '__main__':
    main()
