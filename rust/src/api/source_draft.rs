use super::{complete::complete, content::rule_flag};
use crate::codec::kotlin_space;
use serde::Deserialize;
use serde_json::{Map, Value};
use std::collections::{BTreeMap, BTreeSet};

type Object = Map<String, Value>;
type Fields = BTreeMap<String, String>;

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct Request {
    source: Object,
    tabs: Vec<Fields>,
    rss: bool,
    options: (bool, bool, bool, i32),
    auto_complete: bool,
    fold_long_s: bool,
    image_classes: BTreeSet<String>,
}

#[derive(Clone, Copy)]
enum Field {
    Raw,
    Required,
    Flag,
    Rule(i32),
}
use Field::*;

const COMMON: &[&str] = &[
    "loginUrl",
    "loginUi",
    "coverDecodeJs",
    "header",
    "concurrentRate",
    "variableComment",
    "jsLib",
];
const DETAILS: &[&str] = &[
    "name",
    "author",
    "kind",
    "intro",
    "wordCount",
    "lastChapter",
];

struct Editor {
    auto_complete: bool,
    fold_long_s: bool,
    image_classes: BTreeSet<String>,
}

impl Editor {
    fn apply(
        &self,
        source: &mut Object,
        group: &str,
        tab: &Fields,
        parent: &str,
        fields: &[(Field, &[&str])],
    ) -> Option<()> {
        let target = if group.is_empty() {
            source
        } else {
            source
                .entry(group)
                .or_insert_with(|| Value::Object(Map::new()))
                .as_object_mut()?
        };
        for &(kind, keys) in fields {
            for &key in keys {
                // An omitted field is untouched. An explicit blank clears a previous value.
                let Some(value) = tab.get(key) else { continue };
                let blank = value.encode_utf16().all(kotlin_space);
                let result = match kind {
                    Required if blank => Value::from(""),
                    Flag => Value::Bool(rule_flag(
                        &value.encode_utf16().collect::<Vec<_>>(),
                        false,
                        self.fold_long_s,
                    )),
                    _ if blank => Value::Null,
                    Rule(mode) if self.auto_complete => Value::String(complete(
                        value,
                        target
                            .get(parent)
                            .and_then(Value::as_str)
                            .unwrap_or_default(),
                        mode,
                        &self.image_classes,
                    )),
                    _ => Value::String(value.clone()),
                };
                target.insert(key.to_owned(), result);
            }
        }
        Some(())
    }
}

