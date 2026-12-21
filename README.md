# 轻取 · download_app

五个原生平台使用同一套 Rust 内核。Dart 通过 `engine_start` 和 `engine_stop` 启停服务，任务、网络状态和限速通过带临时令牌的本机 HTTP `/v1` 接口管理。下文适用于原生 App。Web 只保留同源 `/api/` 代理入口，本机文件读写、种子绑定和重启恢复依赖原生宿主。

## Rust 内核联调

以下命令从 `download_app` 目录开始，使用同级 Rust 源码构建的 macOS 库。先安装 `aarch64-apple-darwin` 和 `x86_64-apple-darwin` 两个 Rust 目标。内核改动尚未发布时，使用本地库可以避免从同版本 Release 拉回旧实现。

```sh
flutter pub get
python3 -B ../download_engine/scripts/build_native.py macos-universal
python3 -B scripts/fetch_native_libs.py --platform macos --local
DW_LIB_PATH="$PWD/macos/Runner/download-kernel-macos-universal.dylib" \
  flutter test --no-pub --concurrency=1 test/startup_ffi_test.dart test/rust_ffi_test.dart test/p2p_ffi_test.dart
flutter run -d macos
```

这三组测试直接加载指定库，依次检查原生入口、HTTP 下载、ED2K 暂停与重启恢复、下载中分享已验证分片、磁链元数据、BT 下载、重启后 BT 与 ED2K 分别响应主动连入的节点及按倍率停止分享。测试只使用本机回环地址。桌面端手动打包时也对实际打入应用的库运行这些测试。

内核手动发布后，使用 `python3 -B scripts/fetch_native_libs.py --platform macos --tag kernel-v0.1.0` 替换上面的两条 Python 命令。若仓库变量或本地环境中的 `ENGINE_TAG` 仍指向 `engine-v*`，请改为 `kernel-v0.1.0` 或清空。

可用 `--platform all` 下载五个平台的九份库。每次执行都会重新获取所选版本并核对 GitHub 的 SHA-256，适用于同版本替换。Android 按 ABI 安装为 `libdownload_kernel.so`。本地自行编译的产物使用 `--local`，无需访问 Release。

- HTTP、磁链及 ED2K 文件链接可逐行粘贴。不同 HTTP 地址生成独立任务，遇到同名输出会自动改名。下载中的文件请从任务列表管理，移除任务时可选择保留文件或清理文件。
- BT 支持 v1、纯 v2 和混合种子。当前原生接口要求映射所有真实文件，部分勾选会提示全选。公开磁链在取得元数据后绑定文件。自定义 Tracker 仅用于新添加的公开磁链。
- BT 和 ED2K 默认不限分享倍率，可选关闭或指定倍率。设置页的下载及上传限速各由三种协议共享，实际用量由内核调度。启用旧版代理的用户需明确关闭后才能启动，本版不支持代理。
- 内核数据库和恢复记录位于应用支持目录的 `kernel-trial/`，与旧版任务数据隔离。重启时由 Flutter 按任务实例号重新绑定来源。来源 JSON 包含原始链接、路径等明文信息，可能含签名参数。请勿上传该目录或把它作为下载目录。成功移除任务时一并清理对应的来源记录及归档种子。

### P2P 节点与端口

内核不内置公网节点。在手机和桌面端打开「设置 → BT 和 ED2K → P2P 节点」，填写可信的公网 `IPv4:端口`，每行一个或用逗号分隔。每类按顺序去重，最多 64 个。直连来源适用于全部 ED2K 任务，来源端可能看到文件标识。保存后重启应用生效，当前会话和进行中的任务继续使用原配置。

**BT 入站连接和 ED2K 入站连接默认都关闭**。在同一页单独开启或关闭，保存并重启应用后生效。开关表示保存的选择，端口旁显示当前会话的实际监听状态。端口被占用时仅该协议的入站不可用。关闭入站后，仍可在主动建立的连接上分享已验证的数据。分享策略与入站开关相互独立。

