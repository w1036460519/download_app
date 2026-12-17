"""按展示版本更新 GitHub Release。只读取本次选中的安装包。"""
import hashlib
import json
import os
import re
import subprocess
import tempfile
from pathlib import Path

from package_release import PROJECT, windows_version


def gh(*args):
    return subprocess.check_output(['gh', *args], text=True).strip()


def find_release(tag):
    # 按标签查询公开版本会漏掉草稿。使用有写权限的令牌分页查找两者。
    pages = json.loads(gh('api', '--paginate', '--slurp', 'repos/{owner}/{repo}/releases?per_page=100'))
    matches = [r for page in pages for r in page if r['tag_name'] == tag]
    if len(matches) > 1:
        raise RuntimeError(f'{tag} 存在多份 Release，请先核对草稿')
    return matches[0] if matches else None


def digest(path):
    with path.open('rb') as stream:
        return 'sha256:' + hashlib.file_digest(stream, 'sha256').hexdigest()


def publish(folder, version, platform, mode, sha):
    tag = 'v' + version
    files = dict(android='轻取.apk', ios='轻取-ios-unsigned.ipa', macos='轻取-macos.zip',
                 linux='轻取-linux.tar.gz', windows=f'轻取-{version}-windows-setup.exe')
    if mode not in ('draft', 'prerelease') or platform not in (*files, 'all'):
        raise ValueError('发布参数无效')
    # GitHub 可能改写非 ASCII 文件名，使用固定的附件名和中文显示标签。
    names = {label: label.replace('轻取', 'QingQu', 1) for label in files.values()}
    selected = list(files.values()) if platform == 'all' else [files[platform]]
    for label in selected:
        path = folder / label
        if path.is_symlink() or not path.is_file() or not path.stat().st_size:
            raise ValueError(f'缺少安装包 {label}')

    release = find_release(tag)
    if release:
        if release.get('immutable') or (not release['draft'] and not release['prerelease']):
            raise RuntimeError(f'{tag} 已正式发布或锁定，请升级版本号')
        if not release['draft'] and mode == 'draft':
            raise RuntimeError(f'{tag} 已公开。请选 prerelease 更新，或选 artifacts 仅供内部测试')
    else:
        gh('release', 'create', tag, '--draft', '--prerelease', '--target', sha,
           '--title', f'轻取 {version}', '--notes',
           '测试构建。Android 使用调试签名，iOS 和 Windows 未签名，macOS 未公证。请核对 SHA256SUMS.txt。')
        release = find_release(tag)
        if not release or not release['draft']:
            raise RuntimeError(f'无法确认 {tag} 草稿')

    existing = {a['name']: a for a in release['assets']}
    sums = {}
    with tempfile.TemporaryDirectory(dir=folder) as tmp:
        pending = []
        for label, name in names.items():
            if label in selected:
                path = Path(tmp) / name
                path.hardlink_to(folder / label)
                sums[name] = digest(path)
                pending.append((path, label))
            elif name in existing:
                value = existing[name].get('digest') or ''
                if not re.fullmatch(r'sha256:[0-9a-f]{64}', value):
                    raise RuntimeError(f'无法确认 {name} 的校验值，未发布')
                sums[name] = value

        manifest = Path(tmp) / 'SHA256SUMS.txt'
        manifest.write_text(''.join(f'{value[7:]}  {name}\n' for name, value in sorted(sums.items())),
                            encoding='utf-8', newline='\n')
        sums[manifest.name] = digest(manifest)
        pending.append((manifest, manifest.name))
        for path, label in pending:
            old = existing.get(path.name)
            if old and old.get('digest') == sums[path.name]:
                print(f'{tag} 未变化，跳过 {label}')
                continue
            gh('release', 'upload', tag, f'{path}#{label}', '--clobber')

    synced = find_release(tag)
    uploaded = {a['name']: a.get('digest') for a in synced['assets']} if synced else {}
    for name, expected in sums.items():
        if uploaded.get(name) != expected:
            raise RuntimeError(f'{tag} 远端校验未通过：{name}，请重试发布任务')
    if mode == 'prerelease' and release['draft']:
        gh('release', 'edit', tag, '--target', sha, '--prerelease', '--draft=false')
    print(f'{tag} 已同步 {len(sums) - 1} 个安装包')


if __name__ == '__main__':
    version, _ = windows_version(PROJECT / 'pubspec.yaml')
    publish(PROJECT / 'packages', version, os.environ['PLATFORM'], os.environ['RELEASE_MODE'],
            os.environ['GITHUB_SHA'])
