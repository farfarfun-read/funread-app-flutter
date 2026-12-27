# 页面实现与设备回放

下表记录旧宿主接入 Flutter 时的页面对照，包含历史类名和测试。独立应用从 lib/main.dart 启动，以 lib/library_home.dart 的导航为准。历史入口数不代表当前独立版本已经接通的页面数。


下表按 v1.3.1 的入口定位实现。相同 Flutter 页面可以承接多个旧入口。Flutter 接收正文触控和图片手势，并通过相机插件采集预览帧。WebView、授权、文件和服务仍调用平台接口。清单记录验证范围，实际通过情况见 Actions 的 summary.md，验收结论见 [复现清单](parity.md)。

回放列默认对应四阶段截图名。以 clean- 开头的是新装截图，components 和 shared 是设备行为报告。浏览器的四条路由由 Chrome 交叉回放。只完成某一状态的回放不代表该页面所有操作和视觉细节都已验收。

## Android Activity

|原入口|Flutter 文件|回放|
|---|---|---|
|.ui.welcome.WelcomeActivity|lib/welcome.dart|privacy|
|.ui.welcome.Launcher1|lib/welcome.dart|components|
|.ui.main.MainActivity|lib/main_navigation.dart|clean-mainShelf|
|.ui.book.read.ReadBookActivity|lib/reader_surface.dart|reader|
|.ui.book.manga.ReadMangaActivity|lib/manga_status.dart|mangaView|
|.ui.book.info.BookInfoActivity|lib/book_info.dart|info|
|.ui.book.info.edit.BookInfoEditActivity|lib/edit_book.dart|edit|
|com.farfarfun.funread.ui.book.audio.AudioPlayActivity|lib/audio.dart|audio|
|com.farfarfun.funread.lib.permission.PermissionActivity|lib/confirmation.dart|permission|
|.ui.qrcode.QrCodeActivity|lib/qr_actions.dart|qrScan|
|.ui.rss.subscription.RuleSubActivity|lib/rule_subscriptions.dart|subscriptions|
|.ui.book.source.edit.BookSourceEditActivity|lib/source_fields.dart|sourceEdit|
|.ui.rss.source.edit.RssSourceEditActivity|lib/source_fields.dart|rssEdit|
|.ui.replace.edit.ReplaceEditActivity|lib/replace_edit.dart|replaceEdit|
|.ui.config.ConfigActivity|lib/settings.dart|otherSettings|
|.ui.book.search.SearchActivity|lib/search.dart|searchHistory|
|.ui.about.AboutActivity|lib/about.dart|about|
|.ui.book.source.manage.BookSourceActivity|lib/rule_list.dart|sourceList|
|.ui.rss.source.manage.RssSourceActivity|lib/rule_list.dart|rssList|
|.ui.book.toc.rule.TxtTocRuleActivity|lib/rule_list.dart|tocRules|
|.ui.replace.ReplaceRuleActivity|lib/rule_list.dart|replaceList|
|.ui.book.manage.BookshelfManageActivity|lib/rule_list.dart|shelfManage|
|.ui.book.source.debug.BookSourceDebugActivity|lib/source_debug.dart|clean-debugBook|
|.ui.book.toc.TocActivity|lib/toc.dart|chapters|
|.ui.book.searchContent.SearchContentActivity|lib/search_content.dart|clean-searchContent|
|.ui.rss.article.RssSortActivity|lib/articles.dart|clean-articles|
|.ui.rss.read.ReadRssActivity|lib/source_login.dart|rssReading|
|.ui.book.import.local.ImportBookActivity|lib/import_files.dart|localFiles|
|.ui.book.import.remote.RemoteBookActivity|lib/import_files.dart|remoteFiles|
|.ui.book.explore.ExploreShowActivity|lib/explore_books.dart|clean-discovery|
|.ui.rss.source.debug.RssSourceDebugActivity|lib/source_debug.dart|clean-debugRss|
|.ui.rss.favorites.RssFavoritesActivity|lib/favorites.dart|favorites|
|.ui.book.bookmark.AllBookmarkActivity|lib/bookmarks.dart|bookmarks|
|.ui.book.cache.CacheActivity|lib/cache.dart|cache|
|.ui.browser.WebViewActivity|lib/source_login.dart|browser|
|com.farfarfun.funread.ui.login.SourceLoginActivity|lib/source_login.dart|webLogin|
|.ui.about.ReadRecordActivity|lib/records.dart|records|
|.ui.dict.rule.DictRuleActivity|lib/rule_list.dart|dictionary|
|.ui.file.FileManageActivity|lib/file_manager.dart|fileManager|
|.ui.file.HandleFileActivity|lib/file_manager.dart|fileActions|
|.receiver.SharedReceiverActivity|lib/search.dart|shared|
|.ui.association.OnLineImportActivity|lib/import_rows.dart|importSources|
|.ui.association.VerificationCodeActivity|lib/verification.dart|verification|
|.ui.association.OpenUrlConfirmActivity|lib/confirmation.dart|openUrl|
|.ui.association.FileAssociationActivity|lib/wait.dart|association|

