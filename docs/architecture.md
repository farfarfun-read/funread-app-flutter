# FunRead 三层迁移

已接入 WebDAV 根目录、进度文件格式、主题明暗判断和六种本地 JSON 操作。Android 上沿用同一进程和同一个动态库，库名 funread_core 保持 ABI 兼容。业务 API 与技术核心在 Rust 中分模块。模块共享构建与版本，暂时无法单独发布。分仓能独立管理发布权限，拆进程能隔离故障，两者都会增加版本协调或 IPC 成本。离线阅读无需增加服务或监听端口。

```mermaid
flowchart TB
  subgraph phone[读者设备 · Android 应用进程]
    C[Client · 正文与漫画阅读界面]
    subgraph API[业务 API]
      A[ReadingProgress.kt 与 AppWebDav.kt · 过渡期同步编排]
      B[api.rs · 根目录与进度数据契约]
      A -->|NativeCore.kt 与 progress.rs 的 JNI 绑定| B
    end
    C -->|用户请求同步| A
    F[Flutter 页面] -->|lib/api.dart 同步 FFI| P[api.rs · 主题与阅读数据]
    P --> L[color.rs · sRGB 相对亮度]
    P --> S
    C2[RSS 文章与收藏编辑器] --> K
    F -->|收藏操作| K[RssFavoritesApi.kt · Android 本地业务 API]
    K -->|JNI 分组| P
    K --> Q[Room · 收藏、书签和阅读记录]
    F -->|书签操作| M[BookmarkApi.kt · Android 本地业务 API]
    M -->|JNI 分组与导出| P
    M --> Q
    F -->|RSS 历史| H[RssHistoryApi.kt]
    H --> Q
    F -->|阅读记录| N[ReadRecordApi.kt]
    N -->|JNI 排序与时长| P
    N --> Q
    N -->|书籍类型和漫画开关| Bk[api/books.rs · 选择阅读器]
    B --> T[技术核心 codec.rs · UTF-16 与 JSON 编码]
    B --> S[serde_json · JSON 解析]
    T --> S
    A --> D[技术核心 WebDav.kt · HTTP 传输]
  end
  D -->|已配置的 WebDAV 请求| R[远端主机 · WebDAV 服务]
```

调用结果沿原路返回。图中仅列本用例，现存越界见下表。平台提供偏好、协程、网络和 JNI 资源。Rust 借用本次调用的数组，结果复制到 JVM 数组，局部引用随 JNI 返回释放，无跨请求句柄。WebDav 用 use 关闭响应。

## 手动同步与失败路径

1. 正文与漫画都通过 syncReaderProgress 发起同步。关闭同步或没有当前书籍时返回。Android 读取已配置地址和目录，Rust API 按原版规则补默认地址和斜杠。目录拼接不负责验证远端身份。
2. AppWebDav 使用已配置的认证信息读取进度。API 按章节和位置比较。相等时通知成功，远端领先时通知界面等待确认。远端落后或缺失时上传本地快照。
3. 进度字段采用原版 camelCase，空标题省略，字段顺序随宿主。Rust 无法编码时仅在发出 PUT 前回退 Gson，API 21–23 保留 Kotlin。一次同步只有一个上传实现。成功后触发回调。自动打开书籍时的同步另有提示和章节上限规则。
4. **未通过**。AppWebDav 仅在 GET 返回 404 时报告缺失。授权失败、内容损坏和书籍不匹配均向上传递错误，手动同步不据此创建远端文件。上传异常仍由 AppWebDav 记录，取消时检查协程状态。超时后需重新 GET 核对，暂无稳定错误码、请求版本条件或并发写保护。不得假定回调缺失就表示服务端没有写入。

| 状态 | 当前写入方与范围 | 恢复与不足 |
|---|---|---|
| 地址、目录和同步开关 | Android 设置写入应用偏好 | 重启读取偏好，API 每次计算目录，未缓存凭据 |
| 当前授权 | AppWebDav.upConfig 管理进程内授权 | 重启重新检查。旧版鉴权失败会移除保存的密码 |
| 本地章节与位置 | 当前阅读器及 Room，按书籍持久化 | 从 Room 恢复。BookController 和批量下载也能更新，尚未收敛为唯一业务写入方 |
| 远端进度 | 本次操作由 AppWebDav 上传单个文件 | 通过 GET 重读。多设备并发与迟到回调仍待验证 |

## Flutter 本地调用

