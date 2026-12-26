"""Expected captures for each independent four-phase replay."""
import json
import os
import sys

reader_panels = ("reader", "grid", "readerMenu", "readerBrowser", "readerChapter", "readerCloud", "readerCache", "readerSimulation", "auto", "pageAnimation", "imageStyle", "playback", "playbackTimer", "keys", "readerSearch", "readerStyle", "fontList", "systemFont", "readerIndent", "readerBackground", "readerStyleName", "readerSettings", "keepLight", "padding", "tips", "aloudConfig", "aloudEnabled", "aloudDisabled", "effective", "chapterEditor", "chapterTitle")
panels = {
    "library": "records bookmarks favorites rssHistory subscriptions cache exportType exportName exportCharset "
               "exportSection exportSectionReopened dictionary dictionaryLater dictEdit lookup tocRules "
               "tocRulesLater tocEdit tocPicker shelfManage bookGroups bookGroupSelect bookGroupEdit edit edited",
    "reader": "info chapters " + " ".join(reader_panels),
    "sources": "sourceList changeBook changeChapter changeToc changeCover sourceLogin webLogin sourceEdit rssEdit "
               "sourceVariable rssVariable bookVariable urlOption sourceGroups sourceGroupName pickSource rssList rssGroups "
               "rssReading rssShelfLink rssReopened rssFavoriteEdit checkSource",
    "links": "openUrl deleteSource filePicker fileActions qrScan manualPath folderPicker",
    "imports": "importSources importGroup "
               "importCode shelfLink rssSourcePreview replaceRulePreview httpTTSPreview dictRulePreview themePreview tocPreview",
    "dialogs": "about update markdown appLogs crashes plainText textList photo photoZoom waitProgress speechEngines "
               "speechEnginesLater audio audioTimer verification browser scopeGroups scopeSources searchHistory "
               "bookmarkEditor bookmarkEditorLater mangaInk mangaColor mangaFooter",
    "settings": "privacy permission association replaceList ruleGroups replaceEdit ttsEditor serverEditor servers restoreIgnore backupSettings webDavDevice "
                "uploadRule coverConfig coverRule themes themeSettings iconPicker fontScale backgroundActions "
                "backgroundBlur themeName welcomeConfig welcomeImage cleanCache otherSettings languagePicker "
                "clearWebViewData shrinkDatabase localFiles remoteFiles fileManager",
    "storage": "mangaView mangaTint mangaMenu",
}
if __name__ == "__main__":
    if sys.argv[1] == "matrix":
        options = json.loads(os.environ["OPTIONS"])
        modes = ["screens-0", "screens-1", "screens-2"]
        if options["upgrade"]:
            selected = [name for name in ("browser", "reader", "sources", "dialogs") if options[name]]
            if "sources" in selected:
                selected.extend(("imports", "links"))
            modes = selected or [*panels, "browser", *modes]
        print("modes=" + json.dumps(modes))
    else:
        print(panels[sys.argv[1]])
