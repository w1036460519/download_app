# 轻取 · download_app

## GitHub Actions

推送到 main 或手动运行 **Build App** 时，三个 Release 任务独立执行。Flutter 版本固定为 3.50.3，Android 使用 Temurin 21。

| 任务 | 架构 | 产物 | 原生库来源 |
| --- | --- | --- | --- |
| Android | arm64-v8a、x86_64 | 轻取.apk | w1036460519/download 的 Wrapper Release |
| Windows | x64 | 轻取-windows-x64.zip | windows/runner |
| Linux | x64 | 轻取-linux-x64.tar.gz | linux/runner |

Android 使用调试签名，仅用于测试。桌面端需要解压整个目录运行，CI 会从打包目录加载下载库执行启动测试。

- main 推送默认仅构建和校验。将 Actions 仓库变量 `UPLOAD_ARTIFACTS` 设为 `true` 可自动上传。
- 手动运行默认上传，取消勾选即可只验证。上传的制品保留 3 天，上传仍受 GitHub 存储配额限制。
- 仓库变量 `WRAPPER_TAG` 可固定 Android 依赖版本，留空选择最新正式 wrapper-v*。私有依赖仓库需在 Secrets 设置具有该仓库 Contents 只读权限的 `WRAPPER_TOKEN`。
- 更新 Rust 接口时，同时核对 Android 的 Release 和桌面 runner 中的库与 Dart 绑定是否兼容。

## 本地复现

在项目根目录使用对应平台的 Flutter 工具链和 Python 3.12。先执行 `flutter pub get`，再按目标选择命令。

```sh
python scripts/fetch_native_libs.py --platform android
python scripts/package_release.py android
```

Windows 和 Linux 在各自系统运行 `python scripts/package_release.py windows` 或 `python scripts/package_release.py linux`。脚本按宿主架构选取桌面构建，输出到 `build/distribution/`。已有 Release 构建可追加 `--skip-build` 仅校验并打包。

使用 `python -m unittest discover -s scripts` 运行打包检查测试。
