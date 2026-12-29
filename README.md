# 轻取 · download_app

五个原生平台使用同一套 Rust 内核。Dart 通过 `engine_start` 和 `engine_stop` 启停服务，任务、网络状态和限速通过本机 HTTP Protobuf 接口 `/api/{clientId}/` 管理。下文适用于原生 App。Web 只保留同源 `/api/` 代理入口，本机文件读写、种子绑定和重启恢复依赖原生宿主。

## Rust 内核联调

**联调前备份**　Rust 在应用文档目录下打开 `application/db/tasks.sqlite3`。同一内核格式的 v7、v8 数据库会迁移到 v9。对于更早且符合旧试用版表结构的数据库，内核会清空旧任务并重新建表，保留下载文件。未经识别的数据库会拒绝打开。联调前请备份所需数据，尤其不要用旧库覆盖升级后的数据库。

当前应用与 API 7 配套。通过 `/api/{clientId}/session` 的 `kernel` 字段核对接口版本和构建提交号。任务详情读取 `connection_count`，Tracker 设置只在保存时提交，直接展示操作回执。调用 `engine_start` 成功后返回 0，通过 `engine_get_port` 获取本机端口。

一个会话通过 `/api/{clientId}/ws` 订阅变化。收到初始通知后同步快照，后续从 `tasks/changes` 读取任务增量。断线时保留已显示的列表并退避重连。空闲时 App 不查询任务或命令回执。暂停、继续、移除和清除均通过一次 `POST /api/{clientId}/commands` 获取最终结果。

Rust 仓库的手动 Actions 构建并发布所需平台后，从 `download_app` 目录拉取产物。以下以 macOS 为例。脚本按 `.engine-version` 选择 `kernel-v*`。已发布的同名版本不会被覆盖，重新拉取仍然得到已发布的库。

```sh
flutter pub get
python3 -B scripts/fetch_native_libs.py --platform macos
DW_LIB_PATH="$PWD/macos/Runner/download-kernel-macos-universal.dylib" \
  flutter test --no-pub --concurrency=1 test/kernel_preflight_test.dart test/kernel_journal_ffi_test.dart test/kernel_batch_restore_test.dart test/startup_ffi_test.dart test/rust_ffi_test.dart test/p2p_ffi_test.dart
flutter run -d macos
```

这些测试直接加载指定库，检查接口探测、任务事件订阅与增量同步、重启恢复和删除范围、原生入口、HTTP 下载、ED2K 暂停与重启恢复、下载中分享已验证分片、磁链元数据、BT 下载、重启后 BT 与 ED2K 分别响应主动连入的节点及按倍率停止分享。测试只使用本机回环地址。桌面端手动打包时也会对实际打入应用的库运行集成测试。

升级发布版本时同步更新 `.engine-version`，并检查是否设置了旧的 `ENGINE_TAG`。

**不改版本做真机测试**　在引擎仓库的 main 分支运行 Build Download Kernel，选择目标平台或 all，不勾选正式发布。产物保留 3 天。为环境变量 `COMMAND` 配置引擎仓库 Actions 只读权限后执行以下命令。

```sh
python3 scripts/fetch_native_libs.py --platform ios --arch arm64 --debug
python3 scripts/fetch_native_libs.py --platform android --debug
python3 scripts/fetch_native_libs.py --platform all --debug
```

`--debug` 选择 main 上最近一次成功且所选产物齐全的调试构建，打印运行编号和提交号。一次同步只取同一次运行，不会回退到正式版。省略 `--debug` 即恢复正式版。同步后停止旧进程并重新构建 App。

可用 `--platform all` 下载五个平台的九份库。每次执行都会重新获取所选版本并核对 GitHub 的 SHA-256。所选目标全部校验通过才安装，替换过程出错时尝试恢复原组库。Android 按 ABI 安装为 `libdownload_kernel.so`。