lib/api.dart 与 hook/build.dart 使用同名资产。旧符号 funread_color_light 和 Android JNI 均调用 api::light_theme，API 忽略透明度并按 0.5 判定。color.rs 仅计算相对亮度。ReaderTheme 可替换明暗判断进行控件测试。

funread_json 与 JNI appJson 共享编号 0 至 5，分别为阅读记录、书签分组、全部书签导出、收藏分组、收藏编辑、单书导出。Rust API 独占分发，三个业务模块对绑定层不可见。输入为借用的 UTF-8 JSON，结果由 Dart 在 finally 中调用 funread_free 释放一次。输入在外层 finally 释放。旧 ABI 将未知操作和解析错误统一为 null，Dart 映射为 FormatException。这些调用同步、无状态，不持有订阅，不触发持久化。

## 阅读记录与打开书籍

ReadRecordApi 管理本页查询、删除和偏好。更改排序前限制为 0 至 2，非法请求保持旧值。Room 按书名汇总多台设备的时长，搜索不改变全局总计。Android 负责中文比较和本地日期，Rust API 生成时间文字并执行稳定排序。Flutter 按请求序号丢弃过期查询响应。删除按书名作用于所有设备，清空使用独立操作，失败由界面显示并保留当前快照。

打开时按书名取原查询的首项，查不到时转搜索。宿主只接收书籍地址和阅读器类型。阅读记录、书架、文件关联和导入等共用目标选择。音频优先，开启漫画界面时仅非本地图片书使用漫画阅读器，其他使用正文阅读器。平台保留原 Intent 标志、参数及自定义回调，API 21–23 走 Kotlin 兼容路径。

## 书签列表与导出

Flutter 的 sections 请求经 BookmarkApi 查询 Room，在 IO 线程调用 Rust 分组后返回展示快照。页面依次处理 changed 与快照，使用请求序号忽略过期结果。目录搜索在更换关键字和视图销毁时取消旧订阅。编辑以 time 定位，只更新原文与笔记。删除后旧列表的写入返回错误，不能重新插入。阅读器新建书签继续从宿主提供的书籍和章节信息创建。

界面仅传导出格式。全部书签的 Markdown 在选择目录前生成，ViewModel 暂存结果，选择完成或取消后释放。单书导出由 API 读取指定书名和作者的书签，即使为空也保留标题。全部书签的标题仅在书名和作者均变化时写入。旧版继续使用 Kotlin 格式化，JSON 保留 Gson。Android 负责目录授权、打开和关闭输出流，失败沿用原日志和提示。备份与还原仍走原存储实现。

## RSS 收藏列表

Android 业务 API 从 Room 提取展示字段，通过 JNI 调用同一 Rust 分组逻辑。Flutter 只接收分组快照。订阅只发 changed，Activity 销毁时 lifecycleScope 取消。页面用 generation 丢弃晚到快照，重新进入时重新读取。查询失败时显示重试，解析失败不解释成空列表。快照与通知均不写入数据库。

当前列表的删除由 RssFavoritesApi 负责，单条按 origin 和 link 联合定位，按组与全部删除使用不同方法。删除以单条 SQL 执行，同一目标重复删除不影响其他条目。封面和打开文章时按联合键重查，已删除的条目不再打开。文章详情和收藏列表通过同一个 API 写入。详情页按原版在打开编辑器时先收藏，取消只丢弃编辑。重复添加不替换现有条目。Flutter 发送原始草稿，Rust 决定空白字段保留原值，旧版由 Kotlin 处理。编辑只更新标题、分组和收藏时间，正文回调只更新已有收藏的正文。删除后返回的旧回调无法插入新行。

详情页内的添加、编辑与删除在单个 IO 队列执行，由 ViewModel 的作用域管理。Room 是权威状态，重新打开文章时重读。列表与详情跨页面并发、删除后立即重建同键记录的版本区分尚未验证。备份还原、订阅地址变更与旧版收藏列表仍有独立存储入口。

## RSS 阅读历史

RssHistoryApi 负责记录、列表、计数和清空。Room 按链接去重，重复阅读保留第一次记录，按阅读时间倒序返回。Flutter 只收到标题、记录文本和链接位置。URLSpan 由当前窗口持有，清空后到达的旧索引不能打开其他地址。清空确认沿用共享 Flutter 面板，选择否或返回不写入，确认后删除全部记录，数据库成功后才发送 cleared。API 21–23 保留原生确认框。确认期间另有新记录写入时，沿用原版全量清空行为。