## UI 目录的 Fragment

|原入口|Flutter 文件|回放|
|---|---|---|
|ui/about/AboutFragment.kt|lib/about.dart|about|
|ui/book/toc/BookmarkFragment.kt|lib/bookmarks.dart|clean-tocBookmarks|
|ui/book/toc/ChapterListFragment.kt|lib/chapters.dart|chapters|
|ui/config/BackupConfigFragment.kt|lib/settings.dart|backupSettings|
|ui/config/CoverConfigFragment.kt|lib/settings.dart|coverConfig|
|ui/config/OtherConfigFragment.kt|lib/settings.dart|otherSettings|
|ui/config/ThemeConfigFragment.kt|lib/settings.dart|themeSettings|
|ui/config/WelcomeConfigFragment.kt|lib/settings.dart|welcomeConfig|
|ui/login/WebViewLoginFragment.kt|lib/source_login.dart|webLogin|
|ui/main/bookshelf/BaseBookshelfFragment.kt|lib/shelf.dart|clean-mainShelf|
|ui/main/bookshelf/style1/books/BooksFragment.kt|lib/shelf.dart|clean-mainShelf|
|ui/main/explore/ExploreFragment.kt|lib/sources.dart|clean-mainExplore|
|ui/main/my/MyFragment.kt|lib/my.dart|clean-mainMy|
|ui/main/rss/RssFragment.kt|lib/sources.dart|clean-mainRss|
|ui/qrcode/QrCodeFragment.kt|lib/qr_actions.dart|qrScan|
|ui/rss/article/RssArticlesFragment.kt|lib/articles.dart|clean-articles|
|ui/rss/favorites/RssFavoritesFragment.kt|lib/favorites.dart|favorites|

## UI 目录的 Dialog

