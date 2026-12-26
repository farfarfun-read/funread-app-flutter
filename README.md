# FunRead Flutter

目标是完整复现 [FunRead Android v1.3.1](https://github.com/farfarfun-read/funread-app/tree/2c7cffdb9b13eb72d2b86d6cf8dc6adfc5c13e2c)。应用在本机运行，保留离线阅读和可选的局域网服务。

- `android/` 来自原版提交 `2c7cffdb9b13eb72d2b86d6cf8dc6adfc5c13e2c` 的 Git 跟踪文件，保留 Android 宿主和待替换的原版实现。原项目版权声明和 GPL-3.0 许可继续适用。
- [复现清单](docs/parity.md) 记录基准清点出的 497 个检查项，包含交叉项及综合流程。只有通过新旧版本对照并记录证据才勾选。新增发现单独记录，原生保留部分不计入已迁移。
- [迁移记录](docs/progress.md) 记录每次变更的范围、验证与遗留项。
- [三层架构与迁移缺口](docs/architecture.md) 记录 Client、业务 API 和技术核心的职责、状态及回退路径。

## 局域网阅读

GitHub Actions 构建的调试 APK 同时打包从源码构建的兼容版 Vue 和 Flutter Web。启动应用的 Web 服务后，可从同一局域网访问服务地址下的 `/flutter/`，兼容版路径为 `/vue/`。Flutter 版的 CanvasKit、中文字体、表情字体、主题纹理和源表单配置随包提供。网页仍需能连到设备服务。原版随包网页在当前 Chrome 对照环境中有启动白屏问题，兼容版已修复。Flutter 页面仍在做交互与截图对照。

## 验证

提交触发 [GitHub Actions](https://github.com/farfarfun-read/funread-app-flutter/actions/workflows/verify.yml)，由运行器安装工具、运行 Rust 和 Flutter 测试、构建 Android 调试包并检查两种 ARM 架构的动态库。本地只编辑源代码和提交。编译、测试、打包均在 GitHub Actions 执行。调试包使用独立的 .debug 应用 ID。

默认 Android 构建面向 API 24 及以上。书架、搜索、目录、书签、缓存、正文编辑、漫画、有声书及部分设置等页面已接入 Flutter。Rust 处理目录、搜索、进度、排版和预取等规则。Android 仍承担 Room、部分网络与脚本处理、WebView、音频及系统接入，详细范围见迁移记录。API 21–23 保留单独的 `-Plegacy` 原生构建，未完成 Flutter 迁移。