开启后，符合地址策略的公网 IPv4 节点可主动连接本机。BT 仅接受公开任务，在同一端口号分别监听 TCP 和 µTP（UDP）。ED2K 通过 TCP 支持文件分享请求和已发起的 Server、Kad 下载回连。两个 BT 监听状态分别显示，UDP 被占用时 TCP 仍能工作，出站 µTP 可使用临时端口。离线时 µTP 释放端口，重新上线时重试。应用不会自动映射路由器端口，显示「正在监听」不能保证公网可达。更换编译端口时请使用 1024–65535，两个协议同时开启时须使用不同端口。

首次使用时，以下编译参数提供默认值。保存后以本机配置为准，清空某类再保存会停用该类来源。没有配置来源时，ED2K 任务可能持续等待，缺少 Tracker 和 DHT 来源的磁链也可能无法取得元数据。

| Flutter 编译参数 | 含义 | 默认值 |
| --- | --- | --- |
| `BT_BOOTSTRAP` | BT DHT 引导地址 | 空 |
| `ED2K_SERVERS` | ED2K 服务器 | 空 |
| `KAD_BOOTSTRAP` | Kad 引导地址 | 空 |
| `ED2K_PEERS` | ED2K 直连来源 | 空 |
| `BT_PORT`、`ED2K_PORT` | 对外通告端口，手动开启入站后，BT 监听 TCP 和 UDP，ED2K 监听 TCP | 6881、4662 |

例如在本机环境变量中配置可用地址后启动应用。

```sh
flutter run -d macos --dart-define=ED2K_SERVERS="$ED2K_SERVERS" \
  --dart-define=KAD_BOOTSTRAP="$KAD_BOOTSTRAP" --dart-define=BT_BOOTSTRAP="$BT_BOOTSTRAP"
```

## GitHub Actions

构建前先在 Rust 仓库发布包含这两个入口的 Kernel Release，建议用仓库变量 `ENGINE_TAG` 固定本次构建的依赖版本。旧版原生库无法与新客户端联用。

仅支持手动触发。在 **Actions → Build App → Run workflow** 选择分支和构建平台。默认选项 `all` 并行构建五个平台，单选 `android`、`ios`、`macos`、`linux` 或 `windows` 时只构建对应平台。Flutter SDK 版本统一由根目录 `.flutter-version` 指定。Android 使用 Temurin 21，Gradle 缓存按构建配置、依赖锁文件和 Flutter 版本更新。

iOS 和 macOS 统一使用 GitHub 托管的 `macos-26` 构建机。选择 `all` 时，两组任务都成功才进入发布，缺少任何安装包都不会发布。

| 任务 | 架构 | 产物 | 原生库来源 |
| --- | --- | --- | --- |
| Android | arm64-v8a、x86_64 | 轻取.apk | w1036460519/download_engine 的 Kernel Release |
| iOS | arm64 真机 | 轻取-ios-unsigned.ipa | Kernel Release 的 ios-arm64 静态库 |
| macOS | Intel、Apple Silicon | 轻取-macos.zip | Kernel Release 的 macos-universal 动态库 |
| Windows | x64、ARM64 | 轻取-1.0.0-windows-setup.exe | Kernel Release 的 windows-x64、windows-arm64 |
| Linux | x64、ARM64 | 轻取-linux.tar.gz | Kernel Release 的 linux-x64、linux-arm64 |

Android 使用调试签名，仅用于测试。iOS 产物为未签名 IPA，需要签名和对应的描述文件才能安装。macOS ZIP 内含完整 .app，使用本地签名，未做公证。macOS 同时校验主程序、Flutter 引擎、AOT 和 Rust 动态库的两个架构。

- Windows 使用一个安装程序，文件名版本来自 pubspec.yaml。安装程序按 Windows 系统架构选择原生文件。Windows 11 ARM 即使支持 x64 转译，也会使用 ARM64 版本。
- Linux 解压后保留整个目录，运行 `./bundle/download_app`，启动脚本按当前 CPU 选择对应子目录中的程序并转发命令行参数。
- Windows 和 Linux 各在 ARM64 Runner 同步原生库、构建应用并测试引擎，再交给 x64 Runner 同步另一架构、构建并合并。中间包只压缩一次，直接传输 `.tar.gz` 以保留可执行权限和符号链接。无论是否勾选最终上传，都需要 Actions 的临时制品空间。单独的清理任务只删除本次成功合并的 ARM64 中间包，失败时中间包最多保留一天。

