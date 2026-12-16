# 轻取 · download_app

## GitHub Actions

仅支持手动触发。在 **Actions → Build App → Run workflow** 选择分支和构建平台。默认选项 `all` 并行构建五个平台，单选 `android`、`ios`、`macos`、`linux` 或 `windows` 时只启动对应平台的 Release 任务。Flutter 版本固定为 3.50.3，Android 使用 Temurin 21。

| 任务 | 架构 | 产物 | 原生库来源 |
| --- | --- | --- | --- |
| Android | arm64-v8a、x86_64 | 轻取.apk | w1036460519/download 的 Wrapper Release |
| iOS | arm64 真机 | 轻取-ios-unsigned.ipa | Wrapper Release 的 ios-arm64 静态库 |
| macOS | Apple Silicon Runner | 轻取-macos.zip | Wrapper Release 的 macos-universal 动态库 |
| Windows | x64 | 轻取-1.0.0-windows-x64-setup.exe | windows/runner |
| Linux | x64 | 轻取-linux-x64.tar.gz | linux/runner |

Android 使用调试签名，仅用于测试。iOS 产物为未签名 IPA，需要签名和对应的描述文件才能安装。macOS ZIP 内含完整 .app，使用本地签名，未做公证。Linux 和 macOS 解压后运行。Windows 直接下载并运行安装程序，文件名中的版本取自 pubspec.yaml。

- 公开仓库上传的产物会包含下载引擎二进制文件。
- 手动运行默认上传，取消勾选即可只验证。上传的制品保留 3 天，上传仍受 GitHub 存储配额限制。
- 仓库变量 `WRAPPER_TAG` 可固定 Android、iOS 和 macOS 的依赖版本，留空选择最新正式 wrapper-v*。公开依赖默认使用 Actions 自带的 `github.token`，无需手动创建令牌。私有依赖仓库需在 App 仓库的 Actions Secrets 设置具有该仓库 Contents 只读权限的 `WRAPPER_TOKEN`。
- 更新 Rust 接口时，同时核对 Android、iOS、macOS 的 Wrapper Release 和桌面 runner 中的库与 Dart 绑定是否兼容。

## 本地复现

在项目根目录使用对应平台的 Flutter 工具链和 Python 3.12。先执行 `flutter pub get`，再按目标选择命令。

```sh
python scripts/fetch_native_libs.py --platform android
python scripts/package_release.py android
```

在安装了 Xcode 的 Mac 上构建 Apple 两端。iOS 只下载真机静态库，省略 `--arch arm64` 可同时下载模拟器库。

```sh
python scripts/fetch_native_libs.py --platform ios --arch arm64
python scripts/package_release.py ios
python scripts/fetch_native_libs.py --platform macos
python scripts/package_release.py macos
```

Windows 构建需安装 Inno Setup 6.3 或更新版本（可运行 `choco install innosetup -y`）。默认安装到当前用户的 `%LOCALAPPDATA%\Programs\QingQu`，支持更改目录、开始菜单快捷方式、可选桌面快捷方式和覆盖安装。可在 Windows 已安装的应用中卸载。安装程序尚未做代码签名。Windows CI 在临时目录中验证安装、重复安装、下载引擎初始化和卸载。

Windows 和 Linux 在各自系统运行 `python scripts/package_release.py windows` 或 `python scripts/package_release.py linux`。脚本按宿主架构选取桌面构建，输出到 `build/distribution/`。已有 Release 构建可追加 `--skip-build` 仅校验并打包。

使用 `python -m unittest discover -s scripts` 运行打包检查测试。