|原入口|Flutter 文件|回放|
|---|---|---|
|ui/about/AppLogDialog.kt|lib/logs.dart|appLogs|
|ui/about/CrashLogsDialog.kt|lib/logs.dart|crashes|
|ui/about/UpdateDialog.kt|lib/about.dart|update|
|ui/association/AddToBookshelfDialog.kt|lib/wait.dart|shelfLink|
|ui/association/ImportBookSourceDialog.kt|lib/import_rows.dart|importSources|
|ui/association/ImportDictRuleDialog.kt|lib/import_rows.dart|dictRulePreview|
|ui/association/ImportHttpTtsDialog.kt|lib/import_rows.dart|httpTTSPreview|
|ui/association/ImportReplaceRuleDialog.kt|lib/import_rows.dart|replaceRulePreview|
|ui/association/ImportRssSourceDialog.kt|lib/import_rows.dart|rssSourcePreview|
|ui/association/ImportThemeDialog.kt|lib/import_rows.dart|themePreview|
|ui/association/ImportTxtTocRuleDialog.kt|lib/import_rows.dart|tocPreview|
|ui/association/OpenUrlConfirmDialog.kt|lib/confirmation.dart|openUrl|
|ui/association/VerificationCodeDialog.kt|lib/verification.dart|verification|
|ui/book/bookmark/BookmarkDialog.kt|lib/bookmarks.dart|bookmarkEditor|
|ui/book/changecover/ChangeCoverDialog.kt|lib/change_cover.dart|changeCover|
|ui/book/changesource/ChangeBookSourceDialog.kt|lib/change_source.dart|changeBook|
|ui/book/changesource/ChangeChapterSourceDialog.kt|lib/change_source.dart|changeChapter|
|ui/book/group/GroupEditDialog.kt|lib/group_edit.dart|bookGroupEdit|
|ui/book/group/GroupManageDialog.kt|lib/rule_list.dart|bookGroups|
|ui/book/group/GroupSelectDialog.kt|lib/rule_list.dart|bookGroupSelect|
|ui/book/import/remote/ServerConfigDialog.kt|lib/rule_edit.dart|serverEditor|
|ui/book/import/remote/ServersDialog.kt|lib/servers.dart|servers|
|ui/book/manage/SourcePickerDialog.kt|lib/sources.dart|pickSource|
|ui/book/manga/config/MangaColorFilterDialog.kt|lib/reader_layout.dart|mangaColor|
|ui/book/manga/config/MangaEpaperDialog.kt|lib/reader_layout.dart|mangaInk|
|ui/book/manga/config/MangaFooterSettingDialog.kt|lib/manga_footer.dart|mangaFooter|
|ui/book/read/ContentEditDialog.kt|lib/chapter_editor.dart|chapterEditor|
|ui/book/read/EffectiveReplacesDialog.kt|lib/effective_rules.dart|effective|
|ui/book/read/config/AutoReadDialog.kt|lib/auto_read.dart|auto|
|ui/book/read/config/BgTextConfigDialog.kt|lib/reader_background.dart|readerBackground|
|ui/book/read/config/ClickActionConfigDialog.kt|lib/tap_grid.dart|grid|
|ui/book/read/config/HttpTtsEditDialog.kt|lib/source_fields.dart|ttsEditor|
|ui/book/read/config/MoreConfigDialog.kt|lib/settings.dart|readerSettings|
|ui/book/read/config/PaddingConfigDialog.kt|lib/reader_layout.dart|padding|
|ui/book/read/config/PageKeyDialog.kt|lib/page_keys.dart|keys|
|ui/book/read/config/ReadAloudConfigDialog.kt|lib/aloud_config.dart|aloudConfig|
|ui/book/read/config/ReadAloudDialog.kt|lib/auto_read.dart|playback|
|ui/book/read/config/ReadStyleDialog.kt|lib/reader_layout.dart|readerStyle|
|ui/book/read/config/SpeakEngineDialog.kt|lib/aloud_config.dart|speechEngines|
|ui/book/read/config/TipConfigDialog.kt|lib/reader_layout.dart|tips|
|ui/book/search/SearchScopeDialog.kt|lib/search_scope.dart|scopeGroups|
|ui/book/source/manage/GroupManageDialog.kt|lib/source_groups.dart|sourceGroups|
|ui/book/toc/rule/TxtTocRuleDialog.kt|lib/rule_list.dart|tocPicker|
|ui/book/toc/rule/TxtTocRuleEditDialog.kt|lib/rule_edit.dart|tocEdit|
|ui/config/CoverRuleConfigDialog.kt|lib/link_rule.dart|coverRule|
|ui/config/ThemeListDialog.kt|lib/themes.dart|themes|
|ui/dict/DictDialog.kt|lib/dict.dart|lookup|
|ui/dict/rule/DictRuleEditDialog.kt|lib/rule_edit.dart|dictEdit|
|ui/file/FilePickerDialog.kt|lib/file_manager.dart|filePicker|
|ui/font/FontSelectDialog.kt|lib/fonts.dart|fontList|
|ui/login/SourceLoginDialog.kt|lib/source_login.dart|sourceLogin|
|ui/replace/GroupManageDialog.kt|lib/source_groups.dart|ruleGroups|
|ui/rss/article/ReadRecordDialog.kt|lib/rss_history.dart|rssHistory|
|ui/rss/favorites/RssFavoritesDialog.kt|lib/reader_form.dart|rssFavoriteEdit|
|ui/rss/source/manage/GroupManageDialog.kt|lib/source_groups.dart|rssGroups|
|ui/widget/dialog/CodeDialog.kt|lib/source_fields.dart|importCode|
|ui/widget/dialog/PhotoDialog.kt|lib/photo.dart|photoZoom|
|ui/widget/dialog/TextDialog.kt|lib/logs.dart|markdown|
|ui/widget/dialog/TextListDialog.kt|lib/logs.dart|textList|
|ui/widget/dialog/UrlOptionDialog.kt|lib/url_option.dart|urlOption|
|ui/widget/dialog/VariableDialog.kt|lib/reader_form.dart|sourceVariable|
|ui/widget/dialog/WaitDialog.kt|lib/wait.dart|waitProgress|
|ui/widget/number/NumberPickerDialog.kt|lib/number_picker.dart|fontScale|

## 浏览器页面

|原入口|Flutter 文件|回放|
|---|---|---|
|#/|browser/lib/main.dart|browser|
|#/chapter|browser/lib/chapter.dart|browser|
|#/bookSource|browser/lib/sources.dart|browser|
|#/rssSource|browser/lib/sources.dart|browser|
