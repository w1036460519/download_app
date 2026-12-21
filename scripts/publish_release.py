"""按展示版本更新 GitHub Release。只读取本次选中的安装包。"""
import hashlib
import http.client
import json
import os
import re
import subprocess
import tempfile
import time
from pathlib import Path
from urllib.parse import urlencode

from package_release import PROJECT, windows_version

RELEASES = 'repos/{owner}/{repo}/releases'


def gh(*args):
    return subprocess.check_output(['gh', *args], text=True).strip()


def find_release(tag):
    # 按标签查询公开版本会漏掉草稿。使用有写权限的令牌分页查找两者。
    pages = json.loads(gh('api', '--paginate', '--slurp', RELEASES + '?per_page=100'))
    matches = [r for page in pages for r in page if r['tag_name'] == tag]
    if len(matches) > 1:
        raise RuntimeError(f'{tag} 存在多份 Release，请先核对草稿')
    return matches[0] if matches else None


def digest(path):
    with path.open('rb') as stream:
        return 'sha256:' + hashlib.file_digest(stream, 'sha256').hexdigest()


def upload_asset(release_id, path, name, old):
    # gh release upload 会再次按标签查找草稿。直接按 ID 上传，附件名和显示名统一使用英文。
    repo = os.environ['GITHUB_REPOSITORY']
    query = urlencode({'name': name, 'label': name})
    endpoint = f'/repos/{repo}/releases/{release_id}/assets?{query}'
    headers = {'Authorization': 'Bearer ' + os.environ['GH_TOKEN'],
               'User-Agent': 'QingQu-release', 'Content-Type': 'application/octet-stream',
               'Content-Length': str(path.stat().st_size)}
    connection = http.client.HTTPSConnection('uploads.github.com', timeout=180)
    try:
        with path.open('rb') as stream:
            if old:
                gh('api', '--method', 'DELETE', f"{RELEASES}/assets/{old['id']}")
            connection.request('POST', endpoint, body=stream, headers=headers)
            response = connection.getresponse()
            body = response.read()
            if response.status != 201:
                raise RuntimeError(f'上传 {name} 失败，Release ID {release_id}，'
                                   f'HTTP {response.status}，{body[:500].decode(errors="replace")}')
            remote_name = json.loads(body)['name']
            if remote_name != name:
                raise RuntimeError(f'附件名称不一致，上传 {name}，GitHub 返回 {remote_name}')
            print(f'已上传 {name}', flush=True)
    finally:
        connection.close()


def verify_assets(release, sums):
    # 附件摘要可能稍晚才可见，只重试读取，不重复创建或上传。
    endpoint = f"{RELEASES}/{release['id']}"
    delays = (0, 1, 2, 4, 8)
    for attempt, delay in enumerate(delays, start=1):
        if delay:
            time.sleep(delay)
        try:
            current = json.loads(gh('api', endpoint))
        except subprocess.CalledProcessError:
            if attempt == len(delays):
                raise
            print(f'读取 Release ID={release["id"]} 失败，将重试', flush=True)
            continue
        keys = ('id', 'tag_name', 'draft', 'prerelease')
        if any(current[key] != release[key] for key in keys) or current.get('immutable'):
            raise RuntimeError(f'{endpoint} 发布状态已改变，停止发布')
        uploaded = {a['name']: a.get('digest') for a in current['assets']}
        missing = [name for name, value in sums.items() if uploaded.get(name) != value]
        if not missing:
            return
        print(f'第 {attempt} 次校验未通过，待确认 {", ".join(missing)}', flush=True)
    raise RuntimeError(f'{endpoint} 远端校验未通过：{", ".join(missing)}')


def publish(folder, version, platform, mode, sha):
    tag = 'v' + version
    files = dict(android='轻取.apk', ios='轻取-ios-unsigned.ipa', macos='轻取-macos.zip',
                 linux='轻取-linux.tar.gz', windows=f'轻取-{version}-windows-setup.exe')
    if mode not in ('draft', 'prerelease') or platform not in (*files, 'all'):
        raise ValueError('发布参数无效')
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
        # 创建接口直接返回新草稿。不能依赖紧接着的列表查询已包含它。
        release = json.loads(gh(
            'api', '--method', 'POST', RELEASES, '-f', f'tag_name={tag}',
            '-f', f'target_commitish={sha}', '-F', 'draft=true', '-F', 'prerelease=true',
            '-f', f'name=轻取 {version}', '-f',
            'body=测试构建。Android 使用调试签名，iOS 和 Windows 未签名，macOS 未公证。请核对 SHA256SUMS.txt。'))
        if not release.get('id') or release.get('tag_name') != tag or not release.get('draft'):
            raise RuntimeError(f'创建 {tag} 返回异常，ID={release.get("id")}，'
                               f'tag={release.get("tag_name")}，draft={release.get("draft")}')

    release_id = release['id']
    print(f'{tag} Release ID={release_id}，draft={release["draft"]}，模式={mode}', flush=True)
    existing = {a['name']: a for a in release['assets']}
    labels = {a['label']: a for a in release['assets'] if a.get('label')}
    sums = {}
    pending = []
    for local_name in files.values():
        # 打包产物保持原名，仅在发布时使用英文。旧版附件可能只保留了中文标签。
        name = 'QingQu' + local_name.removeprefix('轻取')
        old = existing.get(name) or existing.get(local_name) or labels.get(local_name)
        if local_name in selected:
            path = folder / local_name
            value = digest(path)
            if old and old['name'] == name and old.get('label') == name and old.get('digest') == value:
                print(f'{tag} 未变化，跳过 {name}')
                sums[name] = value
            else:
                pending.append((path, name, value, old))
        elif old:
            value = old.get('digest') or ''
            if not re.fullmatch(r'sha256:[0-9a-f]{64}', value):
                raise RuntimeError(f'无法确认 {name} 的校验值，未发布')
            sums[old['name']] = value

    for path, name, value, old in pending:
        upload_asset(release_id, path, name, old)
        sums[name] = value

    with tempfile.TemporaryDirectory(dir=folder) as tmp:
        manifest = Path(tmp) / 'SHA256SUMS.txt'
        manifest.write_text(''.join(f'{value[7:]}  {name}\n' for name, value in sorted(sums.items())),
                            encoding='utf-8', newline='\n')
        sums[manifest.name] = digest(manifest)
        old = existing.get(manifest.name)
        if not old or old.get('digest') != sums[manifest.name]:
            upload_asset(release_id, manifest, manifest.name, old)

    verify_assets(release, sums)
    if mode == 'prerelease' and release['draft']:
        gh('api', '--method', 'PATCH', f'{RELEASES}/{release_id}',
           '-f', f'target_commitish={sha}', '-F', 'prerelease=true', '-F', 'draft=false')
    print(f'{tag} 已同步 {len(sums) - 1} 个安装包')


if __name__ == '__main__':
    version, _ = windows_version(PROJECT / 'pubspec.yaml')
    publish(PROJECT / 'packages', version, os.environ['PLATFORM'], os.environ['RELEASE_MODE'],
            os.environ['GITHUB_SHA'])
