# FunRead v1.3.1 前后端复现评估与验收清单

复现基准为 `funread-android` 的 `2c7cffd`，范围含独立离线 Android 客户端、设备内业务和存储、局域网服务、随包发布的 Vue 网页及 Android 系统集成。对照项目为 `funread-client` 的 `841cf92` 和 `funread` 的 `1fffd10`。独立服务器 `funread-server` 与管理台 `funread-admin` 不属于该 APK 的运行依赖。

**结论**　可分步将设备内业务迁往 Rust，将界面迁往 Flutter。保留原版作为比较基准，在相同输入、设备和环境下逐项核对。现有证据不足以承诺任意设备、任意自定义脚本、所有历史数据和所有绘制帧均等价。下文逐项记录样本证据，未完成全部状态对照的项目保持未勾选。保留旧实现时可验证产品表现，仍须单独记录尚未迁移的实现。

## 当前独立版与参考实现

本清单保留旧宿主的历史对照记录。当前客户端为 `funread-app-flutter`，入口映射见[页面实现](pages.md)，独立版设备结果按提交列于[迁移记录](progress.md)。下文中涉及原包覆盖升级、JNI、Rhino、Room 写入或 Vue 随包发布的历史结果，均需按独立版实现重新核验。

| 方面 | 原版与现有实现 | 决策 |
|---|---|---|
| 安装和数据迁移 | 原版最低 API 21，独立版最低 API 24，CI 锁定 Flutter 3.47.7 | 两个包使用独立 UID 和私有目录。分别验证同机共存、原版 ZIP 导入、反向恢复及 Flutter 自身升级。原版私有文件不能跨包直接读取。 |
| 首页与阅读器 | 原版为书架、发现、订阅、我的，发现和订阅可隐藏。Flutter 客户端有主页并走 `AuthGate`，翻页选项缺仿真 | 仅复用经比对的图标、主题、控件。按原版录制导航、手势、文字排版和异常状态 |
| 书源引擎 | 原版使用 Rhino、Jsoup 1.16.2 和登录缓存。独立版用 Dart 请求和解析文档，Rust 执行规则及受限 QuickJS 脚本 | 用相同输入对照请求、结果、登录状态和错误。逐项核对需授权的脚本能力和不支持的桥接方法。 |
| 数据 | `AppDatabase.kt` 使用 Room 75。`PreferKey.kt` 有 182 个字符串常量，其中 40 个标识符和存储键不同 | 验证 SQLite、偏好、配置文件、缓存、URI 授权、历史备份。逐项检查真实存储键与默认值 |
| 网络协作 | `WebService.kt` 默认 HTTP 端口 1122，WS 使用 HTTP 端口加 1。`api.md` 中的 1234 为示例 | 按实际代码和运行结果验证路由、端口配置、来源检查、响应和副作用。网页也要验收 |

