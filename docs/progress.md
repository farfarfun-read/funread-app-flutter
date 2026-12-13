# 迁移记录

每次提交后报告总体进度，分别列出 Rust 业务、Flutter 界面、原版对照验证、仍依赖原版的功能和验证限制。清单项大小不同，不用勾选比例推算工程完成百分比。

| 阶段 | 已迁移 | 验证证据 | 仍使用原版 |
|---|---|---|---|
| 固定 v1.3.1 基线 | 无 | 与 2c7cffd 比对 Android 工程的 Git 文件对象，清单 0/497 | 全部应用逻辑及界面 |
| 阅读记录及构建 | Flutter 阅读记录页，Rust 时长和排序，原生库随包构建 | 增加 Rust、FFI、Flutter 交互测试和 Actions 双构建，原版对照 0/497 | 仍由 Room 读写，Android 提供排序区域规则、设置、字符串和跳转。其余页面、其他业务及 API 21–23 仍使用原版 |
| 修正 Android 运行器路径 | 无新增页面 | [首次 Actions](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49135638433) 的 Rust、Flutter 通过，Android 在调用 sdkmanager 前失败，改用 SDK 绝对路径 | 1 个页面接入，原版对照 0/497 |
| 全部书签 | Flutter 接管书签分组、编辑、删除和导出入口，Rust 接管分组和 Markdown 文本生成 | 新增分组合并、同作者多书、空值、中文、保存与取消的测试。累计接入 2 个页面，原版对照 0/497 | Android 保留 Room、文件选择与 JSON 导出。单本书签列表和原生编辑弹窗仍在使用 |
| 异步控件测试 | 2 个页面，4 项 Rust 逻辑 | [阅读记录版双构建通过](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49135902368)。书签控件测试等待后台计算时超时，调整控件测试的等待逻辑 | 原版对照 0/497，JNI 依赖用一次性 Actions 任务解析 |
| 书源规则切分 | 新增 Rust 扫描器，覆盖 CSS、XPath、JSONPath 使用的 @、&&、\|\|、%%。通过 JNI 接入原有调用方 | 新增 1,728 组 Kotlin 与 Rust 的差异测试，包含引号、嵌套、混用运算符和代理对。待 Actions 确认 | 2 个 Flutter 页面，5 项 Rust 逻辑，原版完整验收 0/497。非标准运算符、未平衡表达式和旧系统仍走原逻辑 |
| 模拟器检查 | 2 个页面、5 项 Rust 逻辑 | [书签测试与 Rust/Flutter 通过](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49137389858/job/151154230816)。手动触发 Verify 将在 API 35 上验证书签、跨设备阅读时长与 APK 内 JNI | 同上，页面完整对照 0/497。模拟器启动检查只覆盖部分功能 |
| 书源脚本编码 | 2 个 Flutter 页面，新增 UTF-8 URL 编码与十六进制编解码，合计 8 项 Rust 逻辑 | [1,728 组切分对照及新旧 APK 构建通过](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49137389858)。新增 JDK、Hutool 编码对照，待 CI 确认 | 非 UTF-8 字符集和特殊十六进制格式使用原版实现，完整对照 0/497 |
| 编码检查格式 | 总量不变 | 按 Actions 的 rustfmt 差异调整模块顺序和断言换行 | 2 个 Flutter 页面、8 项 Rust 逻辑，原版对照 0/497 |
| 十六进制分组 | 总量不变 | 按 Clippy 改为固定长度数组分组。[API 35 模拟器检查](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49137955013/job/151155994068) 已通过，能从 Room 读取测试书签、合计两台设备的时长、在 APK 内调用 Rust 规则切分 | 模拟器功能检查通过，视觉与跨版本数据仍未完整核对。2 个页面、8 项逻辑、0/497 |
| 空十六进制输入 | 总量不变 | 原版 Hutool 对空字符串分别返回 null 字节数组和空文本。原测试发现实现差异，修正后保留用例重跑 | 2 个页面、8 项逻辑，原版对照 0/497 |
| 订阅收藏夹 | Flutter 接入第 3 个页面，Rust 新增收藏夹分组，共 9 项逻辑 | 新增分组、重名链接、排序、长按取消和分组删除测试。原版完整对照 0/497 | Room、Glide 图片加载及原版订阅阅读页仍由 Android 提供 |
| WebDAV 进度 | 3 个 Flutter 页面、11 项 Rust 逻辑。文字和漫画阅读器、批量同步共用 Rust 进度比较与文件名生成 | 新增 1,296 组位置比较、49 组旧文件名对照，扩充十六进制错误输入，新增 RSS 分组删除后切换的模拟器检查。待 Actions，完整验收 0/497 | 读取、上传、更新 Room、处理时间戳和询问用户仍由 Android 完成，兼容包继续用 Kotlin |
| 首页订阅 | Flutter 接管首页订阅网格、分组和搜索、图标、长按操作、规则订阅与收藏入口，共 4 个页面、11 项 Rust 逻辑 | [上版收藏夹与编码测试通过](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49139500572)，新增同名来源、筛选、删除确认和首页 Room 刷新用例，原版完整验收 0/497 | 首页容器与另外三个标签页、Room 查询、图片解码、单链接脚本和订阅管理保留 Android 实现 |
| 订阅菜单定位 | 累计 4 页、11 项 Rust 逻辑 | [Flutter 控件测试](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49140727285/job/151164801261) 发现长按时取到整个网格，改为使用单个订阅项坐标。上一版 API 35 收藏夹用例已通过 | 依赖范围不变，完整验收 0/497 |
| 原地升级与截图对照 | 4 个 Flutter 页面、11 项 Rust 逻辑 | 增加 Verify 的 upgrade 选项。使用原版工程生成 1.3.1 调试包，在 API 35 上写入离线样本，原版重复采集两次后覆盖安装新版，比较记录、书签、收藏、排序偏好、脚本编码和全屏截图。上版 RSS 菜单修正后 Flutter 控件测试通过 | 尚未验证发布签名、跨系统升级及其他数据，整体验收 0/497。像素差异会作为证据保留，不能以流程通过认定界面一致 |
| 换源后定位章节 | 4 页、13 项 Rust 逻辑。迁移中文数词解析，以及目录范围内按 UTF-16 字符集合相似度、章号与原位置匹配的逻辑 | 新增 1,875 组中文数字、1,680 组目录参数对照，含 0.96 分界、空目录、重复标题与溢出。待 Actions，完整验收 0/497 | 仍由 Java 正则清理章名、Kotlin 计算候选范围并读写书籍，旧系统保留原匹配逻辑 |
| 章号用例排版 | 4 页、13 项 Rust 逻辑 | 按 [Actions 的 rustfmt 输出](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49141741534/job/151168036893) 调整多字节字符串数组所在循环的花括号，重新触发检查 | 旧实现依赖不变，完整验收 0/497 |
| 首页我的 | 累计 5 个 Flutter 页面、13 项 Rust 逻辑。接入主题、Web 服务开关与地址操作、帮助和菜单跳转，使用原资源的翻译、图标与顺序 | [长按菜单修复通过](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49141016433)，[前一版首页订阅的模拟器步骤通过](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49140751446/job/151164886838)。新增订阅与我的往返检查、主题值和服务状态测试。完整验收 0/497 | 主题应用、设置存储、系统服务、书架和发现以及大部分下级页面仍由 Android 提供 |
| 首页发现 | 累计 6 个 Flutter 页面、14 项 Rust 逻辑。迁移发现列表、搜索、分组、单项展开、分类跳转与书源长按操作，Rust 拆分非 JSON 分类 | 新增 486 组分类字符串对照、展开与收起、登录菜单和首页三标签切换测试，待 Actions。完整验收 0/497 | 动态 JS、JSON 分类、缓存、书源管理和分类结果页保留 Android。自定义分类宽度、换行与伸缩尚未逐像素对照 |
| 书架排序 | 累计 6 个 Flutter 页面、15 项 Rust 逻辑。两种书架样式、书架管理与缓存管理共用 Rust 稳定排序，保留只有标签式书架按作者排序的差异 | 新增 JNI 数值与无符号排序键测试、Android 系统中文排序与相同值顺序对照。发现页 Rust、Flutter 测试通过，完整验收 0/497 | 分组筛选、ICU 排序键和书架列表仍由 Android 提供，旧系统继续使用 Kotlin 排序 |
| 书架 JNI 排版 | 6 页、15 项 Rust 逻辑 | [远端检查](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49143134877/job/151172457544) 要求为读取长整型数组的调用换行，按差异修正 | 依赖未变，完整验收 0/497 |
| 升级夹具兼容 | 6 页、15 项 Rust 逻辑 | [首次对照](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49141324484) 已在 API 35 启动原版 100160，读书签时测试误用了新版新增的 DAO 方法。现改用两边都有的 all，升级检查和常规模拟器检查分开排队 | 尚未执行到覆盖安装，完整验收 0/497 |
| 首页书架 | 7 个 Flutter 页面、15 项 Rust 逻辑。两套分组方式共用书架列表、网格、未读标志、刷新和打开入口，首页四个标签的内容均已接入 Flutter | 新增列表、网格、切组、进入文件夹、长按和首页离线样本测试，待 Actions。完整验收 0/497 | 封面仍使用 CoverImageView，分组标题栏、菜单、首页导航、阅读与导入导出仍是 Android。切组手势阈值、切换动画、滚动位置、指示器及内存占用尚未核对 |
| Base64 | 7 个 Flutter 页面、17 项 Rust 逻辑。迁移 Android 常规 Base64 编解码和脚本标准输入，支持 URL 安全字符、取消填充、换行、CRLF | 新增 352 组 JVM 折行及填充对照，升级脚本补充 7 个重载的样本。待 Actions，完整验收 0/497 | 字符集转换、特殊输入和错误路径由平台与 Hutool 保持兼容，API 21 兼容包继续使用原实现 |
| v1.3.1 原地升级样本 | 7 页、17 项 Rust 逻辑 | [API 35 调试签名 100160 → 100390](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49143565687) 已通过两条阅读记录、书签、RSS 收藏与排序偏好断言并生成三页截图。测试 APK 的匿名脚本接口在原包触发 AbstractMethodError，改用目标 APK 的 BookSource 做对照，链接错误直接失败，像素差异先输出 | Room 仍为唯一读写方，签名与全量数据未验收，完整验收 0/497 |
| 共享主题修复 | 累计 7 页、17 项 Rust 逻辑 | [上次截图](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49143565687) 发现工具栏深色主题导致浅色背景正文近乎不可见。按原版正文资源取色，恢复 56dp 工具栏与分组图标，增加正文可见像素检查。同时按 CI 错误将书架私有写入的两个属性设为 final | 需重新构建与截图，前三页仍有视觉差异。原版依赖未变，完整验收 0/497 |
| 书签取色测试 | 7 页、17 项 Rust 逻辑 | [远端控件测试](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49145033796/job/151178611852) 的模拟配置缺少 secondary，补入并明确断言章名颜色 | 仍需与原版截图对照，完整验收 0/497 |
| 搜索合并 | 7 页、18 项 Rust 逻辑。客户端和 WebSocket 搜索共用 Rust 精确与包含匹配、同名同作者合并、去重来源计数和稳定排序 | 新增 208 次分页对照，比较原对象、来源及顺序，待 Actions。完整验收 0/497 | 搜索调度、网络、Room 和 WebSocket 传输仍在 Android，异常 UTF-16 和兼容包保留 Kotlin 路径；尚未压测多书源大批量结果 |
| 搜索界面 | 8 个 Flutter 页面、18 项 Rust 逻辑。接入搜索历史、书架建议、精确搜索、分组和来源、结果分页、停止和书籍详情入口 | [上版 API 35 书架与首页测试通过](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49145060109/job/151178697967)。新增历史词优先显示本地书、再次点击提交、停止与离线历史测试，完整验收 0/497 | 书架与历史查询、搜索调度、封面、书源弹窗和详情保留 Android。输入法、分页手势、多书源实测与视觉差异待对照 |
| 编码样本和界面差异 | 8 页、18 项 Rust 逻辑。四页共用系统导航栏与主题配置，恢复收藏夹末尾分隔线，修正搜索测试对同名输入框与历史标签的定位 | [API 35 升级对照通过](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49145056209/job/151178687841)。7 项脚本方法的 12 个重载样本一致，阅读记录、书签、收藏的重复原版截图均相同，升级后分别有 24457、21365、20690 个像素不同（共 204800，含时钟），修正后待重测。完整验收 0/497 | 旧系统与特殊编码回退仍在使用，Room、图片、书源执行和阅读仍依赖原版 |
| 书籍详情 | 9 个 Flutter 页面、18 项 Rust 逻辑。详情正文接入横竖屏、封面、长按看图、点击作者和书名搜索、换源、分组、目录和书架操作，保留阅读进度回写 | [208 次搜索结果对照和双构建通过](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49145512809)，[搜索控件修正后通过](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49146735028/job/151184057135)。新增横竖屏操作和离线章节详情检查。7 项编码方法样本相同，完整验收 0/497 | 顶部菜单、封面加载、原生弹窗、数据加载、删除、文件操作及阅读跳转保留 Android。横竖屏图像与文字选区行为待原版对照 |
| 模拟连载及未读数 | 累计 9 个 Flutter 页面、20 项 Rust 逻辑。Rust 按原版 Period 的天数分量计算连载可见章节数，保留跨月重置、反向日期和 32 位溢出，接入书架、目录及三种阅读器 | 新增 70560 组日期及 49 组未读数 JVM 对照。修复详情测试数据常量重复键。7 项脚本样本一致，完整验收 0/497 | 平台提供当前日期。兼容包及起始日期缺失继续原路径。计数和界面待远端验证 |
| 章节列表 | 10 个 Flutter 页面、20 项 Rust 逻辑。按 48 章分批取显示标题，标记卷名、锁定、缓存、当前章、更新时间和字数，支持搜索、定位、长按与打开 | [详情横竖屏控件与 Rust 单测通过](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49147504342/job/151186496922)。新增 99 章切页、缓存事件、过滤后跳转和模拟器离线目录用例。7 项编码样本一致，完整验收 0/497 | 仍用原版目录外层、Room、标题替换、缓存文件及单书书签。超长目录性能和滚动位置待对照 |
| 单书书签 | 11 个 Flutter 页面、20 项 Rust 逻辑。复用全部书签的编辑和删除，保留点击返回章节序号与章内位置、长按编辑、搜索和定位 | [目录控件测试通过](https://github.com/farfarfun-read/funread-app-flutter/actions/runs/49147828581/job/151187544855)。新增时间戳选择、长按删除、列表清空和模拟器目录切换用例。7 项编码样本一致，完整验收 0/497 | 保留原版 Room 书签筛选条件，内容匹配可能跨书。导出、阅读器内新建书签、目录工具栏与切页仍依赖 Android |
