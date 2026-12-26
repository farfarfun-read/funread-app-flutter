# FunRead Flutter

目标是完整复现 [FunRead Android v1.3.1](https://github.com/farfarfun-read/funread-app/tree/2c7cffdb9b13eb72d2b86d6cf8dc6adfc5c13e2c)。应用在本机运行，保留离线阅读和可选的局域网服务。

- `android/` 来自原版提交 `2c7cffdb9b13eb72d2b86d6cf8dc6adfc5c13e2c` 的 Git 跟踪文件，使用单一 Android 宿主接入 Flutter 与 Rust。原项目版权声明和 GPL-3.0 许可继续适用。
- [页面与设备回放](docs/pages.md) 列出 45 个 Activity 入口、17 个 Fragment、63 个对话框和 4 条浏览器路由对应的实现与测试。
- [复现清单](docs/parity.md) 记录基准清点出的 497 个检查项，包含交叉项及综合流程。只有通过新旧版本对照并记录证据才勾选。新增发现单独记录，原生保留部分不计入已迁移。
- [迁移记录](docs/progress.md) 记录每次变更的范围、验证与遗留项。
- [三层架构与迁移缺口](docs/architecture.md) 记录 Client、业务 API 和技术核心的职责、状态及回退路径。

## 当前实现

应用面向 Android 7.0（API 24）及以上系统，只有一套生产代码。通用 APK 同时包含 Flutter、Rust、Android 宿主和离线网页。旧系统专用源集和单独的兼容包已移除。原版 v1.3.1 只在 GitHub Actions 中从固定提交单独构建，用作升级和行为对照。

代码迁移仍在进行。首页四个页签和底栏共用一个 Flutter 引擎，RSS 分类和文章列表也由 Flutter 分页。搜索、目录、书签、缓存、正文编辑、漫画、有声书、帮助文档、更新说明、权限说明、图片预览和设置页面已接入 Flutter。Rust 处理书源与 RSS 草稿、脚本分段、分页、请求限流、目录写入检查、搜索、进度编解码、文件名与正文清理、HTML 格式化、排版和预取等规则。

Rust 负责第 75 版 SQLite 数据库、参数化查询、事务和变更跟踪。Android 仍负责数据对象转换与订阅通知、部分书源请求和解析、Rhino 脚本、系统滚动与长截图等。WebView、字体测量、音频和系统生命周期也需要宿主接入。复现清单的勾选数表示已记录的对照证据，无法直接换算成代码迁移百分比。

## 局域网阅读

Rust 负责 HTTP、WebSocket 和传书的流式接收。手机上启动 Web 服务后，用同一局域网内的浏览器打开服务地址，即可进入导航页。`/flutter/` 直接打开书架。原有的 `/vue/`、`/uploadBook/` 和 `/help/#appHelp` 等书签会转到对应的 Flutter 页面或离线帮助文章。网页操作仍需保持与设备服务的连接。

Android 包和浏览器对照共用同一份 Flutter Web 产物。打包前，GitHub Actions 通过 `.github/scripts/build-browser.sh` 生成 `browser/build/web`，将其内容放入 `android/app/src/main/assets/web/flutter/`。CanvasKit、中文与表情字体、主题纹理、源表单和帮助文档随包提供。

浏览器对照脚本单独提取历史源码，在运行器临时目录构建修复了 Pinia 启动顺序的 Vue 参考版。对照同时保留原版网页在 Chrome 中启动白屏的记录。Flutter 页面交互与截图仍在对照中。

## 验证

提交触发 [GitHub Actions](https://github.com/farfarfun-read/funread-app-flutter/actions/workflows/verify.yml)，由运行器安装工具、运行 Rust 和 Flutter 测试、构建 Android 调试包并检查两种 ARM 架构的动态库。本地只编辑源代码和提交。编译、测试、打包均在 GitHub Actions 执行。调试包使用独立的 .debug 应用 ID。

Verify 的 `refresh_packages` 只执行移动端和网页端的依赖升级与版本检查。将 `flutter-lockfiles` 工件中的两份锁文件随依赖声明一起提交。常规验证按锁文件安装依赖。

仅改 Rust 或 Flutter 测试时可以用 Verify 的 `core_only` 运行分析和单元测试，跳过 Android 打包与设备回放。

在 Verify 中勾选 `upgrade` 并留空四个专项选项，可一次运行完整升级、新装页面和浏览器设备回放。12 个设备任务共用一套 APK。新装测试分三组，书库、阅读、书源、在线导入、文件选择与分享、弹窗、设置、存储和浏览器分别在独立的模拟器上运行。每组保留自身的升级数据，单组失败不会取消其余任务。选中多个专项时会执行所选各组。网页对照与 APK 使用同一份 Flutter Web，源文件、帮助、脚本和 Flutter 版本相同时复用网页构建缓存。

设备报告汇总在 Actions 摘要和 android-comparison 工件，包含失败、缺失截图及差异。运行器异常时可在同一次运行里重跑失败的设备任务，在工件保留期内复用原 APK。测试备份和调试签名密钥只留在临时设备或运行器上。