## 自动翻页

AutoPager 提交开始、暂停、恢复和停止事件。Flutter 构建通过 AutoPageDecision 与 NativeCore 调用 rust/src/api/auto_page.rs。Rust 返回下一状态并计算滚动位移、剩余不足一像素的位移和翻页进度。Android 托管时钟、绘制、定时回调及页面切换，暂停时保留进度，停止后清理回调和绘制缓存。API 21 兼容构建单独保留 Kotlin 实现。

## 章节分页定位

TextChapter 只暴露已排版页的 UTF-16 起点快照和当前末页终点。rust/src/api/pages.rs 处理当前位置、相邻页位置和未排版边界。JNI 仅在调用期间借用不可变数组。旧兼容构建在独立源集中保留 Kotlin 查找。页面布局与文本测量仍在 Android。

## 朗读队列和启动位置

系统和 HTTP 朗读共享 Rust 业务 API。TextChapter 提供已排版页、段落范围和 UTF-16 长度。rust/src/api/aloud.rs 决定分页换行、队列、段落归属、续读偏移和上一章末段。手动切段、系统朗读完成和 HTTP 播放完成按不同事件处理。Rust 返回新下标、位置、翻页和换章方向。Android 仅在章节和请求仍有效时发布队列。找不到段落或队列为空时，API 返回空结果，服务沿原有错误路径记录失败。JNI 只转换数组和标量。Rust 还根据服务状态、媒体键设置、阅读窗口和焦点偏好选择播放动作，并检查有声书目标章节。Android 提供设备 Unicode 类型及随机抽样，负责音频焦点事件、电话状态、通知和播放执行。兼容构建保留独立实现。

## 未通过项与验收

- TocViewModel.kt 仍直接读写书籍和章节。书签搜索的章节与笔记分支已统一限定书名和作者。
- 九宫格选区及朗读动作由 rust/src/api/tap.rs 决定，菜单缺失恢复仍在 AppConfig。正文和漫画的按键规则由 rust/src/api/page_keys.rs 决定，JNI 传递键码和设置，Android 负责接收按键与执行滚动、翻页和防抖。章节预取范围和重试策略已归入 rust/src/api/progress.rs，正文与漫画各自执行缓存与下载。手动同步、开书与批量拉取决策已归入 rust/src/api/progress.rs，旧版单独保留 Kotlin。ReadingProgress.kt 和 AppWebDav.kt 仍混合业务决策、Android 服务与 UI 通知。后续逐用例拆开，保留原版对照。
- codec.rs 不依赖产品或 JNI。Rust 单测覆盖目录与空白字符，ProgressParityTest 对照旧目录算法，WebAssetParityTest 对照 Gson 字节。OfflineWebDav 通过回环服务检查正文和漫画的读取、上传和回读。
- 模拟 API 的完整客户端测试、替换核心后的授权与失败测试、并发和恢复、真机与真实云端仍待验证。现有模块可见性尚不能阻止同一 crate 内所有跳层调用。
- 正文命中、选区与裁切规则由 rust/src/api/selection.rs 决定，底部对齐归入 api/pages.rs。Android 传递行列坐标、应用偏移并绘制，旧版兼容计算仅在 legacy。
- 中文标点断行、字簇、字间距和溢出调整在 rust/src/api/typography.rs。Android 提供字体测量和 Layout 适配，原版断行仅供 legacy 与 JVM 测试。ReadBook 的两处入口均使用 TextChapterLayout，已删除未被调用的同步排版器。
- 双页模式、边距、插图定位、相邻章节切换与页眉页脚显示归入 api/pages.rs。平台给出屏幕尺寸、平板标识和字体单位，应用结果并执行翻章。页眉页脚配置弹窗的自定义颜色仍为 Android。
- 更多阅读设置复用 Flutter SettingsPanel，ReaderPreferences 只从 Android XML 读取标题、选项和默认值，绑定存储、窗口与事件。api/reader_settings.rs 按原版键分派实时刷新，决定常亮、定时和跟随系统。其他设置页仍有隐藏的 AndroidX 偏好树，原生应用配置与事件仍待迁移。
- EPUB 模板、章节标题锁标记、范围语法、逆序诊断、去重及分卷由 api/epub.rs 负责。JNI 处理 UTF-16 和结果数组。ExportBookService 提供同一份目录，尚承担内容替换、图片处理、文件写入、EPUB 封装和 WebDAV 发送。
- 翻页阈值、滚动重叠、水平与仿真翻页的终点、折页曲线与反射矩阵在 api/page_motion.rs。Android 仍负责手势方向、滚动器、裁切、阴影和逐帧绘制。
- 正文搜索的匹配位置与跨行跨页计算归入 api/pages.rs，调用 content.rs 的 UTF-16 匹配。ReadBookActivity 等待分页结束并检查当前选中结果，避免使用已取消或过期的章节。
- 正文、漫画和音频退出共用 api/books.rs 的临时书决策。Flutter ConfirmationPanel 复用现有标题、消息和按钮样式，Android 窗口只转发确认、拒绝及返回事件，处理宿主销毁。进度应用、购买动作、书架写入仍由 Android 执行。