- 全选时，在 Linux、Windows 和 macOS 上各运行一次打包单测。单选时，在所选平台的打包任务中运行一次。各平台仍单独校验实际产物。
- 公开仓库上传的产物会包含下载引擎二进制文件。
- 默认上传 Actions 制品并生成 GitHub Release 草稿（`draft`）。草稿仅对有推送权限的用户可见。确认安全后可在 Releases 页面发布，或运行时选择 `prerelease` 直接公开预发布。选择 `artifacts` 只上传 Actions 制品，取消勾选 `upload_artifacts` 则仅验证。Actions 制品保留 3 天，Release 附件独立保存。
- 所选平台全部通过后才创建 Release，附带所选安装包和 `SHA256SUMS.txt`。按 pubspec.yaml 的展示版本归并，`1.0.0+1` 和 `1.0.0+2` 共用 `v1.0.0`。单平台重跑只更新该平台，内容相同则跳过，校验清单覆盖此版本的全部安装包。Release 文件名使用 QingQu 前缀，显示名称保留中文。标签指向首次公开时的提交，后续更新附件不移动标签。
- 同版本草稿可通过 `prerelease` 连同已有附件一起公开。已公开的预发布只能用 `prerelease` 更新，正式版和不可变版本不覆盖。发布任务串行排队，Actions 临时制品仍按运行独立保留。使用仓库自带的 GITHUB_TOKEN，仅发布任务申请 contents 写权限。
- 默认从 `w1036460519/download_engine` 同步，仓库变量或本地环境变量 `ENGINE_REPO` 可覆盖来源。
- 仓库变量 `ENGINE_TAG` 可固定五个平台的依赖版本，留空选择最新正式 kernel-v*。公开依赖默认使用 Actions 自带的 `github.token`，无需手动创建令牌。私有依赖仓库需在 App 仓库的 Actions Secrets 设置具有该仓库 Contents 只读权限的 `ENGINE_TOKEN`。
- iOS 静态链接和 macOS 动态库打包时逐架构检查两个入口。Windows 和 Linux 从各自的 `native/` 目录拷贝对应架构的库，忽略历史 `runner/` 目录中的旧库。

## 本地复现

在项目根目录使用对应平台的 Flutter 工具链和 Python 3.12。先执行 `flutter pub get`，再按目标选择命令。以下同步命令默认使用 Kernel Release。本地调试时可追加 `--local`，从同级 Rust 项目 `../download_engine/target/package/` 读取与 Release 同名的库，也可用 `--local DIR` 指定目录。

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

Windows 和 Linux 在各自系统运行以下对应命令，ARM64 机型将 `x64` 换成 `arm64`。打包脚本按宿主架构选取桌面构建，输出到 `build/distribution/`。已有 Release 构建可追加 `--skip-build` 仅校验并打包。

```sh
python scripts/fetch_native_libs.py --platform windows --arch x64
python scripts/package_release.py windows
python scripts/fetch_native_libs.py --platform linux --arch x64
python scripts/package_release.py linux
```

本地默认只打包当前架构。要复现 CI 的通用包，分别在 x64 和 ARM64 上用同一份代码运行 `flutter build windows --release` 或 `flutter build linux --release`，将两份构建目录放在同一项目中。Windows 需要 `build/windows/{x64,arm64}/runner/Release`，Linux 需要 `build/linux/{x64,arm64}/release/bundle`，须保留可执行权限。最后按平台运行 `python scripts/package_release.py windows --universal` 或 `python scripts/package_release.py linux --universal`。缺少任一架构会终止合并。

使用 `python -m unittest discover -s scripts` 运行打包检查测试。
