# FunRead Flutter

趣读独立应用，目标是完整复现 [FunRead Android v1.3.1](https://github.com/farfarfun-read/funread-app/tree/2c7cffdb9b13eb72d2b86d6cf8dc6adfc5c13e2c)。沿用原项目版权声明与 GPL-3.0 许可。

应用代码使用 Flutter 和 Rust，支持 Android 7.0（API 24）及以上。Android 目录保留构建配置、权限、启动图标和离线资源。Flutter 插件自带 Android 实现，构建 Android 包仍需 JDK、Gradle、SDK 与 NDK。

## 获取源码

离线阅读器由三个同级仓库组成。通过 [funread-dev](https://github.com/farfarfun-read/funread-dev/tree/migration/flutter-parity-20261226) 的迁移分支获取相互匹配的版本。

```bash
git clone -b migration/flutter-parity-20261226 https://github.com/farfarfun-read/funread-dev.git
cd funread-dev
git submodule update --init -- apps/funread-app-core apps/funread-app-api apps/funread-app-flutter
```

Flutter 的 `api.rev` 固定 [嵌入式 Rust API](https://github.com/farfarfun-read/funread-app-api)，API 的 `core.rev` 固定 [Rust 核心库](https://github.com/farfarfun-read/funread-app-core)。应用只通过 API 访问书库和技术核心。各仓更新后，由集成仓记录对应的提交。

## 当前进度

从桌面直接进入 Flutter 书架。主要路径包括导入、网络来源、阅读、漫画、有声书、订阅、规则、备份与 WebDAV。详情见[架构](docs/architecture.md)和[迁移记录](docs/progress.md)。书源支持分组搜索、脚本调试和 HTTPS 登录。阅读器支持选区查词、书签、朗读、滚动及拟真翻页。复杂站点、不同设备上的后台播放和原版排版差异仍需单独验证。

[原页面映射](docs/pages.md)和[原版对照清单](docs/parity.md)保留历史验证证据，不代表独立版本已通过同样的验收。

## 局域网阅读

在「我的」中开启局域网 Web 服务。在同一可信网络访问显示的地址，输入连接码或扫描配对二维码。离开该页面时服务关闭。网页使用 HTTP 明文传输，已配对的设备可读写书架、来源、进度和规则。只向可信设备提供配对信息。

Android 包与浏览器对照共用一份 Flutter Web 产物。CanvasKit、中文与表情字体、表单和帮助文档随包提供。

## 验证

编译、测试、打包使用 [GitHub Actions](https://github.com/farfarfun-read/funread-app-flutter/actions/workflows/verify.yml)。Core 和 API 分别运行 Rust 格式、Clippy 和单元测试。Flutter 的 Verify 通过 `refresh_packages` 更新移动端和网页的依赖锁文件，通过 `core_only` 单独执行 Flutter 分析与包含真实 API 的测试。完整流程只构建一次包含三种架构的调试 APK，device 选项复用该 APK 检查启动、导航和局域网传书。浏览器对照独立保留。设备报告包含页面截图和运行日志。只修订设备脚本时，可以用 device_apk_run 指定同分支通过 Android 校验的运行编号。复跑前会核对代码和资源未变更。

## 关于 farfarfun-read

https://github.com/farfarfun-read