### 正文、目录和播放接线

Flutter 的离线缓存和模拟阅读共用 chapterOptions 表单。rust/src/api/chapters.rs 处理表单空值、缓存区间、模拟更新、章节换源窗口、标题序号和相似度。模拟更新沿用 v1.3.1 的 Period.days 月余天数，历史数据缺少起始日期时按当日计算。正文、漫画和音频在未启用模拟时使用数据库实际目录数。Android 仍负责 Room、取本地日期、标题清洗和设备 Unicode 正则差异。

rust/src/api/content.rs、segment.rs 和 reflow.rs 管理正文边界、字面替换、搜索摘要、对白拆分和重排。JNI 传递 UTF-16、设备字符类别及随机数。正文重排失败时保留原文并记录日志。歧义标点和 Unicode 类别仍可交回设备正则判断重复标题。API 21 和 JVM 对照使用 src/reference 中的重排、换源和中文数词算法。src/legacy/res 与 src/flutter/res 随各自源码选择。通用窗口、正文绘制及部分原生表单仍在 src/main。

PlaybackLocks 管理系统 CPU 与 Wi-Fi 锁，监听当前服务对应的偏好。暂停、停止和销毁释放锁，恢复时按最新设置重新获取。媒体会话及系统焦点由 Android 执行，上一章或上一段的选择与媒体广播共用 Rust 规则。

导入与书架设置

rust/src/api/imports.rs 处理路径分派、字段优先级、分组追加、在线导入历史、分享识别和文件选择动作。rust/src/api/shelf.rs 处理书架与文件排序、分组掩码及七项书架设置的校验和刷新范围。JNI 转换数组，Android 提供设备 ICU 排序键、文件类型查询、历史缓存、偏好读写和页面通知。旧比较器和导入识别代码只在 API 21 兼容构建与 JVM 对照中使用。

Flutter 的 textPrompt 共用输入、历史选择、分组与附加按钮，密码与回调不进入保存状态，系统重建后关闭失去回调的弹窗。shelfSettings 只在确认时提交草稿，打开时沿用原版的越界选项修正。Android 仍持有导入任务、Room、实际文件操作和书架数据观察。清理旧版生产实现前仍需替换这些业务依赖。

漫画、进度与检索

rust/src/api/manga.rs 决定漫画章节加载结果、页脚、列表定位、图像滤镜和图片手势边界。Android 仍执行图片抽取、Glide 请求、列表绘制与手势动画。挂起的图片提取结束后，宿主再次确认书籍地址，并将最新章节号交给 Rust 计算写回位置。

rust/src/api/progress.rs 处理进度比较、阅读比例、WebDAV 最新备份与待同步列表。JNI 负责读取数组及校验长度，Android 继续提供文件列表、时间戳、网络、Room 和本地化数字格式。旧进度 JSON 的 Gson 兼容路径保留。

rust/src/api/search.rs 和 sources.rs 处理搜索合并与去重、书源排序、换源候选、校验和分组。搜索记录按书名、作者、来源和已合并来源的顺序传给 JNI，按 JVM 字符串原始编码匹配，以保留孤立代理项。书源错误备注用 UTF-16 处理。Android 提供设备 ICU 排序键、偏好和实体读写，书源脚本、实际网络与解析仍未全部迁出。

本地文件解析

rust/src/api/mobi.rs 负责 PalmDOC 解压、PDB 记录偏移、MOBI 与 EXTH 字段、INDX/TAGX 表范围、CNCX 文本偏移、KF6 跨记录分页和 KF8 片段拼接。rust/src/api/text_file.rs 负责 TXT 无目录分章及 UMD 正文单元。Android 仍管理文件描述符、文件读取、字符集、设备空白字符分类、损坏 UMD 文本的系统解码及实体装配。MOBI 旧头部和解压逻辑仅用于兼容构建和测试。Huff/CDIC、目录组装、JS 文件名规则、异常换行文件名的正则兼容等仍需迁移。

