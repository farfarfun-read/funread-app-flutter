# FunRead Reader

趣读独立应用，目标是完整复现 [FunRead Android v1.3.1](https://github.com/farfarfun-read/funread-android/tree/2c7cffdb9b13eb72d2b86d6cf8dc6adfc5c13e2c)。沿用原项目版权声明与 GPL-3.0 许可。

应用代码使用 Flutter 和 Rust，支持 Android 7.0（API 24）及以上。Android 目录保留构建配置、权限、启动图标和离线资源。Flutter 插件自带 Android 实现，构建 Android 包仍需 JDK、Gradle、SDK 与 NDK。

## 升级提示

Flutter v.0.0.5 会校验原仓库地址。下一个正式版发布后，请从 [funread-reader 发布页](https://github.com/farfarfun-read/funread-reader/releases/latest) 手动下载对应架构的 APK，备份书库后覆盖安装。请保留现有应用和数据。原生 Android 版仍在 [funread-android](https://github.com/farfarfun-read/funread-android/releases/latest) 更新。

## 获取源码

离线阅读器由三个同级仓库组成。通过 [funread-dev](https://github.com/farfarfun-read/funread-dev) 的 `migration/book-cover` 分支获取相互匹配的版本。

```bash
git clone -b migration/book-cover https://github.com/farfarfun-read/funread-dev.git
cd funread-dev
git submodule update --init -- apps/funread-app-core apps/funread-app-engine apps/funread-reader
```

Flutter 的 `api.rev` 固定 [嵌入式 Rust API](https://github.com/farfarfun-read/funread-app-engine)，API 的 `core.rev` 固定 [Rust 核心库](https://github.com/farfarfun-read/funread-app-core)。应用只通过 API 访问书库和技术核心。各仓更新后，由集成仓记录对应的提交。

## 当前进度

从桌面直接进入 Flutter 书架。主要路径包括导入、网络来源、阅读、漫画、有声书、订阅、规则、备份与 WebDAV。详情见[架构](docs/architecture.md)和[迁移记录](docs/progress.md)。书源支持分组搜索、脚本调试和 HTTPS 登录。阅读器支持选区查词、书签、朗读、滚动及拟真翻页。复杂站点、不同设备上的后台播放和原版排版差异仍需单独验证。

[独立客户端入口对照](docs/pages.md)覆盖原版 45 个入口。[原版对照清单](docs/parity.md)保留旧宿主的验证证据，独立版本的各项行为仍需单独验收。

在「订阅 → 更多选项 → 新建视频源」填写列表地址、列表规则、标题和链接，按需添加简介和封面。链接能直接播放时，留空「播放」中的规则。如果链接指向详情页，填写提取播放地址的规则，例如 `video@src`、`source@src` 或 `$.data.url`。无需写播放器页面。也可通过「网络导入」添加[公开短片示例](https://raw.githubusercontent.com/farfarfun-read/funread-reader/migration/book-cover/docs/video-source.json)。导出的 JSON 在 `ruleContent` 开头保留 `@video:` 标记，仅 Flutter 版识别。

视频详情页支持暂停、拖动和全屏。完整接收且允许缓存的公开文件最多保留 24 小时，总量上限 512 MiB，可在详情单独删除或通过设置清理。HLS、DASH 仅在线播放。重播时列表、详情页和临时播放地址可能仍需联网。

书源和订阅源支持 HTTP、HTTPS 和系统路由可达的本机、内网、VPN 地址。无需开启局域网 Web 服务。只导入可信来源，规则可向内网发请求，HTTP 内容也可能被读取或修改。应用保存的登录会话和登录表单限同源 HTTPS，WebDAV 和在线朗读仍要求 HTTPS。

## 局域网阅读

在「我的」中开启局域网 Web 服务。在同一可信网络访问显示的地址，输入连接码或扫描配对二维码。默认离开该页面时服务关闭。允许通知并勾选“离开此页后继续运行”后，可从“我的”返回关闭。与离线下载共用前台数据传输通知，清除应用任务后不自动重启。网页使用 HTTP 明文传输，已配对的设备可读写书架、来源、进度和规则。只向可信设备提供配对信息。

Android 包与浏览器对照共用一份 Flutter Web 产物。CanvasKit、中文与表情字体、表单和帮助文档随包提供。

## Android 打包与验证

编译、打包和测试在 [GitHub Actions](https://github.com/farfarfun-read/funread-reader/actions/workflows/verify.yml) 进行。Core 和 API 各自运行 Rust 格式、Clippy 和单元测试。Flutter 的 Verify 负责界面、真实 API、浏览器对照和 Android 验证。

| 场景 | APK 产物 | 设备验证 |
| --- | --- | --- |
| 日常开发 | 单独的 `arm64-v8a` 调试包 | 安装该包，检查启动、导航、配对、局域网传书、阅读和重启 |
| 手动勾选 `release_apks` | 同一次 Gradle 构建生成三份独立的未签名 Release 包 | 仅给 `arm64-v8a` 的测试副本临时签名并安装，保留未签名产物 |
| 在默认分支手动勾选 `hourly_release` | 按本次 Verify 运行序号生成 `hourly-序号`，使用 Flutter 的生产签名 | 与正式发布共用测试、验包、模拟器和浏览器检查 |
| 手动填写 `publish_tag` 或发布 GitHub Release | `funread-arm64-v8a.apk`、`funread-armeabi-v7a.apk`、`funread-x86_64.apk` 和 `SHA256SUMS.txt` | 验证 ARM64 和浏览器，成功后才签名并附加到该版本 |

从 v.0.0.2 起，趣读 Flutter 使用独立包名 `com.farfarfun.funread.flutter`，可与原版或 Flutter v.0.0.1 共存。无需卸载旧版。两个应用的数据相互独立，可通过本地 ZIP 备份恢复书架，本地书籍文件需另行导入。

现代安卓手机通常选择 `arm64-v8a`。`armeabi-v7a` 供 32 位 ARM 设备使用，`x86_64` 供对应架构的设备使用。后两种只在 Release 构建中检查分包及原生库，不运行设备测试。正式发布依赖仓库的 `RELEASE_KEYSTORE_BASE64`、`RELEASE_STORE_PASSWORD`、`RELEASE_KEY_ALIAS` 和 `RELEASE_KEY_PASSWORD`，缺少签名配置时不会上传 APK。

手动发布时只填写 `publish_tag`，保留设备检查，发布说明放在同一提交的 `docs/releases/<标签>.md`。所有检查通过后才创建带安装包的 GitHub Release。

小时版使用触发时的默认分支提交。每次重新发起 Verify 都分配新的 Android 版本号，便于覆盖安装。正式版和小时版合计保留最近 12 个已发布的 Release，按发布时间排序。上传后逐个核对三份 APK 和 SHA256SUMS.txt 的 SHA-256，核对成功才删除更早的 Release 及其附件。草稿不计入，Git 标签保留。仓库没有启用定时触发。

`core_only` 单独执行 Flutter 分析和包含真实 API 的测试，`refresh_packages` 更新移动端和网页依赖锁文件。只修订设备脚本时，`device_apk_run` 可指定同分支通过验包的运行编号。复跑前会核对应用代码和资源未变更。设备报告包含截图和日志。常规回放在 Android 15 模拟器上使用 ARM64 二进制翻译，`compat_check` 单独使用 Android 7.0 与 x86_64 Release 包检查最低版本。真机表现需要单独验证。

## 关于 farfarfun-read

https://github.com/farfarfun-read