pub(crate) fn edit(input: &[u8]) -> Option<String> {
    let Request {
        mut source,
        tabs,
        rss,
        options,
        auto_complete,
        fold_long_s,
        image_classes,
    } = serde_json::from_slice(input).ok()?;
    let (enabled, explore, cookies, kind) = options;
    source.insert("enabled".into(), enabled.into());
    source.insert("enabledCookieJar".into(), cookies.into());
    let editor = Editor {
        auto_complete,
        fold_long_s,
        image_classes,
    };
    match (rss, tabs.as_slice()) {
        (false, [base, search, explore_tab, info, toc, content]) => {
            source.insert("enabledExplore".into(), explore.into());
            let kind = if (0..=3).contains(&kind) { kind } else { 0 };
            source.insert("bookSourceType".into(), kind.into());
            editor.apply(
                &mut source,
                "",
                base,
                "",
                &[
                    (Required, &["bookSourceUrl", "bookSourceName"]),
                    (Raw, COMMON),
                    (
                        Raw,
                        &[
                            "bookSourceGroup",
                            "bookSourceComment",
                            "loginCheckJs",
                            "bookUrlPattern",
                        ],
                    ),
                ],
            )?;
            editor.apply(&mut source, "", search, "", &[(Raw, &["searchUrl"])])?;
            editor.apply(&mut source, "", explore_tab, "", &[(Raw, &["exploreUrl"])])?;
            editor.apply(
                &mut source,
                "ruleSearch",
                search,
                "",
                &[(Raw, &["checkKeyWord"])],
            )?;
            for (group, tab) in [("ruleSearch", search), ("ruleExplore", explore_tab)] {
                editor.apply(
                    &mut source,
                    group,
                    tab,
                    "bookList",
                    &[
                        (Raw, &["bookList"]),
                        (Rule(1), DETAILS),
                        (Rule(3), &["coverUrl"]),
                        (Rule(2), &["bookUrl"]),
                    ],
                )?;
            }
            editor.apply(
                &mut source,
                "ruleBookInfo",
                info,
                "init",
                &[
                    (Raw, &["init", "canReName"]),
                    (Rule(1), DETAILS),
                    (Rule(1), &["downloadUrls"]),
                    (Rule(3), &["coverUrl"]),
                    (Rule(2), &["tocUrl"]),
                ],
            )?;
            editor.apply(
                &mut source,
                "ruleToc",
                toc,
                "chapterList",
                &[
                    (
                        Raw,
                        &[
                            "preUpdateJs",
                            "chapterList",
                            "formatJs",
                            "isVolume",
                            "updateTime",
                            "isVip",
                            "isPay",
                        ],
                    ),
                    (Rule(1), &["chapterName"]),
                    (Rule(2), &["chapterUrl", "nextTocUrl"]),
                ],
            )?;
            editor.apply(
                &mut source,
                "ruleContent",
                content,
                "",
                &[
                    (Rule(1), &["content", "title"]),
                    (Rule(2), &["nextContentUrl"]),
                    (
                        Raw,
                        &[
                            "webJs",
                            "sourceRegex",
                            "replaceRegex",
                            "imageStyle",
                            "imageDecode",
                            "payAction",
                        ],
                    ),
                ],
            )?;
        }
        (true, [base, list, web]) => {
            source.insert("singleUrl".into(), explore.into());
            editor.apply(
                &mut source,
                "",
                base,
                "",
                &[
                    (Required, &["sourceName", "sourceUrl", "sourceIcon"]),
                    (Raw, COMMON),
                    (Raw, &["sourceGroup", "sourceComment", "sortUrl"]),
                ],
            )?;
            editor.apply(
                &mut source,
                "",
                list,
                "ruleArticles",
                &[
                    (Raw, &["ruleArticles"]),
                    (Rule(2), &["ruleNextPage"]),
                    (
                        Rule(1),
                        &["ruleTitle", "rulePubDate", "ruleDescription", "ruleLink"],
                    ),
                    (Rule(3), &["ruleImage"]),
                ],
            )?;
            editor.apply(
                &mut source,
                "",
                web,
                "ruleArticles",
                &[
                    (Flag, &["enableJs", "loadWithBaseUrl"]),
                    (Rule(1), &["ruleContent"]),
                    (
                        Raw,
                        &[
                            "style",
                            "injectJs",
                            "contentWhitelist",
                            "contentBlacklist",
                            "shouldOverrideUrlLoading",
                        ],
                    ),
                ],
            )?;
        }
        _ => return None,
    }
    serde_json::to_string(&source).ok()
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn draft(source: Value, tabs: Value, rss: bool, auto: bool) -> Option<Value> {
        let request = json!({
            "source": source,
            "tabs": tabs,
            "rss": rss,
            "options": [false, true, false, 20],
            "autoComplete": auto,
            "foldLongS": true,
            "imageClasses": ["书"]
        });
        let result = crate::api::json(10, &serde_json::to_vec(&request).unwrap())?;
        serde_json::from_str(&result).ok()
    }

    #[test]
    fn book_rules_keep_hidden_state_and_clear_only_submitted_blanks() {
        let original = json!({
            "bookSourceUrl": "keep",
            "bookSourceGroup": "clear",
            "ruleSearch": {"updateTime": "hidden", "author": "keep"},
            "ruleReview": {"avatarRule": "untouched"},
            "lastUpdateTime": i64::MAX
        });
        let tabs = json!([
            {"bookSourceName":" 雪😀 ", "bookSourceGroup":"　", "lastUpdateTime":"0"},
            {"name":"h1", "bookList":"$.items", "searchUrl":"url", "updateTime":"ignore"},
            {"name":"img.书", "coverUrl":"img", "bookUrl":"//a", "checkKeyWord":"ignore"},
            {"init":"div", "downloadUrls":"a", "tocUrl":"a"},
            {"chapterList":"@js:x", "chapterUrl":"a", "updateTime":"span"},
            {"content":"img[1]||img[2]", "title":"a\n", "nextContentUrl":"a"}
        ]);
        let book = draft(original, tabs, false, true).unwrap();
        assert_eq!(book["bookSourceName"], " 雪😀 ");
        assert_eq!(book["bookSourceUrl"], "keep");
        assert_eq!(book["bookSourceGroup"], Value::Null);
        assert_eq!(book["lastUpdateTime"], i64::MAX);
        assert_eq!(book["bookSourceType"], 0);
        assert_eq!(book["searchUrl"], "url");
        assert_eq!(book["ruleSearch"]["name"], "h1");
        assert_eq!(book["ruleSearch"]["author"], "keep");
        assert_eq!(book["ruleSearch"]["updateTime"], "hidden");
        assert_eq!(book["ruleReview"]["avatarRule"], "untouched");
        assert_eq!(book["ruleExplore"]["coverUrl"], "img@src");
        assert_eq!(book["ruleExplore"]["name"], "img.书@alt");
        assert_eq!(book["ruleExplore"]["bookUrl"], "//a//@href");
        assert!(book["ruleExplore"].get("checkKeyWord").is_none());
        assert_eq!(book["ruleBookInfo"]["downloadUrls"], "a@text");
        assert_eq!(book["ruleBookInfo"]["tocUrl"], "a@href");
        assert_eq!(book["ruleToc"]["chapterUrl"], "a");
        assert_eq!(book["ruleToc"]["updateTime"], "span");
        assert_eq!(book["ruleContent"]["content"], "img[1]@text||img[2]@alt");
        assert_eq!(book["ruleContent"]["title"], "a@text\n@text");
        assert_eq!(book["ruleContent"]["nextContentUrl"], "a@href");
    }

    #[test]
    fn feed_uses_list_parent_and_platform_checkbox_rules() {
        let source = json!({"sourceIcon":"clear", "loginCheckJs":"keep"});
        let tabs = json!([
            {"sourceIcon":"\t", "loginCheckJs":"ignore"},
            {"ruleArticles":"li", "ruleNextPage":"a", "ruleLink":"a", "ruleImage":"img"},
            {"enableJs":" falſe ", "loadWithBaseUrl":"yes", "ruleContent":"div"}
        ]);
        let feed = draft(source.clone(), tabs.clone(), true, true).unwrap();
        assert_eq!(feed["singleUrl"], true);
        assert_eq!(feed["enabledCookieJar"], false);
        assert_eq!(feed["sourceIcon"], "");
        assert_eq!(feed["loginCheckJs"], "keep");
        assert_eq!(feed["enableJs"], false);
        assert_eq!(feed["loadWithBaseUrl"], true);
        assert_eq!(feed["ruleLink"], "a@text");
        assert_eq!(feed["ruleImage"], "img@src");
        assert_eq!(feed["ruleNextPage"], "a@href");
        assert_eq!(feed["ruleContent"], "div@text");
        let raw = draft(source, tabs, true, false).unwrap();
        assert_eq!(raw["ruleNextPage"], "a");
        let complex = json!([{}, {"ruleArticles":"$.items"}, {"ruleContent":"div"}]);
        let output = draft(json!({}), complex, true, true).unwrap();
        assert_eq!(output["ruleContent"], "div");
    }

    #[test]
    fn malformed_or_incomplete_tabs_cannot_replace_the_source() {
        assert!(draft(json!({}), json!([{}, {}, {}]), false, true).is_none());
        assert!(draft(json!({}), json!([{}, {}, {"enableJs":1}]), true, true).is_none());
        assert!(edit(b"{}").is_none());
    }
}