书源规则解析

rust/src/api/rules.rs 处理规则前缀、脚本区间、变量与替换字段、分页、请求选项和选择器结果。分页按 UTF-16 单元匹配原串，在当前结果中执行字面替换。JNI 只转换数组和管理引用。Android 传入正则对长 s、垂直制表符等字符的匹配行为，仍负责 Jsoup 节点访问、脚本执行、Unicode 数字捕获的正则兼容、特殊字符集编码以及 Gson 结构化或非标准输入处理。旧版匹配器和请求规则保留在 legacy 构建中。

书源网络和 Web 接口

rust/src/api/network.rs 处理书源链接分类、基础地址、查询字段与编码模式。rust/src/encoding.rs 仅保留字节和文本转换。rust/src/api/web.rs 负责页面跳转和返回、标题、静态资源、来源校验、保存书源的字段检查、WebSocket 字段与 Cookie 同名覆盖规则。Cookie 保留首次出现的位置，并取最后一个有效值。Unicode 数字地址只按局域网网段匹配，转换后的地址不能获得回环地址豁免。Android 仍提供 URI 和相对地址解析、异常输入的解码兼容、Cookie 会话与 Room 写入、WebView 及服务器生命周期管理。监听及权限范围未扩展。

订阅、书签与书籍字段

rust/src/api/html.rs 负责 RSS 样式、HTML 清理顺序与图片匹配。设备端保留缺失引号、孤立代理项、Unicode 数字标题和自定义正则的兼容处理。书签导出的单书与全书入口分别调用 bookmarks.rs 的单书与多书模板。收藏编辑通过 favorites.rs 保留空白字段的原值，Room 返回更新成功后才修改展示对象。书源发现列表及类型、书籍恢复及编辑、缓存前缀、布尔标志和进度文件格式使用 Rust API。旧格式文件及非常规字段枚举顺序仍用 Gson。书籍与收藏数据库、文件选择和写出、WebView 生命周期未迁完。

漫画阅读状态

MangaStatusPanel 通过 funread/mangaStatus 接收加载、失败、重试、页脚、时间和主题。宿主仅接收当前版本的重试，旧的返回消息不能覆盖新状态。页脚使用透明纹理，触摸穿透到阅读列表，菜单显示时位于页脚上方。Android 接收系统时钟变化，离开页面时注销监听。

rust/src/api/manga.rs 按相邻图片地址去重并返回源下标和章节边界类型。滤镜恢复时灰度与墨水屏互斥，旧数据同时启用时沿用灰度。自动翻页和连续滚动只保留一个期望模式，Rust 根据前台、菜单、加载、方向和设置决定运行模式、时间与横向吸附。Android 负责定时器、RecyclerView、Glide、图片滤镜与窗口。漫画列表、工具栏和缩放绘制仍在原生端。

### 备份和恢复

rust/src/api/backup.rs 从已启用的分组一次生成偏好排除清单、本地书籍和阅读配置的恢复标记。备份与恢复分别在开始时固定设置，未知偏好继续传递。Android 处理 AtomicFile、SharedPreferences 类型、密码、压缩包和 Room。Flutter 收到写入成功回执后才更新勾选。原分组判断只编入 API 21 兼容构建和 Flutter 设备对照。

### 样式、字体、规则与升级

rust/src/api/theme.rs 决定共享布局字段及导入资源目标。Android 在写入前验证三套背景与文字颜色，负责 ZIP、文件和设备颜色解析。字体筛选和字形替换在 api/font.rs，字体表解析在 cmap.rs，中文排序使用设备比较器。非标准样式导出仍保留 Gson 兼容处理。

api/complete.rs 处理书源规则补全，复杂属性捕获和特殊换行仍交给原正则。api/update.rs 处理发布资产有效性、渠道、ABI 优先级、跳转标签与版本比较。Android 保留时间解析、网络、非 ASCII 版本比较和安装。发布资产返回等长的渠道数组，空项表示忽略该文件。

### 漫画菜单