参考 [Flutter 3.47.7 的 Android 配置](https://github.com/flutter/flutter/blob/3.47.7/packages/flutter_tools/gradle/src/main/kotlin/FlutterExtension.kt) 和 [Flutter 支持平台](https://docs.flutter.dev/reference/supported-platforms)。

**脚本样本**　只读扫描 `funread-pipeline/hubs/cache` 下最大的 JSON 快照，SHA-256 前 12 位为 `63c9637f0e76`。8,134 条含非空字符串 `bookSourceUrl` 的对象按原始地址合并为 4,729 组。检查规则、搜索和发现地址、请求头、登录、JS 库、封面解码和书籍 URL 匹配字段。同一地址任一版本出现即计入。2,060 组含 `@js:` 或 `<js>`，788 组含 `java.方法名(`，343 组含 WebView 启用配置。各组可重叠。未执行书源，无法据此计算可用率或迁移失败率。

## 验收方法

1. 用同一份脱敏数据和录制响应分别驱动原版与新版。控制系统、屏幕、字体、语言、缩放、时钟、随机输入和 WebView 版本。对原版自身先重复采样，识别动态内容。无法复现的差异保持待核实。
2. 每项保留基准版本、设备与输入、原版预期、新版实际、差异证据、是否仍走旧实现。每种状态、每类输入均需单独记录。仅在相应验证均通过后勾选。任何未覆盖、未解释或已知差异都不能标成 100%。
3. 前端逐屏比较像素、文字、触控区域、无障碍树和状态变化，动画按相同手势轨迹及时间点比对。后端比较输出、错误、顺序和持久化副作用。加密数据分别验证随机性及相互解密。记录启动、翻页延迟、长章内存、耗电和后台存活情况。
4. 守住离线能力与安全边界。保留沙箱和来源限制，使用隔离数据验证，避免重复提交真实写请求。保留原始数据副本及恢复路径，数据库同一时刻只有一个写入方。

## 首轮优先验证的完整流程

[b77b59fb 断网覆盖升级](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/51914007847/job/160509260815) 在 API 35 上通过原版初装、重启、热启和升级回放。第 2 页从正文“第5段”开始，计入章标题后排版段号为 6，页内偏移 0，章内 UTF-16 位置 205。四份排版坐标报告一致。漫画关闭后重新打开，读取的章内图片索引为 1。有声书在新服务器启动前重开，数据库、播放器毫秒位置与原版停播记录一致，界面显示相应的分钟和秒数。仅验证该样本的断网续读。该批正文页仍有整屏色差，未通过视觉验收。

[12a16fd0 设备回放](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/51917055585/job/160518971865) 在调整 Flutter 宿主焦点高亮后，续读页像素差异由 204268/204800 降至 17770/204800，范围缩小至正文和页脚。文件管理由 204153 降至 26030，墨水屏漫画由 204232 降至 32009。有声书界面仍有 174770 个像素不同，背景模糊、图标和文字绘制仍需校准。

[a17d30e 完整升级对照](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49489055050) 通过了原版初次、重启、热启和覆盖升级回放，包含书源缓存、WebDAV 进度读取、Room 迁移及漫画菜单切图。漫画原图和滤镜图各 0/204800 个像素不同，菜单有 1501 个像素不同。两处加书弹窗上下边界均为 223 至 391。该轮早于书源删除确认及插图计算迁移。

[6698cb3 阅读回放](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49490519977) 四轮均通过。续读页面无像素差异，浏览器选择的返回、拒绝、接受和章节跳转的返回、拒绝均通过。浏览器选择和章节提示仍分别有 74456 和 70518 个像素不同，浏览器提示在升级后多换一行。

[9ba349c 阅读专项](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49487599087) 通过模拟器回环 WebDAV 服务和合成凭据，调用正文与漫画的进度同步入口。原版初次、重启、热启和覆盖升级四轮中，六次已授权读取均使用相同进度文件名。远端位置相同时回调同步成功，同章领先或下一章从零开始时通知有新进度。未确认前本地位置不动，也未写入服务器。四份报告相同。原版另有阅读菜单的 NO 大小写断言失败，修正后仍需独立重跑。真实联网写回未验证。

[4c67d4b 书源专项](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49486623406) 四轮均通过。外部书籍链接取消后退出导入，RSS 网页脚本触发加书后取消仍停在原文章。未新增书籍或搜索记录。后台缓存保留已有正文，最后一个页面关闭后完成新章写入，服务、通知和队列全部清理。跨进程与覆盖升级后可回读。弹窗像素和动画仍需校准。

[3ac6645 阅读器回放](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49478795397) 在 API 35 原版重启、热启与覆盖升级阶段对比仿真翻页几何。三种尺寸、四个角、每角 64 个触点，共 768 组。修正后的触点、触点到页角距离和八个贝塞尔点共 19 个浮点值，按 Float.toBits 对照一致。续读页差异 0/204800。该回放早于反射矩阵迁移，未比较逐帧动画、阴影和实际绘制时间。原版阅读器仍提供 Android 画布。

[83fa3e6 的 API 35 对照](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49295287640) 中，漫画原图、滤镜图四轮的整屏差异均为 0/204800。续读页原版重启、热启、升级的选区记录各 1,783 字节，拖选、跨行、表情、复制、书签及边界结果一致。漫画和正文仍用 Android 绘制。词典首张截图正文深色像素为 0，稍后截图为 5,207，原版为 4,681，首屏检查失败。朗读引擎编辑和书签编辑的截图也仍有差异。

[77a54e9 的 API 35 对照](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49202272242) 在原版三轮和升级版一轮中，五章 TXT、两个 EPUB 文件名和其中第 1、2、4 章的 HTML 内容一致。导出由原服务发起，未比较 ZIP 元数据和时间戳。应用和崩溃日志可读，选词后自动加载首项、过滤禁用词典、切换至第二项 CSS 规则成功。字典列表 11952、选词弹窗 25406、崩溃日志 32937 像素存在差异，后两项含背景的关于页。仍需校准样式、复杂 HTML 和交互。

[1bfd82e 的 API 35 对照](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49197940372) 在原版三轮与升级版一轮核对相同的离线书源。动态页号进入搜索地址，详情得到目录地址，目录第二页回链后停止，正文第二页遇下一章停止，六次请求头一致，正文和缓存回读一致。对默认与显式 UTF-8 表单、含空格和已有转义的查询串做了回环比对。未覆盖真实站点登录、取消和并发。

同次回放中，缓存管理页显示 2/3 和 0/7，字典列表从空白恢复显示，改名后正文规则、禁用和排序保持。缓存和字典页分别仍有 8053 和 20391 个像素不同。正文第二页在该样本中无像素差异，仍由 Android 绘制。

- [ ] 原版导入书源，执行登录、搜索、详情、翻页目录、正文与换源。固定响应后比较请求、变量、Cookie、缓存、并发、取消、错误、解析及净化结果。覆盖 CSS、XPath、JSONPath、Java 正则、Rhino、WebView 以及规则组合。
- [ ] 同一章节分别用中文排版和系统排版，覆盖中英文标点、扩展汉字、表情、段落缩进、插图、横屏双页和自定义字体。逐行比较首尾字符和坐标，逐页比较选区、书签、朗读高亮和重启位置。覆盖仿真、覆盖、滑动、滚动、无动画以及取消翻页。
- [x] 直接覆盖升级带真实历史结构的测试安装，断网后开书。`durChapterPos` 分别按文本 UTF-16 位置及段落边界、漫画章内图片索引、音频毫秒核对。纯文本 `甲😀` 在 Kotlin 中长度为 3，在 Rust 中 UTF-8 长度为 7 字节，按 Unicode 标量计数为 2。
- [ ] 新旧版双向恢复 ZIP，覆盖旧加密字段及 v2、错误密码、损坏文件和恢复中断。验证 WebDAV 的文件名、冲突处理及进度回写。不要以恢复 ZIP 代替原地升级测试。
- [ ] 使用原版内嵌网页驱动新版服务，验证传书、编辑书源、调试、搜索、阅读及进度回写。迁移网页时反向验证。保留旧 Vue 页面须标注前端实现尚未全部替换。

## 其他必测流程

- [ ] 本地文件覆盖 TXT 多编码与目录规则、EPUB 资源、PDF 逐页图像、MOBI/AZW3、UMD、压缩包、失效 URI、重新授权、导入去重和断网缓存。
- [ ] RSS 订阅、文章、排序、已读与收藏，规则订阅、字典、净化、书源管理和调试。比较重复标题处理、重新分段、简繁转换、替换顺序及超时后的规则状态。
- [ ] 系统 TTS、HTTP TTS 和有声书，覆盖耳机按键、通知和锁屏控制、音频焦点、熄屏、临时断网、应用进程回收、恢复和停止。
- [ ] 书架分组、筛选、排序、批量操作、阅读记录、多语言、深色主题、字体与背景、九宫格点击区、音量键、系统返回、分享、文件关联、二维码及外部导入的确认与拒绝。
- [x] 逐版核对旧库支持范围。原版 1–9 有破坏性迁移配置。历史测试见下文。当前目标仅打开 v1.3.1 的第 75 版结构，更早的数据库拒绝打开并保留原数据，已通过 [API 35 合成库验证](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/51989435332/job/160747068633)。
- [ ] 运行现有规则与安全回归、迁移与 UMD 测试。补齐界面图像与操作回放、服务生命周期、协议录制和真实安装包升级验证。

## 迁移与验收范围

独立版按 ABI 构建。设备对照使用校验过的 v1.3.1 APK，网页对照使用原版 Vue 参考站。应用内置 Flutter Web 页面，Rust 提供 SQLite 75、事务和局域网服务，Flutter 负责页面、排版、网络请求与插件交互。具体分工见[架构说明](architecture.md)。勾选只表示对应版本和样本已对照，未勾选的范围也可能已有实现或部分验证。

以下从源码提取静态检查项。Activity 包含启动入口和权限组件，文件名可能对应基类。动态视图、对话框内部状态、第三方组件和条件分支需结合运行记录补齐。


## Android Activity 声明（45）

按应用 Manifest 列出显式属性。验证入口、返回栈、冷启动、授权拒绝、旋转和恢复。

- [ ] `.ui.welcome.WelcomeActivity` `exported=true`
- [ ] `.ui.welcome.Launcher1` `exported=true` `enabled=false`
- [ ] `.ui.main.MainActivity` `exported=false` `launchMode=singleTask`
- [ ] `.ui.book.read.ReadBookActivity` `exported=true` `launchMode=singleTask`
- [ ] `.ui.book.manga.ReadMangaActivity` `exported=false` `launchMode=singleTask`
- [ ] `.ui.book.info.BookInfoActivity` `launchMode=singleTop`
- [ ] `.ui.book.info.edit.BookInfoEditActivity` `launchMode=singleTask`
- [ ] `com.farfarfun.funread.ui.book.audio.AudioPlayActivity` `launchMode=singleTask`
- [ ] `com.farfarfun.funread.lib.permission.PermissionActivity`
- [ ] `.ui.qrcode.QrCodeActivity` `launchMode=singleTask`
- [ ] `.ui.rss.subscription.RuleSubActivity` `launchMode=singleTask`
- [ ] `.ui.book.source.edit.BookSourceEditActivity` `launchMode=singleTask`
- [ ] `.ui.rss.source.edit.RssSourceEditActivity` `launchMode=singleTask`
- [ ] `.ui.replace.edit.ReplaceEditActivity` `launchMode=singleTask`
- [ ] `.ui.config.ConfigActivity` `launchMode=standard`
- [ ] `.ui.book.search.SearchActivity` `launchMode=standard`
- [ ] `.ui.about.AboutActivity` `launchMode=singleTask`
- [ ] `.ui.book.source.manage.BookSourceActivity` `launchMode=singleTop`
- [ ] `.ui.rss.source.manage.RssSourceActivity` `launchMode=singleTop`
- [ ] `.ui.book.toc.rule.TxtTocRuleActivity` `launchMode=singleTop`
- [ ] `.ui.replace.ReplaceRuleActivity` `launchMode=singleTop`
- [ ] `.ui.book.manage.BookshelfManageActivity` `launchMode=singleTop`
- [ ] `.ui.book.source.debug.BookSourceDebugActivity` `launchMode=singleTop`
- [ ] `.ui.book.toc.TocActivity` `launchMode=singleTop`
- [ ] `.ui.book.searchContent.SearchContentActivity` `launchMode=singleTop`
- [ ] `.ui.rss.article.RssSortActivity` `launchMode=singleTop`
- [ ] `.ui.rss.read.ReadRssActivity` `launchMode=singleTop`
- [ ] `.ui.book.import.local.ImportBookActivity` `launchMode=singleTop`
- [ ] `.ui.book.import.remote.RemoteBookActivity` `launchMode=singleTop`
- [ ] `.ui.book.explore.ExploreShowActivity` `launchMode=singleTop`
- [ ] `.ui.rss.source.debug.RssSourceDebugActivity` `launchMode=singleTop`
- [ ] `.ui.rss.favorites.RssFavoritesActivity` `launchMode=singleTop`
- [ ] `.ui.book.bookmark.AllBookmarkActivity` `launchMode=singleTop`
- [ ] `.ui.book.cache.CacheActivity` `launchMode=singleTop`
- [ ] `.ui.browser.WebViewActivity` `launchMode=standard`
- [ ] `com.farfarfun.funread.ui.login.SourceLoginActivity`
- [ ] `.ui.about.ReadRecordActivity`
- [ ] `.ui.dict.rule.DictRuleActivity`
- [ ] `.ui.file.FileManageActivity`
- [ ] `.ui.file.HandleFileActivity`
- [ ] `.receiver.SharedReceiverActivity` `exported=true`
- [ ] `.ui.association.OnLineImportActivity` `exported=true`
- [ ] `.ui.association.VerificationCodeActivity`
- [ ] `.ui.association.OpenUrlConfirmActivity`
- [ ] `.ui.association.FileAssociationActivity` `exported=true` `launchMode=singleTop`

## 后台服务（9）

验证启动条件、通知、取消、重试、无前台界面时的行为以及回收。

[1b35360e 缓存服务回放](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/51893397220/job/160443877361) 在 API 35 的四轮服务登记和书源报告一致。验证了本地书不启动，已缓存内容和卷名跳过，前台通知取消后保留旧正文，再次下载和空响应重试。最后一个页面关闭后下载完成，服务停止、通知和队列清空，下一进程及覆盖升级后能读回。未模拟下载中强杀进程。

- [ ] `.service.CheckSourceService` `foregroundServiceType=dataSync`
- [x] `.service.CacheBookService` `foregroundServiceType=dataSync`
- [ ] `.service.ExportBookService` `foregroundServiceType=dataSync`
- [ ] `.service.WebService` `foregroundServiceType=dataSync`
- [ ] `.service.WebTileService` `exported=true` `permission=android.permission.BIND_QUICK_SETTINGS_TILE`
- [ ] `.service.TTSReadAloudService` `foregroundServiceType=mediaPlayback`
- [ ] `.service.HttpReadAloudService` `foregroundServiceType=mediaPlayback`
- [ ] `.service.AudioPlayService` `foregroundServiceType=mediaPlayback`
- [ ] `.service.DownloadService` `foregroundServiceType=dataSync`

## 接收器与 Provider（4）

检查权限、导出范围和数据访问边界。

[1b35360e 复验](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/51893397220/job/160443877361) 已修复此前媒体键抬起时继续传递的回归。四轮 components 报告相同，缺少按键时后续接收器收到广播，播放暂停、上一首和下一首的按下和抬起均中止传递。

[9f94415 的 API 35 四轮系统组件对照](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49423051714) 中，原版、重启、热启与覆盖升级的 components 报告一致。三个 Provider 均启用且不导出，无读写权限声明，仅 FileProvider 允许临时授权。ReaderProvider 的 16 条内部路径另有对照。FileProvider 五个根目录都验证了文件名、MIME、大小、内容和另一 UID 的拒绝、只读授权、撤销，noBackup 路径被拒绝。Startup 的五项初始化元数据一致。均沿用 Android 组件。媒体按键和九个服务在这轮只检查了注册信息。

[b520b6c 的 API 35 四轮广播对照](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49428332449) 中，接收器启用、导出、无权限声明，四份 components 报告相同。给包内发送有序广播，缺少 KeyEvent 时低优先级接收器收到广播。播放暂停、上一首和下一首各自按下和松开的六次广播都被中断。此项覆盖 Manifest 接收与广播传播边界，Android 负责接收和中断，Rust 选择动作。音频、朗读服务和真实蓝牙设备另验。

- [x] `.receiver.MediaButtonReceiver` `exported=true`
- [x] `.api.ReaderProvider` `exported=false` `enabled=true`
- [x] `androidx.core.content.FileProvider` `exported=false`
- [x] `androidx.startup.InitializationProvider` `exported=false`

## UI 目录的 Fragment 文件（17）

按文件名后缀提取。验证触发条件、内容、各类操作、取消和重新打开后的状态。

- [ ] `ui/about/AboutFragment.kt`
- [ ] `ui/book/toc/BookmarkFragment.kt`
- [ ] `ui/book/toc/ChapterListFragment.kt`
- [ ] `ui/config/BackupConfigFragment.kt`
- [ ] `ui/config/CoverConfigFragment.kt`
- [ ] `ui/config/OtherConfigFragment.kt`
- [ ] `ui/config/ThemeConfigFragment.kt`
- [ ] `ui/config/WelcomeConfigFragment.kt`
- [ ] `ui/login/WebViewLoginFragment.kt`
- [ ] `ui/main/bookshelf/BaseBookshelfFragment.kt`
- [ ] `ui/main/bookshelf/style1/books/BooksFragment.kt`
- [ ] `ui/main/explore/ExploreFragment.kt`
- [ ] `ui/main/my/MyFragment.kt`
- [ ] `ui/main/rss/RssFragment.kt`
- [ ] `ui/qrcode/QrCodeFragment.kt`
- [ ] `ui/rss/article/RssArticlesFragment.kt`
- [ ] `ui/rss/favorites/RssFavoritesFragment.kt`

## UI 目录的 Dialog 文件（63）

按文件名后缀提取。验证触发条件、内容、各类操作、取消和重新打开后的状态。

- [ ] `ui/about/AppLogDialog.kt`
- [ ] `ui/about/CrashLogsDialog.kt`
- [ ] `ui/about/UpdateDialog.kt`
- [ ] `ui/association/AddToBookshelfDialog.kt`
- [ ] `ui/association/ImportBookSourceDialog.kt`
- [ ] `ui/association/ImportDictRuleDialog.kt`
- [ ] `ui/association/ImportHttpTtsDialog.kt`
- [ ] `ui/association/ImportReplaceRuleDialog.kt`
- [ ] `ui/association/ImportRssSourceDialog.kt`
- [ ] `ui/association/ImportThemeDialog.kt`
- [ ] `ui/association/ImportTxtTocRuleDialog.kt`
- [ ] `ui/association/OpenUrlConfirmDialog.kt`
- [ ] `ui/association/VerificationCodeDialog.kt`
- [ ] `ui/book/bookmark/BookmarkDialog.kt`
- [ ] `ui/book/changecover/ChangeCoverDialog.kt`
- [ ] `ui/book/changesource/ChangeBookSourceDialog.kt`
- [ ] `ui/book/changesource/ChangeChapterSourceDialog.kt`
- [ ] `ui/book/group/GroupEditDialog.kt`
- [ ] `ui/book/group/GroupManageDialog.kt`
- [ ] `ui/book/group/GroupSelectDialog.kt`
- [ ] `ui/book/import/remote/ServerConfigDialog.kt`
- [ ] `ui/book/import/remote/ServersDialog.kt`
- [ ] `ui/book/manage/SourcePickerDialog.kt`
- [ ] `ui/book/manga/config/MangaColorFilterDialog.kt`
- [ ] `ui/book/manga/config/MangaEpaperDialog.kt`
- [ ] `ui/book/manga/config/MangaFooterSettingDialog.kt`
- [ ] `ui/book/read/ContentEditDialog.kt`
- [ ] `ui/book/read/EffectiveReplacesDialog.kt`
- [ ] `ui/book/read/config/AutoReadDialog.kt`
- [ ] `ui/book/read/config/BgTextConfigDialog.kt`
- [ ] `ui/book/read/config/ClickActionConfigDialog.kt`
- [ ] `ui/book/read/config/HttpTtsEditDialog.kt`
- [ ] `ui/book/read/config/MoreConfigDialog.kt`
- [ ] `ui/book/read/config/PaddingConfigDialog.kt`
- [ ] `ui/book/read/config/PageKeyDialog.kt`
- [ ] `ui/book/read/config/ReadAloudConfigDialog.kt`
- [ ] `ui/book/read/config/ReadAloudDialog.kt`
- [ ] `ui/book/read/config/ReadStyleDialog.kt`
- [ ] `ui/book/read/config/SpeakEngineDialog.kt`
- [ ] `ui/book/read/config/TipConfigDialog.kt`
- [ ] `ui/book/search/SearchScopeDialog.kt`
- [ ] `ui/book/source/manage/GroupManageDialog.kt`
- [ ] `ui/book/toc/rule/TxtTocRuleDialog.kt`
- [ ] `ui/book/toc/rule/TxtTocRuleEditDialog.kt`
- [ ] `ui/config/CoverRuleConfigDialog.kt`
- [ ] `ui/config/ThemeListDialog.kt`
- [ ] `ui/dict/DictDialog.kt`
- [ ] `ui/dict/rule/DictRuleEditDialog.kt`
- [ ] `ui/file/FilePickerDialog.kt`
- [ ] `ui/font/FontSelectDialog.kt`
- [ ] `ui/login/SourceLoginDialog.kt`
- [ ] `ui/replace/GroupManageDialog.kt`
- [ ] `ui/rss/article/ReadRecordDialog.kt`
- [ ] `ui/rss/favorites/RssFavoritesDialog.kt`
- [ ] `ui/rss/source/manage/GroupManageDialog.kt`
- [ ] `ui/widget/dialog/CodeDialog.kt`
- [ ] `ui/widget/dialog/PhotoDialog.kt`
- [ ] `ui/widget/dialog/TextDialog.kt`
- [ ] `ui/widget/dialog/TextListDialog.kt`
- [ ] `ui/widget/dialog/UrlOptionDialog.kt`
- [ ] `ui/widget/dialog/VariableDialog.kt`
- [ ] `ui/widget/dialog/WaitDialog.kt`
- [ ] `ui/widget/number/NumberPickerDialog.kt`

## 浏览器页面（4）

验证内嵌 Web 项目的哈希路由和对应页面。

[ccc98da1 的独立 Chrome 对照](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/51888178249) 与 [0de3d868 的设备交叉回放](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/51887157291/job/160424188946) 均通过。两次使用相同的应用源码，后者之后只改动了网页回放输入步骤。Chrome 对照覆盖两种宽度的移动书架、章节和目录、两类源编辑与保存失败后重试、离线帮助及上传。首次加载原版 Vue 仍白屏。延迟 Pinia 初始化的诊断副本和固定 Vue 参考版在五个桌面场景的差异均为 0。Flutter 书架、夜间、章节、书源和 RSS 源截图仍分别有 14148、14846、7106、48124 和 40575 个像素不同。API 35 回放在原版和升级版中完成了搜索、调试、批量推送、章节进度和上传，升级版从 APK 自带网页启动。

[098ce0a 的双向设备回放](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49473578514) 在 API 35 飞行模式下通过，原版和覆盖升级版均未重试。Flutter 与 Vue 诊断副本通过设备 HTTP、WebSocket 完成书源和订阅源调试、两条源中仅一条保存成功、重新拉取和 Room 检查、搜索、章节与进度回写。原 HTML 和 Flutter 传入的 TXT 字节及入库记录通过检查。原版 APK 无 Flutter 静态文件，由测试机提供这些文件。原 Vue 直接启动仍白屏，诊断副本仅在测试中延迟 Pinia 初始化。该次回放早于 Rust 写入字段校验迁移。

[Flutter Web 四路由](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49454097086) 在 1366×900 Chrome 回放中通过书架、夜间、连续阅读、目录、字体切换、图片、WebSocket 搜索及两类源导入、编辑、筛选、下载和删除。窄屏另验 390×844 目录切章。对照原版延迟初始化的诊断副本，书架、夜间、阅读、书源、订阅源分别仍有 21559、27823、21899、99787、84394 个像素不同。

[原版和覆盖升级版交叉回放](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49455604506) 在两次安装中均从 Flutter 页保存夜间设置、打开两章离线缓存、翻到第二章，通过 Vue 诊断副本重开并前后切章，最后核对 Room 索引、位置、标题和时间。原版安装由主机提供 Flutter 静态文件，升级后改用 APK 内的文件。两次安装均保留未修改 Vue 的启动错误截图。这组回放未覆盖书源调试和传书。

[双客户端设备回放](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49463853377) 的升级版阶段已通过。Flutter 与 Vue 诊断副本各向 APK 保存书源和订阅源、核对调试请求和结束帧、搜索结果与 Room 写入，确认替换书源时清除旧搜索记录。原 HTML 和 Flutter 各上传一份带 BOM、表情和 CRLF 的 TXT，核对设备文件字节和书架记录。该轮原版 APK 阶段首次保存书源成功，随后等待调试连接超时，整体仍失败。

[离线设备联调](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49451657268) 在 API 35 飞行模式模拟器安装 APK，Chrome 经 adb 端口转发访问应用内 HTTP 服务的 /flutter/。初始无配置、空书架、保存夜间模式、重载、从书架打开两章缓存、翻章及进度回写通过，设备端直接检查 Room 的章节号、标题、偏移和时间。此用例不使用模拟 HTTP 响应。旧 /vue/ 入口、设备端 NanoHTTPD 和 Room 仍保留。

[Chrome 回放 d9329fe](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49230311494) 使用 v1.3.1 和新仓库的随包网页。两版四个入口均在 `index-CXXNiQcN.js` 获取连接状态时抛出 `Cannot access 'Be' before initialization`，页面空白，未发出业务请求。另在两个测试副本中延迟读取 Pinia 连接状态，固定浏览器接口响应后，书架、夜间书架、章节、书源和订阅源的文字相同，1366×900 截图各有 0 个变化像素。诊断副本不能替代原始入口的可用性验收。

- [ ] `#/`
- [ ] `#/chapter`
- [ ] `#/bookSource`
- [ ] `#/rssSource`

## HTTP 业务路由（26）

[a6a2d56 Android 回放](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49169326081/job/151256199201) 补齐 multipart 上传、文件内容回读、刷新两章目录和缓存图片 PNG。原版三轮、升级一轮的 HTTP 报告一致，上传只用临时文件夹。此轮 Android 任务通过，独立核心任务在环境准备时失败，[同提交推送验证](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49169309280) 通过。

核对参数、上传、状态码、来源检查、错误及写入。JSON 响应检查 isSuccess、errorMsg、data，图片检查 PNG 内容。另测 OPTIONS 和静态资源。

[API 35 对照，a205ce4](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49166350851) 的原版三轮和升级版一轮 HTTP 报告一致。勾选范围包括单个及批量书源和订阅源写入、空名与缺参、特殊字符和列表排序、覆盖和删除、书架保存与进度、章节与缓存正文、净化规则、配置、84×112 PNG 封面。列表取合成记录比较，其余请求核对状态码、响应头和正文 SHA-256。另测外部 Origin、预检、首页和资源缺失。刷新、正文图和传书仅测错误输入。WebSocket 关闭帧和历史库在此轮失败，单独记录。服务端仍由原实现处理大部分请求。

- [x] `GET /getBookSource`
- [x] `GET /getBookSources`
- [x] `GET /getBookshelf`
- [x] `GET /getChapterList`
- [x] `GET /refreshToc`
- [x] `GET /getBookContent`
- [x] `GET /cover`
- [x] `GET /image`
- [x] `GET /getReadConfig`
- [x] `GET /getRssSource`
- [x] `GET /getRssSources`
- [x] `GET /getReplaceRules`
- [x] `POST /saveBookSource`
- [x] `POST /saveBookSources`
- [x] `POST /deleteBookSources`
- [x] `POST /saveBook`
- [x] `POST /deleteBook`
- [x] `POST /saveBookProgress`
- [x] `POST /addLocalBook`
- [x] `POST /saveReadConfig`
- [x] `POST /saveRssSource`
- [x] `POST /saveRssSources`
- [x] `POST /deleteRssSources`
- [x] `POST /saveReplaceRule`
- [x] `POST /deleteReplaceRule`
- [x] `POST /testReplaceRule`

## WebSocket 路由（3）

核对握手、消息格式、顺序、调试日志、取消、断开和重连。

[a6a2d56 安卓对照](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49169326081/job/151256199201) 通过三条路由的开场 ping、非法 JSON、空字段和拒绝外部 Origin。客户端在业务消息前应答 ping，核对正常关闭码与原因。早期客户端即时发送时两版均曾丢失关闭帧，仍需验证并发、成功调试、取消及重连。

[93acad2 模拟器报告](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49201039320) 中四次 sockets.txt 一致。两轮独立连接分别返回 spring 和 winter，校验了搜索结果与数据库。书源正文和 RSS 调试的开始、完成、原文过滤与正常关闭码通过。仍缺取消和并发逐帧顺序。该次整体因原版导出状态读取失败。

[b3197b8 的 API 35 原版三轮与升级一轮](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49318870050) 中，四轮设备测试均通过，三份 sockets.txt 差异为空。分别阻塞搜索、书源正文与 RSS 调试请求，验证另一连接能先完成搜索。客户端发送关闭帧后收到 1000 和 cancel，随后连接可再次完成搜索或调试。搜索取消后未写入对应的搜索记录。以下按样本勾选，报告只对比调试开始及完成标记，未对每条带时间戳的日志逐帧验收。服务仍依赖 Android、NanoWSD 和原版调试模型。

- [x] `/bookSourceDebug`
- [x] `/rssSourceDebug`
- [x] `/searchBook`

## ReaderProvider 路径（16）

[a6a2d56 Android 回放](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49169326081/job/151256199201) 补齐本地书成功刷新、两章目录和正文回读。

[658bbfc API 35 回放](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49192431422) 核对指定本地文件和缺省封面两种查询。原版三轮与升级版的状态、错误消息、位图字段名和 84×112 尺寸相同。报告排除进程私有的指针值。游标未提供可比较的像素流，封面绘制单独对照。

核对应用内部访问、查询参数和 Cursor，保持非导出。

[API 35 对照，87c010b](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49162241849) 使用原版三轮和覆盖升级一轮。验证非导出、未知路径、带空格及特殊字符的参数、游标行数、列名、类型、内容。书源和订阅源含单个与批量写入、重复地址替换、空名称、删除前后回读。书架含覆盖写入、进度回读、排序 -1 到 5，正文使用断网缓存并检查非法序号。仅比较测试记录，不导出其他书架数据。刷新目录仅有失败路径，封面未回放。控制器和数据层仍由 Android 执行。

- [x] `content://com.farfarfun.funread.readerProvider/bookSource/insert`
- [x] `content://com.farfarfun.funread.readerProvider/bookSources/insert`
- [x] `content://com.farfarfun.funread.readerProvider/bookSources/delete`
- [x] `content://com.farfarfun.funread.readerProvider/bookSource/query`
- [x] `content://com.farfarfun.funread.readerProvider/bookSources/query`
- [x] `content://com.farfarfun.funread.readerProvider/rssSource/insert`
- [x] `content://com.farfarfun.funread.readerProvider/rssSources/insert`
- [x] `content://com.farfarfun.funread.readerProvider/rssSources/delete`
- [x] `content://com.farfarfun.funread.readerProvider/rssSource/query`
- [x] `content://com.farfarfun.funread.readerProvider/rssSources/query`
- [x] `content://com.farfarfun.funread.readerProvider/book/insert`
- [x] `content://com.farfarfun.funread.readerProvider/books/query`
- [x] `content://com.farfarfun.funread.readerProvider/book/refreshToc/query`
- [x] `content://com.farfarfun.funread.readerProvider/book/chapter/query`
- [x] `content://com.farfarfun.funread.readerProvider/book/content/query`
- [x] `content://com.farfarfun.funread.readerProvider/book/cover/query`

## 在线导入分支（10）

[cbadc96 的 API 35 四轮回放](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49282900464) 通过了缺少参数、空值、无效地址、加载中取消和三种书源匹配。取消后搜索记录和书架均无新增。按站点、显式 origin 及详情正则找到的书均写入 SearchBook，打开详情，未直接加入书架。该作业另外报告升级版词典与 TXT 目录规则列表空白，这两页保持未验收。

在 [f09cf7f 的四轮离线回放](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49221441553) 中，原版三轮与升级一轮均执行完 [导入样本](../android/app/src/androidTest/java/com/farfarfun/funread/OfflineImports.kt)。核对七类预览、勾选和取消，书源重复状态、TXT 写入、三种旧链接、确认前零请求、自动识别及未知格式、排版 ZIP 导入和同名覆盖。各阶段单独收集失败，原版重复回放的选源、升级版长章编辑失败另计。勾选范围限于这些路径，尚未覆盖每种导入的全部存储结果和无效参数。

- [x] `/bookSource`
- [x] `/rssSource`
- [x] `/replaceRule`
- [x] `/textTocRule`
- [x] `/httpTTS`
- [x] `/dictRule`
- [x] `/theme`
- [x] `/readConfig`
- [x] `/addToBookshelf`
- [x] `/importonline`

## Room 75 数据表（21）

[API 35 合成库回放](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/51887157291/job/160424188737) 的两轮 Room 测试分别通过，原版和升级版的 78 条迁移报告逐行一致。1–9 版清库，10–74 版有 60 份导出结构保留书籍与进度。16、26、30、31、35 版迁移失败后用只读方式核对完整性、版本、表结构和进度，均未变化。另外 4 条相邻版本迁移链保留进度。此项只确认合成库的支持范围和失败回滚。该任务的媒体键及目录截图另有失败。

[a6a2d56 Android 回放](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49169326081/job/151256199201) 分别以原版和升级版核对 5 种失败的原库完整性、表结构和书籍进度，未改变原库。另按 25→26、29→30、29→31、34→35 先执行原迁移，再升至 75，4 条路径均保留进度。1–9 版清库风险依旧。

[原版和升级版的 1–74 版合成库对照](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49166350851) 发现 60 份导出结构可以带测试书籍与进度迁入 75。1–9 触发原版清库配置。16 缺少迁移路径。26 的 rssSources 已有 singleUrl，30 的 readRecord 缺少 androidId，31 缺少 epubChapters，35 的 book_sources 已有 loginUi。这四份导出结构在原版和升级版上均遇到相同 SQLite 错误，需与从相邻版本实际迁移的数据库区分。此项不计入 75 版表的通过数，不能据此保证历史用户数据无损。

逐项比较主键、字段类型、空值、约束、行内容、索引、排序及级联操作。另核对视图 `book_sources_part` 的查询结果。

[API 35 对照，87c010b](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49162241849) 在原版 75 库分别写入两行合成记录，核对原版、覆盖升级和新版新建库的表结构、字段类型及空值、索引、外键、实际行内容和视图。对全部 21 张表分别记录 DAO 读取结果，比较有序查询、无排序的按键读取、关联读取、缓存过期、重复写入、无效外键、级联及回滚。勾选范围仅为 75 版的存储兼容样本。仍由 Room 读写，旧版逐版本迁移单独验收。

- [x] `books`，主键 `bookUrl`，31 个字段
- [x] `book_groups`，主键 `groupId`，7 个字段
- [x] `book_sources`，主键 `bookSourceUrl`，30 个字段
- [x] `chapters`，主键 `url, bookUrl`，16 个字段
- [x] `replace_rules`，主键 `id`，13 个字段
- [x] `searchBooks`，主键 `bookUrl`，18 个字段
- [x] `search_keywords`，主键 `word`，3 个字段
- [x] `cookies`，主键 `url`，2 个字段
- [x] `rssSources`，主键 `sourceUrl`，35 个字段
- [x] `bookmarks`，主键 `time`，8 个字段
- [x] `rssArticles`，主键 `origin, link`，12 个字段
- [x] `rssReadRecords`，主键 `record`，4 个字段
- [x] `rssStars`，主键 `origin, link`，11 个字段
- [x] `txtTocRules`，主键 `id`，6 个字段
- [x] `readRecord`，主键 `deviceId, bookName`，4 个字段
- [x] `httpTTS`，主键 `id`，12 个字段
- [x] `caches`，主键 `key`，3 个字段
- [x] `ruleSubs`，主键 `id`，7 个字段
- [x] `dictRules`，主键 `name`，5 个字段
- [x] `keyboardAssists`，主键 `type, key`，4 个字段
- [x] `servers`，主键 `id`，5 个字段

## PreferKey 存储键（182）

仅列出源码中的键名，不读取任何用户设置值。括号内为与键名不同的源码标识符。检查类型、默认值、未设置状态、历史值、是否备份及恢复后行为。

[API 35 存储对照，04991b1](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49155268128/job/151211224799) 的 7 次 BackupParityTest 均通过，分别覆盖原版和新版写入、各自恢复、双向恢复和覆盖升级。九宫格 9 个整型键检查未设置时的区域默认值、逐项写入 -1 到 13、无菜单时恢复中间区域、删除、忽略恢复与完整恢复。自动翻页速度检查未设置时为 10、写入 1 到 120、忽略恢复为 46、完整恢复与升级为 117。相同流程验证了合成 WebDAV 密码、书签、书源及阅读位置样本。该任务的另一测试因通知权限提示遮挡弹窗失败，勾选范围仅限上述存储键，不覆盖界面、物理按键、页面动作或整个备份模块。

[API 35 存储对照，4a2c2f5](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49159055301/job/151223364059) 的原版与新版写入、各自恢复、双向恢复和覆盖升级全部通过。增加阅读与漫画样式、共享布局、系统栏、日夜封面、Wi-Fi 封面加载、默认封面、未读标记共 12 个键。检查未设置默认值、写入类型、忽略阅读和封面设置时的保留规则、恢复后实际配置对象和日夜封面显示开关。两个翻页键额外检查未设置状态、重复值、空白、前导零、重启和升级后实际按键匹配。此任务另有编辑页改名保存失败，未勾选编辑页。

[API 35 存储对照，6754416](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49162971482/job/151235963298) 的七个备份及升级阶段均通过。新增的 102 个键在 `PreferenceCases.kt` 中逐项列明存储名、类型、未设置时的值、非默认样本及 AppConfig 读取方法。检查旧版与新版写入、XML 包含情况、忽略分组、双向恢复、自恢复和覆盖升级。backupUri、defaultBookTreeUri、webDavDeviceName、bitmapCacheSize、audioPlayWakeLock 仅随安装保留，bookshelfLayout、showRss、threadCount 另测忽略恢复。总计验证 126 个键的存储行为，不涵盖具体 UI 或服务效果。该轮原版首轮 WebSocket 调试关闭帧失败，独立计入网络对照。

[API 35 存储对照，74f8635](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49323208133) 的七份 backup 报告均通过。新增 19 个阅读、搜索、显示、导入与服务键，其中 webServiceWakeLock 和 readAloudWakeLock 仅在覆盖升级后保留，另 17 个参与双向备份。累计 145 个键通过存储对照。该轮原版三次服务器编辑框的无障碍文本都包含合成密码，升级版隐藏密码。此差异单列，编辑框仍待验收。

[245a72a 的 API 35 覆盖升级与双向备份](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49344624670/job/151848963788) 中，七份 backup 报告均为 OK，补齐 32 个存储键，累计 177/182。原版与升级版分别检查浅色夜间背景被纠正为默认深色，正常持久化样本使用深色 #132435。日夜配置和主题模式另测恢复忽略分组。launcherIcon、defaultCover、defaultCoverDark 只验证覆盖升级保留。checkSource 在偏好中只保存摘要，超时和校验选项保存在缓存中。剩下 5 项是菜单操作或独立存储，需按其真实副作用核对。

同轮原版三次和升级版一次主流程、漫画、两轮 Room 报告均通过，导出、书源、Web、WebDAV、分享、归档、选区和位置等文本差异为空。正文与两张漫画整屏差异为 0/204800，仍由原版 Android 绘制。书源校验、本地导入和远端导入各有 30876、12326、10574 个不同像素，界面继续待验。

[b8a404c 的原版三轮与升级一轮](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49352986728/job/151879056612) 主流程、漫画、Room 和七份备份均通过，累计 179/182。恢复忽略项反复切换后核对 restoreIgnore.json、内存值及未知分组。上传规则验证取消、保存、回环 POST、JSON 及 ZIP 内文件名和内容、响应字段提取。两项均未生成同名偏好。仅验收这些操作与存储样本，弹窗截图分别仍有 163155 和 40135 个像素差异（每屏 204800）。文件操作菜单和手工路径窗口差异降至 2377 和 3275。

[5ef71a0 阅读与维护专项回放](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49380766782/job/151978509284) 中，两版独立清理临时缓存并核对保留文件，压缩 SQLite 后检查记录，清除两种 WebView 目录后核对欢迎页和进程切换。原版进程从 3513 变成 3606，升级版从 3228 变成 3351。三项操作均未写入同名偏好，配置样本累计 182/182。原版三轮和覆盖升级一轮的阅读位置报告含 30 个正文搜索命中样本，三份位置和两份选区差异均为空。样式 ZIP 往返、缺失文件和同名保护也通过。正文像素差为 0/204800，仍由 Android 绘制。缩进、样式命名和屏幕常亮弹窗均有超过 20 万个不同像素，继续单独核对。

- [x] `language`
- [x] `fontScale`
- [x] `themeMode`
- [x] `userAgent`
- [x] `showUnread`
- [x] `bookGroupStyle`
- [x] `useDefaultCover`
- [x] `loadCoverOnlyWifi`
- [x] `coverShowName`
- [x] `coverShowAuthor`
- [x] `coverShowNameN`
- [x] `coverShowAuthorN`
- [x] `remoteServerId`
- [x] `hideStatusBar`
- [x] `clickActionTopLeft`（`clickActionTL`）
- [x] `clickActionTopCenter`（`clickActionTC`）
- [x] `clickActionTopRight`（`clickActionTR`）
- [x] `clickActionMiddleLeft`（`clickActionML`）
- [x] `clickActionMiddleCenter`（`clickActionMC`）
- [x] `clickActionMiddleRight`（`clickActionMR`）
- [x] `clickActionBottomLeft`（`clickActionBL`）
- [x] `clickActionBottomCenter`（`clickActionBC`）
- [x] `clickActionBottomRight`（`clickActionBR`）
- [x] `hideNavigationBar`
- [x] `precisionSearch`
- [x] `readAloudByPage`
- [x] `appTtsEngine`（`ttsEngine`）
- [x] `ttsFollowSys`
- [x] `ttsSpeechRate`
- [x] `prevKeyCodes`（`prevKeys`）
- [x] `nextKeyCodes`（`nextKeys`）
- [x] `showDiscovery`
- [x] `enableReview`
- [x] `showRss`
- [x] `bookshelfLayout`
- [x] `bookshelfSort`
- [x] `bookExportFileName`
- [x] `bookImportFileName`
- [x] `episodeExportFileName`
- [x] `recordLog`
- [x] `process_text`（`processText`）
- [x] `cleanCache`
- [x] `saveTabPosition`
- [x] `fontFolder`
- [x] `backupUri`（`backupPath`）
- [x] `restoreIgnore`
- [x] `threadCount`
- [x] `webPort`
- [x] `keep_light`（`keepLight`）
- [x] `webService`
- [x] `web_dav_url`（`webDavUrl`）
- [x] `web_dav_account`（`webDavAccount`）
- [x] `web_dav_password`（`webDavPassword`）
- [x] `webDavDir`
- [x] `enableCustomExport`
- [x] `webDavCacheBackup`（`exportToWebDav`）
- [x] `exportNoChapterName`
- [x] `exportType`
- [x] `exportPictureFile`
- [x] `changeSourceCheckAuthor`
- [x] `changeSourceLoadToc`
- [x] `changeSourceLoadInfo`
- [x] `changeSourceLoadWordCount`
- [x] `chineseConverterType`
- [x] `launcherIcon`
- [x] `selectText`（`textSelectAble`）
- [x] `shareLayout`
- [x] `comicStyleSelect`
- [x] `readStyleSelect`
- [x] `system_typefaces`（`systemTypefaces`）
- [x] `readBodyToLh`
- [x] `textFullJustify`
- [x] `textBottomJustify`
- [x] `autoReadSpeed`
- [x] `barElevation`
- [x] `transparentStatusBar`
- [x] `immNavigationBar`
- [x] `defaultCover`
- [x] `defaultCoverDark`
- [x] `replaceEnableDefault`
- [x] `showBrightnessView`
- [x] `autoClearExpired`
- [x] `autoChangeSource`
- [x] `importKeepName`
- [x] `importKeepGroup`
- [x] `screenOrientation`
- [x] `syncBookProgress`
- [x] `syncBookProgressPlus`
- [x] `Cronet`（`cronet`）
- [x] `antiAlias`
- [x] `bitmapCacheSize`
- [x] `imageRetainNum`
- [x] `preDownloadNum`
- [x] `mangaPreDownloadNum`
- [x] `mangaAutoPageSpeed`
- [x] `mangaFooterConfig`
- [x] `disableClickScroll`
- [x] `enableMangaHorizontalScroll`
- [x] `hideMangaTitle`
- [x] `mangaColorFilter`
- [x] `enableMangaEInk`
- [x] `mangaEInkThreshold`
- [x] `disableHorizontalPageSnap`
- [x] `enableMangaGray`
- [x] `auto_refresh`（`autoRefresh`）
- [x] `defaultToRead`
- [x] `exportCharset`
- [x] `exportUseReplace`
- [x] `useZhLayout`
- [x] `brightness`
- [x] `nightBrightness`
- [x] `expandTextMenu`
- [x] `doubleHorizontalPage`（`doublePageHorizontal`）
- [x] `readUrlInBrowser`（`readUrlOpenInBrowser`）
- [x] `defaultBookTreeUri`
- [x] `checkSource`
- [x] `uploadRule`
- [x] `tocUiUseReplace`
- [x] `tocCountWords`
- [x] `enableReadRecord`
- [x] `localBookImportSort`
- [x] `customWelcome`
- [x] `welcomeImagePath`（`welcomeImage`）
- [x] `welcomeImagePathDark`（`welcomeImageDark`）
- [x] `welcomeShowText`
- [x] `welcomeShowTextDark`
- [x] `welcomeShowIcon`
- [x] `welcomeShowIconDark`
- [x] `pageTouchSlop`
- [x] `showAddToShelfAlert`
- [x] `ignoreAudioFocus`
- [x] `parallelExportBook`
- [x] `progressBarBehavior`
- [x] `sourceEditMaxLine`
- [x] `ttsTimer`
- [x] `noAnimScrollPage`
- [x] `webDavDeviceName`
- [x] `webServiceWakeLock`
- [x] `audioPlayWakeLock`
- [x] `readAloudWakeLock`
- [x] `showLastUpdateTime`
- [x] `showWaitUpCount`
- [x] `clearWebViewData`
- [x] `onlyLatestBackup`
- [x] `brightnessVwPos`
- [x] `shrinkDatabase`
- [x] `batchChangeSourceDelay`
- [x] `openBookInfoByClickTitle`
- [x] `defaultHomePage`
- [x] `showBookshelfFastScroller`
- [x] `importKeepEnable`
- [x] `previewImageByClick`
- [x] `keyPageOnLongPress`
- [x] `volumeKeyPage`
- [x] `volumeKeyPageOnPlay`
- [x] `mouseWheelPage`
- [x] `recordHeapDump`
- [x] `optimizeRender`
- [x] `updateToVariant`
- [x] `streamReadAloudAudio`
- [x] `pauseReadAloudWhilePhoneCalls`
- [x] `readAloudByMediaButton`
- [x] `showMangaUi`
- [x] `disableMangaScale`
- [x] `disableMangaPageAnim`
- [x] `paddingDisplayCutouts`
- [x] `autoCheckNewBackup`
- [x] `colorPrimary`（`cPrimary`）
- [x] `colorAccent`（`cAccent`）
- [x] `colorBackground`（`cBackground`）
- [x] `colorBottomBackground`（`cBBackground`）
- [x] `backgroundImage`（`bgImage`）
- [x] `backgroundImageBlurring`（`bgImageBlurring`）
- [x] `colorPrimaryNight`（`cNPrimary`）
- [x] `colorAccentNight`（`cNAccent`）
- [x] `colorBackgroundNight`（`cNBackground`）
- [x] `colorBottomBackgroundNight`（`cNBBackground`）
- [x] `backgroundImageNight`（`bgImageN`）
- [x] `backgroundImageNightBlurring`（`bgImageNBlurring`）
- [x] `showReadTitleAddition`
- [x] `readBarStyleFollowPage`
- [x] `contentReadAloudMod`（`contentSelectSpeakMod`）

## JsExtensions 声明的方法名（59）

[3c372f5 的 API 35 四轮回放](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49309607608) 中，原版三轮与升级版一轮的 toastFixture 全部完成。直接调用及 Rhino 分别核对有无书源前缀、null、中文与表情、实际显示的文本及短长时长。59 个方法名均有对照样本，仍使用 Android Toast 与 Rhino。原版三轮的独立失败发生于关闭 SearchActivity，升级轮设备测试通过，整轮作业未通过。

[422039d 的 API 35 四轮回放](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49305179247) 原版三轮与升级版一轮的设备测试均通过。每轮 encoding.txt 为 105,482 字节，scriptHttp.txt 为 1,773 字节，三份编码差异和三份网络差异均为空。此次按样本新增十项。

- 数字字体映射和缓存、无效字体异常、空值、过滤、反查替换到表情、Rhino 两个重载与旧方法共三项。Rust 执行码位映射及替换，Android 解析轮廓和缓存。
- 后台 WebView 读取带引号正文、完整 HTML、回环页面、脚本资源匹配与页面跳转共三项。打开内置浏览器、等待结果共两项，覆盖重新请求、返回当前 DOM、取消及请求次数。页面由 Android 执行。
- 外链确认两个重载核对来源、地址和 MIME 并取消，验证码核对图片、提交原文、取消异常和结果清理，共两项。未向外部应用实际发送跳转。仅使用测试数据和回环地址。

该次作业仍失败。目录规则首张截图缺图标和正文，一秒后显示。浏览器四张截图相同，测试页正文位于取样区上方，原版深色像素也为零。朗读引擎组件测试没有等待真实图片解码，已在 b39adef 修正。字典首屏、书签编辑框及朗读引擎图标的早晚截图均可见，布局仍有像素差异。

[83fa3e6 的 API 35 四轮对照](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49295287640) 中，encoding.txt 各 104,931 字节，三份差异均为空。增加七项样本。默认与指定来源的 androidId 符合各自派生规则，仅记录长度。getSource 直接调用与 Rhino 均核对空来源和指定来源。16 个随机 UUID 满足 v4 格式且互不重复。WebView UA、log、logType 的调用结果和日志回调一致。getFile 在 Android 返回文件、拒绝越界，Rhino 中返回 null，调用 getName 抛出相同 TypeError。以上均依赖 Android 和 Rhino。本次作业的词典首屏像素断言失败，脚本对照已独立完成。

[5096431 的 API 35 四轮对照](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49288386217) 中，`scriptHttp.txt` 各 1,531 字节，三份差异均为空。Rhino 调用 cacheFile 的默认与显式时效重载后请求数保持 3，删除文件后重新下载已覆盖。downloadFile 的网络重载将次数增至 4，十六进制重载写入 `[0, 66]`。两项按样本勾选，仍由 Android 执行。该作业因旧包书签查询与漫画全屏提示失败，未将这两项纳入。

[cbadc96 的原版三轮与升级一轮](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49282900464) 中 scriptHttp.txt 和 archives.txt 的三份差异均为空。按样本新增八个网络方法和八个归档方法。回环请求覆盖乱序完成、批量结果顺序、重定向、请求头、Cookie、表单原文及脚本导入。该轮只覆盖下载与缓存的直接调用。归档覆盖 ZIP、RAR 4、7z 落盘读取、缺失条目、拒绝越界路径、无效后缀及 Rhino。7z 文件解压成功，按条目读取内存中 7z 的三个重载都抛出不可定位的 ArchiveException，Rhino 的包装异常链也一致。相同接口读取 ZIP 字节可返回原文。这是对原版限制的复现。网络执行、CookieStore、Rhino、LibArchive 与设备文件系统仍为旧实现。

[c96aa69 的 API 35 对照](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49204762661) 中原版三轮与升级版一轮的 encoding.txt 各 492 行且差异为空，包含 22 个成功的 Rhino 调用。此轮 WebSocket 回复关闭帧时报 Broken pipe，脚本报告此前已完整写入。下方 14 项和下一节 2 项勾选范围为 [OfflineScript.kt](../android/app/src/androidTest/java/com/farfarfun/funread/OfflineScript.kt) 中直接调用与 Rhino 的全部对应重载，含编码、解码、转义、相对地址、简繁、章节数字和 HTML 样本。未覆盖全部字符集、语言环境和脚本。

简繁转换由 Rust 处理，Android 提供字典资源。字节与字符串转换、Rhino 和非标准编码仍依赖 Android。[8d415b3 覆盖升级](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49207624091) 增加时间函数的 Rhino 调用，直接对照包含负时间、跨 2038 年、三个时区偏移和错误格式。

[40c2b80 的 API 35 对照](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49212096324) 四轮各 619 行，增加文件读取、目录文本拼接、删除、ZIP 字节和文本共六项，含 Rhino 调用、GBK、非法字符集、缺失路径、越界拒绝、删除结果及 ZIP 偶数项被跳过的兼容行为。文件及归档仍用原实现。Rhino 中 getFile 返回空值，importScript 只覆盖本地脚本，这两项未勾选。

按名称合并重载。共 79 条函数声明，逐重载验证输入、输出、异常、取消和副作用。还需覆盖 AnalyzeRule、AnalyzeUrl、source、book、chapter、cookie 和 cache 暴露的能力。

[API 35 覆盖安装对照](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49145056209/job/151178687841) 在原版 100160 两轮以及升级版 100390 一轮均调用 APK 内 BookSource，逐字节比较 [测试输入与输出](../android/app/src/androidTest/java/com/farfarfun/funread/UpgradeParityTest.kt) 的记录。以下 7 项共 12 个重载的 191 次调用输出一致，包含 UTF-16 码元、字节数组、空值或异常类型及消息。此结果只表示样本通过。尚未覆盖所有字符集、超长输入、Rhino 参数转换与设备差异。

| 对照方法 | 覆盖输入 | 仍用原实现 |
|---|---|---|
| encodeURI | 默认、UTF-8、GBK、UTF-16、无效字符集，含空串、特殊字符、中文、表情和孤立代理项 | 非 UTF-8 仍用平台编码器 |
| hexEncodeToString、hexDecodeToByteArray、hexDecodeToString | 7 个编码样本，14 个解码样本含奇数长度、全角、无效十六进制与错误 UTF-8 序列 | 特殊输入回退 Hutool，字节转文本由 Android 完成 |
| base64Encode、base64Decode、base64DecodeToByteArray | 0 至 15 的 flags，默认和 GBK 解码，空值、填充、换行、URL 安全字符及错误输入 | Rust 处理脚本文本和 flags 两种输入，解码后的文本按指定字符集构造，新增异常输入待设备复核 |

- [x] `ajax`
- [x] `ajaxAll`
- [x] `androidId`
- [x] `base64Decode` × 3
- [x] `base64DecodeToByteArray` × 2
- [x] `base64Encode` × 2
- [x] `bytesToStr` × 2
- [x] `cacheFile` × 2
- [x] `connect` × 2
- [x] `deleteFile`
- [x] `downloadFile` × 2
- [x] `encodeURI` × 2
- [x] `get`
- [x] `get7zByteArrayContent`
- [x] `get7zStringContent` × 2
- [x] `getCookie` × 2
- [x] `getFile`
- [x] `getRarByteArrayContent`
- [x] `getRarStringContent` × 2
- [x] `getSource`
- [x] `getTxtInFolder`
- [x] `getVerificationCode`
- [x] `getWebViewUA`
- [x] `getZipByteArrayContent`
- [x] `getZipStringContent` × 2
- [x] `head`
- [x] `hexDecodeToByteArray`
- [x] `hexDecodeToString`
- [x] `hexEncodeToString`
- [x] `htmlFormat`
- [x] `importScript`
- [x] `log`
- [x] `logType`
- [x] `longToast`
- [x] `openUrl` × 2
- [x] `post`
- [x] `queryBase64TTF`
- [x] `queryTTF` × 2
- [x] `randomUUID`
- [x] `readFile`
- [x] `readTxtFile` × 2
- [x] `replaceFont` × 2
- [x] `s2t`
- [x] `startBrowser`
- [x] `startBrowserAwait` × 2
- [x] `strToBytes` × 2
- [x] `t2s`
- [x] `timeFormat`
- [x] `timeFormatUTC`
- [x] `toNumChapter`
- [x] `toURL` × 2
- [x] `toast`
- [x] `un7zFile`
- [x] `unArchiveFile`
- [x] `unrarFile`
- [x] `unzipFile`
- [x] `webView`
- [x] `webViewGetOverrideUrl`
- [x] `webViewGetSource`

## JsEncodeUtils 声明的方法名（27）

[8d415b3 的 API 35 回放](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49207624091) 原版三轮和升级版一轮各 542 行报告一致，72 次 Rhino 调用无异常，覆盖这里 27 个方法名的全部 30 个重载。对照包含空串、中文、表情、零字节、分块输入、错误算法与损坏的密文。保留了原版 aesEncodeToString 实际解密的行为。七个备份及升级阶段在两版间交换临时合成样本，双向解密 AES、DES、3DES 和 RSA，并通过签名验证及篡改拒绝。密钥仅在模拟器和临时运行目录交换。摘要与密码服务仍使用 Hutool 和 Android，未穷举其他算法、提供方和设备。

按名称合并重载。共 30 条函数声明，逐重载验证输入、输出、异常、取消和副作用。还需覆盖 AnalyzeRule、AnalyzeUrl、source、book、chapter、cookie 和 cache 暴露的能力。

- [x] `HMacBase64`
- [x] `HMacHex`
- [x] `aesBase64DecodeToByteArray`
- [x] `aesBase64DecodeToString`
- [x] `aesDecodeArgsBase64Str`
- [x] `aesDecodeToByteArray`
- [x] `aesDecodeToString`
- [x] `aesEncodeArgsBase64Str`
- [x] `aesEncodeToBase64ByteArray`
- [x] `aesEncodeToBase64String`
- [x] `aesEncodeToByteArray`
- [x] `aesEncodeToString`
- [x] `createAsymmetricCrypto`
- [x] `createSign`
- [x] `createSymmetricCrypto` × 4
- [x] `desBase64DecodeToString`
- [x] `desDecodeToString`
- [x] `desEncodeToBase64String`
- [x] `desEncodeToString`
- [x] `digestBase64Str`
- [x] `digestHex`
- [x] `md5Encode`
- [x] `md5Encode16`
- [x] `tripleDESDecodeArgsBase64Str`
- [x] `tripleDESDecodeStr`
- [x] `tripleDESEncodeArgsBase64Str`
- [x] `tripleDESEncodeBase64Str`

此清单按静态结构归类，存在交叉项。勾选比例不能换算成产品复现率。