- HTTP、磁链及 ED2K 文件链接可逐行粘贴。Rust 解析地址并去重，重复添加同一地址会返回原实例并保留暂停或失败状态。失败后使用「继续」重试。内核统一处理重名，例如 `a（1）.zip`、`目录（1）`。BT 按完整文件树决定顶层，单个根文件直接保存，统一根目录沿用，多根才包装。继续或重启使用已登记的路径。
- BT 支持 v1、纯 v2 和混合种子。新导入种子由 Rust 预览并在确认时保存元数据，之后可自行管理原始种子。当前每次只保留一份预览。可在添加时选择文件，也可在任务详情中重新勾选。改选沿用已分配的根和历史文件，按文件展示已校验进度。
- 公开磁链按 InfoHash 检索交换元数据，缺失时从 Peer 获取。同一 InfoHash 在同一保存目录复用任务，更换保存目录会替换实例，保留旧目录的用户文件。`x.pe` 提供直连候选，去重后最多 64 个，仍受地址策略和连接额度限制。新建和重复添加公开磁链时都会合并默认 Tracker。任务详情可追加站点和控制完成后通告。
- 详情内可设置任务优先级，优先级只参与资源竞争，不保留固定带宽。任务进度和连接数继续按任务标识更新。
- **默认仅移除任务**，保留下载文件。新布局下，两种删除操作都会清理 `application/.parts/<infohash>/` 内部片缓存。勾选「同时删除文件」还会尝试删除登记的普通文件，包括曾取消勾选且仍由该任务管理的文件。此操作按路径执行，换入同路径的普通文件也会删除。用户文件删除失败只记日志，内部片缓存清理失败可能返回错误。原始种子文件由用户管理。文件页会核对归属，无法确认时取消删除。
- BT 和 ED2K 默认不限分享倍率，可全局关闭或指定倍率。任务详情可单独停止分享或恢复跟随全局。全局开关和重启都会保留单任务手动停止的选择，恢复跟随全局也不会解除暂停或绕过倍率限制。
- 任务进度按已选内容的去重写入量计算。文件进度对 HTTP 使用写入量，对 BT、ED2K 使用校验通过的字节数。三个协议共用内核返回的平滑速率，包含重试正文流量。内核约每 500 毫秒采样，按最近四个区间的总流量和实际用时计算。详情从内核恢复历史速度、峰值和累计下载量。本次会话的正文计数在重启后清零，不含 Tracker 请求与 Peer 握手。
- HTTP 任务存在多个分片时，移动端与桌面端详情都显示「多线程下载」。每片按写入量显示进度，写满后尚未刷盘时显示「待同步」，刷盘成功才计为完成。重启后从各片已保存的断点恢复，末尾尚未确认的数据可能会重新下载。单流下载或内核未提供分片时隐藏该区域。
- 设置页的下载及上传限速各由三种协议共享，实际用量由内核调度。启用旧版代理的用户需明确关闭后才能启动，本版不支持代理。
- Flutter 只展示 Rust 返回的任务，在应用文档目录下的 `application/logs` 写日志。Rust 把任务、来源、进度和 BT 交换元数据保存在 `application/db`。两种移除操作都清理对应实例和恢复数据，保留已提交的 BT 交换元数据。数据库可能含签名链接，请勿上传或把该目录用作下载目录。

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

构建前先在 Rust 仓库发布包含这两个入口的 Kernel Release，默认版本由 [.engine-version](.engine-version) 指定。旧版原生库无法与新客户端联用。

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
- 本地和 Actions 默认按 `.engine-version` 获取正式版。调试时可用 `--tag` 或环境变量（Actions 仓库变量）`ENGINE_TAG` 覆盖，优先级从高到低。下载引擎只读取本地环境变量 `COMMAND` 或 App 仓库的同名 Actions Secret。未配置时匿名访问公开仓库。私有引擎仓库需授予令牌该仓库的 Contents 只读权限。
- iOS 静态链接和 macOS 动态库打包时逐架构检查两个入口。Windows 和 Linux 从各自的 `native/` 目录拷贝对应架构的库，忽略历史 `runner/` 目录中的旧库。

## 本地复现

在项目根目录使用对应平台的 Flutter 工具链和 Python 3.12。先执行 `flutter pub get`，再按目标选择命令。以下同步命令默认使用 Kernel Release。调试时追加 `--debug` 拉取 Actions 产物。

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