Flutter 的 ReaderMenuPanel 在漫画模式下复用同一个透明视图，绘制顶部、更多操作、背景点击区、翻章和进度条。宿主只加载菜单 XML 的本地化标题、顺序、图标和当前动作状态，未显示原生弹出菜单。弹出层打开时接管系统返回，关闭时释放。原版章节地址和章节名默认隐藏且漫画页面没有赋值。菜单退出动画只接受当前版本号的结束事件。原生菜单布局移入兼容构建。设置持久化、界面跳转和图像列表仍由 Android 执行。

### 漫画整屏列表

Flutter 的 MangaStatusPanel 在全屏内装载 MangaPages 和页脚，取代先前的 30dp 透明页脚方案。列表以上下两组 SliverList 从目标页向两侧延展。章节前插时保持原锚点，手动跳页后用新的跳转序号过滤旧位置回调。页脚、菜单和进度存储沿用同一章节和页码。图片请求只传页面编号，缩放边界直接调用 Rust，点击、下载状态、预取范围和滚动模式也由 Rust 决定。

原 RecyclerView、缩放识别器、滚动计时器及图片行布局只编入兼容构建。Flutter 侧由 Android 托管 Glide 的源站选项、下载、缓存、位图解码和墨水屏变换。普通 GIF 用原始缓冲区，位图用 PNG 传送。开启灰度或墨水屏时动图仍经过位图转换，可能只显示一帧。原版自动翻页、缩放惯性、长图跨章定位和动态图片仍需设备对照。

### 漫画帧滤镜

后续改动移除 PNG 转码和静态首帧路径。宿主复用带书源和脚本解码的 Glide 文件下载，按页返回编码后的图片字节。Flutter 解码动图，在每个画面依次应用 Rust 的灰度或墨水屏矩阵和用户调色矩阵。切换滤镜保留原图片和下载任务。旧墨水屏位图转换器仅用于兼容构建和设备基准。GPU 分层混合与旧版 8 位位图在半透明边缘和临界灰度仍需对照。

### 正文菜单

Flutter 与漫画共用整屏菜单、进入退出回执和弹出项。正文另外绘制章节、网址、书源操作和可换边的亮度条。Rust API 计算窗口亮度及登录、付费入口。Android 负责窗口属性、返回键、偏好存储、打开网址及原有动作分派。过渡期间仍用 Android 菜单资源提供本地化标题、标识和勾选状态，原生长按弹窗和正文菜单布局只进入兼容构建。

### 阅读中全文搜索

Flutter 负责上下结果按钮、底栏、遮罩和进退动画。Android 保留正文触摸转交，在底栏隐藏时仅拦截两侧距边 16dp 的 40dp 按钮，尺寸与 Flutter 及原版一致。Rust 根据结果数量处理索引越界，宿主持有当前搜索结果对象供异步章节跳转校验。

### 正文滚动及预览页

Rust API 分开判断翻页可用性、预览来源及翻页动作。保留未排版完成的章节标题占位、跨章第二页和加载失败提示。滚动返回移动方向、成功偏移与失败停靠点。向前一页移动后由宿主扣除刚装入的实际页高。Android 仍托管章节对象、排版回调、Scroller、绘制和长截图。

### 选文与图片操作

Flutter 在正文菜单的同一实例中绘制折叠、展开与更多操作，按物理像素回传实际命中区域。选文卡片外的手势仍交给正文和选区游标。图片入口拦截外部点击与返回，保持原聚焦行为。Rust 按原版 500 物理像素边界选取锚点。Android 解析系统文字处理程序，保留剪贴板、分享、浏览器和显式 Intent 调用。跨端仅传标签、位置和本次菜单序号，选中文字不随菜单数据发出。

### 长按分词

保留 Android 当前语言的 BreakIterator 提供词边界，Rust API 使用 UTF-16 字长将命中列映射到词及跨行选区。原版在命中行上直接使用列号作为 UTF-16 偏移，导致含代理对或组合字形的文本可能选中前一个词。Flutter 构建按完整显示列选择，遇到无法匹配的布局时保留命中列。

### 正文前景画布

正文使用独立透明 Flutter 画布，在 Android 排版给出的物理基线和字列范围绘制当前页与滚动中的相邻页。标题和正文复用原字体大小、字重、系统字体选择、API 35 间距偏移与选择范围。字体通道只接受宿主当前排版选用的字体序号，支持文件和内容 URI。阅读器保留无障碍正文描述、触摸、书源图片及翻页快照。画布就绪后正常正文不走原生文字绘制，长截图、翻页记录和启动时仍用 Android 画布。字体栅格、复杂连字及动效切换需在原版上对照。
