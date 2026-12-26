import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'about.dart';
import 'aloud_config.dart';
import 'audio.dart';
import 'articles.dart';
import 'auto_read.dart';
import 'bookmarks.dart';
import 'cache.dart';
import 'chapters.dart';
import 'check_source.dart';
import 'rule_list.dart';
import 'dict.dart';
import 'rule_edit.dart';
import 'book_info.dart';
import 'edit_book.dart';
import 'effective_rules.dart';
import 'change_cover.dart';
import 'change_source.dart';
import 'import_rows.dart';
import 'import_files.dart';
import 'chapter_editor.dart';
import 'chapter_options.dart';
import 'shelf_settings.dart';
import 'text_prompt.dart';
import 'explore_books.dart';
import 'favorites.dart';
import 'file_manager.dart';
import 'group_edit.dart';
import 'my.dart';
import 'logs.dart';
import 'manga_footer.dart';
import 'manga_status.dart';
import 'confirmation.dart';
import 'page_keys.dart';
import 'wait.dart';
import 'welcome.dart';
import 'number_picker.dart';
import 'reader_background.dart';
import 'reader_color.dart';
import 'keyboard_assists.dart';
import 'reader_layout.dart';
import 'records.dart';
import 'replace_edit.dart';
import 'restore_ignore.dart';
import 'rule_subscriptions.dart';
import 'rss_history.dart';
import 'reader_menu.dart';
import 'reader_search.dart';
import 'reader_surface.dart';
import 'reader_choice.dart';
import 'export_section.dart';
import 'reader_form.dart';
import 'qr_actions.dart';
import 'source_login.dart';
import 'search.dart';
import 'search_content.dart';
import 'search_scope.dart';
import 'servers.dart';
import 'shelf.dart';
import 'main_navigation.dart';
import 'source_debug.dart';
import 'source_groups.dart';
import 'source_fields.dart';
import 'sources.dart';
import 'tap_grid.dart';
import 'themes.dart';
import 'toc.dart';
import 'fonts.dart';
import 'link_rule.dart';
import 'url_option.dart';
import 'verification.dart';
import 'settings.dart';

void main() => runApp(const FunRead());

class FunRead extends StatelessWidget {
  const FunRead({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    restorationScopeId: WidgetsBinding.instance.platformDispatcher.defaultRouteName == '/readerColor'
        ? 'readerColor' : null,
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    supportedLocales: const [
      Locale('en'),
      Locale('zh'),
      Locale('ja'),
      Locale('es'),
      Locale('vi'),
      Locale('pt'),
    ],
    initialRoute: "/",
    home: switch (WidgetsBinding.instance.platformDispatcher.defaultRouteName) {
      "/welcome" => const WelcomeScreen(),
      "/toc" => const TocScreen(),
      "/bookmarks" => const BookmarksScreen(),
      "/bookmarkEditor" => const BookmarkEditorPanel(),
      "/cache" => const CacheScreen(),
      "/favorites" => const FavoritesScreen(),
      "/favoriteEditor" => const ReaderForm.favorite(),
      "/variableEditor" => const ReaderForm.variable(),
      "/rss" => const SourcesScreen(explore: false),
      "/rssSort" => const RssHeader(),
      "/articles" => const ArticlesScreen(),
      "/rssHistory" => const RssHistoryPanel(),
      "/subscriptions" => const RuleSubscriptionsScreen(),
      "/rules" => const RuleListScreen(),
      "/uploadRule" => const LinkRulePanel(),
      "/coverRule" => const LinkRulePanel(cover: true),
      "/restoreIgnore" => const RestoreIgnorePanel(),
      "/checkSource" => const CheckSourcePanel(),
      "/sourceGroups" => const SourceGroupsPanel(),
      "/sourceFields" => const SourceFieldsPanel(),
      "/codeEditor" => const CodeEditorPanel(),
      "/urlOption" => const UrlOptionPanel(),
      "/dict" => const DictPanel(),
      "/ruleEdit" => const RuleEditPanel(),
      "/replaceEdit" => const ReplaceEditPanel(),
      "/effectiveRules" => const EffectiveRulesPanel(),
      "/importRows" => const ImportRowsPanel(),
      "/openUrl" => const ConfirmationPanel('openUrl'),
      "/fonts" => const FontsPanel(),
      "/themes" => const ThemesPanel(),
      "/numberPicker" => const NumberPickerPanel(),
      "/settings" => const SettingsPanel(),
      "/maintenance" => const ConfirmationPanel('maintenance'),
      "/verification" => const VerificationPanel(),
      "/searchScope" => const SearchScopePanel(),
      "/servers" => const ServersPanel(),
      "/changeCover" => const ChangeCoverGrid(),
      "/changeSource" => const ChangeSourceResults(),
      "/importFiles" => const ImportFilesPanel(),
      "/fileManager" => const FileManagerScreen(),
      "/filePicker" => const FileManagerScreen(picker: true),
      "/fileActions" => const FileActionsPanel(),
      "/chapterEditor" => const ChapterEditorPanel(),
      "/chapterOptions" => const ChapterOptionsPanel(),
      "/shelfSettings" => const ShelfSettingsPanel(),
      "/textPrompt" => const TextPromptPanel(),
      "/groupEdit" => const GroupEditPanel(),
      "/exploreBooks" => const ExploreBooksScreen(),
      "/explore" => const SourcesScreen(explore: true),
      "/my" => const MyScreen(),
      "/logs" => const LogsPanel(),
      "/plainText" => const PlainTextPanel(),
      "/about" => const AboutScreen(),
      "/update" => const UpdatePanel(),
      "/shelf" => const ShelfScreen(),
      "/navigation" => const MainNavigation(),
      "/sourceDebug" => const SourceDebugScreen(),
      "/qrActions" => const QrActions(),
      "/browserActions" => const WebLoginActions.browser(),
      "/webLogin" => const WebLoginActions(),
      "/sourceLogin" => const SourceLoginFields(),
      "/exportSection" => const ExportSectionPanel(),
      "/readerChoice" => const ReaderChoicePanel(),
      "/readerPrompt" => const ConfirmationPanel('readerPrompt'),
      "/readerSurface" => const ReaderSurface(),
      "/readerMenu" => const ReaderMenuPanel(),
      "/readerSearch" => const ReaderSearchPanel(),
      "/search" => const SearchScreen(),
      "/searchContent" => const SearchContentScreen(),
      "/info" => const BookInfoScreen(),
      "/editBook" => const EditBookScreen(),
      "/chapters" => const ChapterListScreen(),
      "/tapGrid" => const TapGridScreen(),
      "/autoRead" => const AutoReadPanel(),
      "/readAloud" => const AutoReadPanel.aloud(),
      "/aloudConfig" => const AloudConfigPanel(),
      "/audio" => const AudioScreen(),
      "/speakEngines" => const AloudConfigPanel.engines(),
      "/pageKeys" => const PageKeysPanel(),
      "/wait" => const WaitPanel(),
      "/shelfLink" => const WaitPanel(shelfLink: true),
      "/readerBackground" => const ReaderBackground(),
      "/readerColor" => const ReaderColor(),
      "/keyboardAssists" => const KeyboardAssists(),
      "/readStyle" => const ReaderLayoutPanel.style(),
      "/padding" => const ReaderLayoutPanel(),
      "/mangaFilter" => const ReaderLayoutPanel.manga(),
      "/mangaFooter" => const MangaFooterPanel(),
      "/mangaStatus" => const MangaStatusPanel(),
      "/tips" => const ReaderLayoutPanel(tips: true),
      _ => const RecordsScreen(),
    },
  );
}
