# 轻取 · download_app

## GitHub Actions

仅支持手动触发。在 **Actions → Build App → Run workflow** 选择分支和构建平台。默认选项 `all` 并行构建五个平台，单选 `android`、`ios`、`macos`、`linux` 或 `windows` 时只构建对应平台。Flutter SDK 版本统一由根目录 `.flutter-version` 指定。Android 使用 Temurin 21，Gradle 缓存按构建配置、依赖锁文件和 Flutter 版本更新。

iOS 和 macOS 统一使用 GitHub 托管的 `macos-26` 构建机。选择 `all` 时，两组任务都成功才进入发布，缺少任何安装包都不会发布。

| 任务 | 架构 | 产物 | 原生库来源 |
| --- | --- | --- | --- |
| Android | arm64-v8a、x86_64 | 轻取.apk | w1036460519/download 的 Wrapper Release |
| iOS | arm64 真机 | 轻取-ios-unsigned.ipa | Wrapper Release 的 ios-arm64 静态库 |
| macOS | Intel、Apple Silicon | 轻取-macos.zip | Wrapper Release 的 macos-universal 动态库 |
| Windows | x64、ARM64 | 轻取-1.0.0-windows-setup.exe | windows/runner |
| Linux | x64、ARM64 | 轻取-linux.tar.gz | linux/runner |

Android 使用调试签名，仅用于测试。iOS 产物为未签名 IPA，需要签名和对应的描述文件才能安装。macOS ZIP 内含完整 .app，使用本地签名，未做公证。macOS 同时校验主程序、Flutter 引擎、AOT 和 Rust 动态库的两个架构。

- Windows 使用一个安装程序，文件名版本来自 pubspec.yaml。安装程序按 Windows 系统架构选择原生文件。Windows 11 ARM 即使支持 x64 转译，也会使用 ARM64 版本。
- Linux 解压后保留整个目录，运行 `./bundle/download_app`，启动脚本按当前 CPU 选择对应子目录中的程序并转发命令行参数。
- Windows 和 Linux 各在 ARM64 Runner 编译并测试原生引擎，再交给 x64 Runner 构建另一架构并合并。中间包只压缩一次，直接传输 `.tar.gz` 以保留可执行权限和符号链接。无论是否勾选最终上传，都需要 Actions 的临时制品空间。单独的清理任务只删除本次成功合并的 ARM64 中间包，失败时中间包最多保留一天。

- 全选时，在 Linux、Windows 和 macOS 上各运行一次打包单测。单选时，在所选平台的打包任务中运行一次。各平台仍单独校验实际产物。
- 公开仓库上传的产物会包含下载引擎二进制文件。
- 默认上传 Actions 制品并生成 GitHub Release 草稿（`draft`）。草稿仅对有推送权限的用户可见。确认安全后可在 Releases 页面发布，或运行时选择 `prerelease` 直接公开预发布。选择 `artifacts` 只上传 Actions 制品，取消勾选 `upload_artifacts` 则仅验证。Actions 制品保留 3 天，Release 附件独立保存。
- 所选平台全部通过后才创建 Release，附带所选安装包和 `SHA256SUMS.txt`。按 pubspec.yaml 的展示版本归并，`1.0.0+1` 和 `1.0.0+2` 共用 `v1.0.0`。单平台重跑只更新该平台，内容相同则跳过，校验清单覆盖此版本的全部安装包。Release 文件名使用 QingQu 前缀，显示名称保留中文。标签指向首次公开时的提交，后续更新附件不移动标签。
- 同版本草稿可通过 `prerelease` 连同已有附件一起公开。已公开的预发布只能用 `prerelease` 更新，正式版和不可变版本不覆盖。发布任务串行排队，Actions 临时制品仍按运行独立保留。使用仓库自带的 GITHUB_TOKEN，仅发布任务申请 contents 写权限。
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

本地默认只打包当前架构。要复现 CI 的通用包，分别在 x64 和 ARM64 上用同一份代码运行 `flutter build windows --release` 或 `flutter build linux --release`，将两份构建目录放在同一项目中。Windows 需要 `build/windows/{x64,arm64}/runner/Release`，Linux 需要 `build/linux/{x64,arm64}/release/bundle`，须保留可执行权限。最后按平台运行 `python scripts/package_release.py windows --universal` 或 `python scripts/package_release.py linux --universal`。缺少任一架构会终止合并。

使用 `python -m unittest discover -s scripts` 运行打包检查测试。
