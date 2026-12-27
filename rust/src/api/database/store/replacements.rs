use super::{Result, Store};
use rusqlite::{OptionalExtension, params};
use serde::{Deserialize, Serialize};

#[derive(Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
struct Replacement {
    // Android reflection exposes instance fields in DEX name order to Gson.
    #[serde(skip_serializing_if = "Option::is_none")]
    exclude_scope: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    group: Option<String>,
    id: i64,
    is_enabled: bool,
    is_regex: bool,
    name: String,
    order: i32,
    pattern: String,
    replacement: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    scope: Option<String>,
    scope_content: bool,
    scope_title: bool,
    timeout_millisecond: i64,
}

fn compile(pattern: &str) -> Result<fancy_regex::Regex> {
    if pattern.is_empty() || pattern.len() > 8192 {
        return Err("规则为空或过长".into());
    }
    Ok(fancy_regex::RegexBuilder::new(pattern)
        .backtrack_limit(100_000)
        .delegate_size_limit(2 << 20)
        .build()?)
}

impl Replacement {
    fn apply(&self, text: &str) -> Result<String> {
        const LIMIT: usize = 16 << 20;
        if self.pattern.is_empty() || self.replacement.len() > 65536 {
            return Err("替换内容或规则无效".into());
        }
        let mut output = String::new();
        let mut append = |part: &str| -> Result<()> {
            if part.len() > LIMIT - output.len() {
                return Err("替换结果过长".into());
            }
            output.push_str(part);
            Ok(())
        };
        let mut end = 0;
        if self.is_regex {
            use std::time::{Duration, Instant};
            let pattern = compile(&self.pattern)?;
            let start = Instant::now();
            let timeout = if self.timeout_millisecond > 0 {
                self.timeout_millisecond.min(3000)
            } else {
                3000
            };
            static GROUP: std::sync::LazyLock<regex::Regex> = std::sync::LazyLock::new(|| {
                regex::Regex::new(r"\\(.)|\$(?:([0-9]+)|\{(\w+)\})").unwrap()
            });
            let refs: Vec<_> = GROUP.captures_iter(&self.replacement).collect();
            for matched in pattern.captures_iter(text) {
                let matched = matched?;
                if start.elapsed() > Duration::from_millis(timeout as u64) {
                    return Err("替换规则执行超时".into());
                }
                let span = matched.get(0).ok_or("匹配失败")?;
                append(&text[end..span.start()])?;
                let mut from = 0;
                for token in &refs {
                    let field = token.get(0).unwrap();
                    append(&self.replacement[from..field.start()])?;
                    if let Some(literal) = token.get(1) {
                        append(literal.as_str())?;
                    } else {
                        let value = if let Some(id) = token.get(2) {
                            matched.get(id.as_str().parse()?)
                        } else {
                            matched.name(&token[3])
                        };
                        if let Some(value) = value {
                            append(value.as_str())?;
                        }
                    }
                    from = field.end();
                }
                append(&self.replacement[from..])?;
                end = span.end();
            }
        } else {
            for (offset, value) in text.match_indices(&self.pattern) {
                append(&text[end..offset])?;
                append(&self.replacement)?;
                end = offset + value.len();
            }
        }
        append(&text[end..])?;
        Ok(output)
    }
}

fn same(a: &Option<String>, b: &Option<String>) -> bool {
    a.as_deref().unwrap_or_default() == b.as_deref().unwrap_or_default()
}

impl Replacement {
    fn read(r: &rusqlite::Row<'_>) -> rusqlite::Result<Self> {
        Ok(Self {
            id: r.get("id")?,
            name: r.get("name")?,
            group: r.get("group")?,
            pattern: r.get("pattern")?,
            replacement: r.get("replacement")?,
            scope: r.get("scope")?,
            scope_title: r.get("scopeTitle")?,
            scope_content: r.get("scopeContent")?,
            exclude_scope: r.get("excludeScope")?,
            is_enabled: r.get("isEnabled")?,
            is_regex: r.get("isRegex")?,
            timeout_millisecond: r.get("timeoutMillisecond")?,
            order: r.get("sortOrder")?,
        })
    }

    fn same_content(&self, base: &Self) -> bool {
        self.name == base.name
            && self.pattern == base.pattern
            && self.replacement == base.replacement
            && same(&self.scope, &base.scope)
            && same(&self.exclude_scope, &base.exclude_scope)
            && self.scope_title == base.scope_title
            && self.scope_content == base.scope_content
            && self.is_regex == base.is_regex
            && self.timeout_millisecond == base.timeout_millisecond
    }

    fn merge(&mut self, base: &Self, current: Self) -> Result<()> {
        let moved = !same(&self.group, &base.group);
        if base.id != self.id
            || !current.same_content(base)
            || (moved && current.group != base.group)
        {
            return Err("规则已变更，请重新打开".into());
        }
        self.order = current.order;
        self.is_enabled = current.is_enabled;
        if !moved {
            self.group = current.group;
        }
        // The text fields display NULL as an empty string.
        if same(&self.scope, &base.scope) {
            self.scope = current.scope;
        }
        if same(&self.exclude_scope, &base.exclude_scope) {
            self.exclude_scope = current.exclude_scope;
        }
        Ok(())
    }
}

fn export(rows: &[Replacement]) -> Result<Vec<u8>> {
    Ok(crate::codec::pretty_json(&rows, false)?.into_bytes())
}

impl Store {
    pub(crate) fn text_filter(
        &self,
        name: &str,
        origin: &str,
    ) -> Result<impl Fn(String, bool) -> Result<String> + use<>> {
        let rules = self
            .db
            .prepare_cached(&self.catalog.queries["ReplaceRule.findEnabledByScope"])?
            .query_map((name, origin, name, origin), Replacement::read)?
            .collect::<rusqlite::Result<Vec<_>>>()?;
        Ok(move |mut text: String, title: bool| {
            for rule in &rules {
                if if title {
                    rule.scope_title
                } else {
                    rule.scope_content
                } {
                    text = rule.apply(&text).map_err(|e| {
                        format!("替换规则「{}」执行失败，请修改或停用。{e}", rule.name)
                    })?;
                }
            }
            Ok(text)
        })
    }

    pub(crate) fn preview_replacement(input: &str) -> Result<String> {
        let (rule, text): (Replacement, String) = serde_json::from_str(input)?;
        Ok(serde_json::to_string(&rule.apply(&text)?)?)
    }

    pub(super) fn all_replacements(&self) -> Result<Vec<u8>> {
        let mut stmt = self
            .db
            .prepare_cached(&self.catalog.queries["ReplaceRule.all"])?;
        let rows = stmt
            .query_map([], Replacement::read)?
            .collect::<rusqlite::Result<Vec<_>>>()?;
        export(&rows)
    }

    fn write_replacement(&self, query: &str, draft: Replacement) -> Result<()> {
        self.db.execute(
            &self.catalog.queries[query],
            params![
                draft.id,
                draft.name,
                draft.group,
                draft.pattern,
                draft.replacement,
                draft.scope,
                draft.scope_title,
                draft.scope_content,
                draft.exclude_scope,
                draft.is_enabled,
                draft.is_regex,
                draft.timeout_millisecond,
                draft.order
            ],
        )?;
        Ok(())
    }

    fn read_replacement(&self, id: i64) -> Result<Option<Replacement>> {
        let mut statement = self
            .db
            .prepare_cached(&self.catalog.queries["ReplaceRule.findById"])?;
        Ok(statement.query_row([id], Replacement::read).optional()?)
    }

    pub(super) fn replacement_rows(
        &self,
        query: &str,
        ungrouped: bool,
    ) -> Result<Vec<serde_json::Value>> {
        let shortcut = if ungrouped { 4 } else { 0 };
        let (mut stmt, text) =
            self.source_statement("replace_rules", query.to_owned(), shortcut)?;
        let params =
            rusqlite::params_from_iter(std::iter::repeat_n(text.as_str(), stmt.parameter_count()));
        stmt.query_map(params, Replacement::read)?
            .map(|row| Ok(serde_json::to_value(row?)?))
            .collect()
    }

    pub(crate) fn replacement(&self, id: i64) -> Result<String> {
        Ok(serde_json::to_string(&self.read_replacement(id)?)?)
    }

    fn selected_replacement(&self, row: &Replacement) -> Result<Replacement> {
        self.read_replacement(row.id)?
            .filter(|r| r.same_content(row))
            .ok_or_else(|| "所选规则已变更，请重新选择".into())
    }

    pub(super) fn change_replacements(&self, key: &str, input: &[u8]) -> Result<Vec<u8>> {
        let sql = &self.catalog.queries;
        match key {
            "saveReplacement" => {
                let (base, mut draft): (Option<Replacement>, Replacement) =
                    serde_json::from_slice(input)?;
                if draft.pattern.is_empty() {
                    return Err("替换规则为空".into());
                }
                draft.apply("")?;
                let query = match (base, self.read_replacement(draft.id)?) {
                    (Some(base), Some(current)) => {
                        draft.merge(&base, current)?;
                        "replace_rules.update"
                    }
                    (Some(_), None) => return Err("规则已删除，请重新打开".into()),
                    (None, Some(_)) => return Err("规则已存在，请勿覆盖".into()),
                    (None, None) => {
                        draft.order = self
                            .edge("ReplaceRule", false)?
                            .checked_add(1)
                            .ok_or("规则序号超出范围")?;
                        "replace_rules.insert"
                    }
                };
                self.write_replacement(query, draft)?;
            }
            "webReplacement" => {
                let (mut row,): (Replacement,) = serde_json::from_slice(input)?;
                if row.order == i32::MIN {
                    row.order = self.edge("ReplaceRule", false)?.wrapping_add(1);
                }
                self.write_replacement("replace_rules.insert", row)?;
            }
            "timeoutReplacement" => {
                let (base,): (Replacement,) = serde_json::from_slice(input)?;
                let disable = self
                    .read_replacement(base.id)?
                    .is_some_and(|r| r.is_enabled && r.is_regex && r.same_content(&base));
                if disable {
                    self.db
                        .execute(&sql["ReplaceRule.enable"], (false, base.id))?;
                }
                return Ok(serde_json::to_vec(&[disable])?);
            }
            "exportReplacements" => {
                let (mut rows,): (Vec<Replacement>,) = serde_json::from_slice(input)?;
                for row in &mut rows {
                    *row = self.selected_replacement(row)?;
                }
                return export(&rows);
            }
            "moveReplacements" => {
                let (rows, top, mode): (Vec<Replacement>, bool, i32) =
                    serde_json::from_slice(input)?;
                let mut ids = Vec::with_capacity(rows.len());
                for row in &rows {
                    ids.push(self.selected_replacement(row)?.id);
                }
                return self.move_rules("ReplaceRule", ids, &vec![0; rows.len()], top, mode);
            }
            "enableReplacements" | "deleteReplacements" => {
                let (rows, enabled): (Vec<Replacement>, Option<bool>) =
                    serde_json::from_slice(input)?;
                if enabled.is_some() != (key == "enableReplacements") {
                    return Err("无效规则操作".into());
                }
                for row in rows {
                    let current = self.selected_replacement(&row)?;
                    if let Some(value) = enabled {
                        self.db
                            .execute(&sql["ReplaceRule.enable"], (value, row.id))?;
                    } else {
                        if current.group != row.group {
                            return Err("所选规则分组已变更，请重新选择".into());
                        }
                        self.db.execute(&sql["replace_rules.delete"], [row.id])?;
                    }
                }
            }
            _ => return Err("Unknown replacement operation".into()),
        }
        Ok(b"[]".to_vec())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::{Value, json};

    #[test]
    fn web_rules_replace_by_id_and_append_only_when_order_is_unset() -> Result<()> {
        let mut db = Store::open(":memory:", false, "zh_CN", str::cmp)?;
        assert_eq!(db.call("allReplacements", "", &[])?, b"[]");
        db.db.execute(
            "INSERT INTO replace_rules(id,name,pattern,sortOrder) VALUES(1,'old','p',6)",
            [],
        )?;
        let mut rule: Value = serde_json::from_str(&db.replacement(1)?)?;
        db.call("begin", "", &[])?;
        for (id, order) in [(2, i32::MIN), (1, 4)] {
            rule["id"] = json!(id);
            rule["order"] = json!(order);
            rule["name"] = json!("新😀\u{2029}");
            db.call("rules", "webReplacement", &serde_json::to_vec(&[&rule])?)?;
        }
        db.call("commit", "", &[])?;
        let text = String::from_utf8(db.call("allReplacements", "", &[])?)?;
        assert!(text.contains("新😀\\u2029"));
        let all: Value = serde_json::from_str(&text)?;
        assert_eq!(all.as_array().unwrap().len(), 2);
        assert_eq!(all[0]["order"], 4);
        assert_eq!(all[1]["order"], 7);
        Ok(())
    }

    #[test]
    fn export_and_move_share_the_editor_snapshot_check() -> Result<()> {
        let mut s = Store::open(":memory:", false, "zh_CN", str::cmp)?;
        s.db.execute_batch(
            "INSERT INTO replace_rules(id, name, pattern) VALUES(1, 'A', 'a'),(2, 'B', 'b')",
        )?;
        let mut first: Value = serde_json::from_str(&s.replacement(1)?)?;
        let second: Value = serde_json::from_str(&s.replacement(2)?)?;
        s.db.execute(
            "UPDATE replace_rules SET [group]=?,isEnabled=0 WHERE id=1",
            ["<a>\u{2028}"],
        )?;
        s.call("begin", "", &[])?;
        let text = String::from_utf8(s.call(
            "rules",
            "exportReplacements",
            &serde_json::to_vec(&[[&second, &first]])?,
        )?)?;
        assert!(text.starts_with("[\n  {\n    \"id\": 2,\n    \"isEnabled\": true,"));
        assert!(text.contains("    \"group\": \"<a>\\u2028\",\n    \"id\": 1,"));
        assert!(text.contains(r#""group": "<a>\u2028""#));
        assert!(!text.contains("null"));
        assert_eq!(serde_json::from_str::<Value>(&text)?[1]["isEnabled"], false);
        s.call("commit", "", &[])?;
        first["name"] = json!("stale");
        for (key, args) in [
            ("exportReplacements", json!([[first]])),
            ("moveReplacements", json!([[second, first], false, 1])),
        ] {
            s.call("begin", "", &[])?;
            assert!(s.call("rules", key, &serde_json::to_vec(&args)?).is_err());
            assert!(s.call("commit", "", &[]).is_err());
        }
        Ok(())
    }

    #[test]
    fn editor_preserves_concurrent_group_and_order_and_rejects_late_results() -> Result<()> {
        let mut s = Store::open(":memory:", false, "zh_CN", str::cmp)?;
        let id = -9007199254740993i64;
        s.db.execute_batch("INSERT INTO replace_rules(id,name,pattern) VALUES(-9007199254740993,'A','a'),(2,'B','b')")?;
        let initial: Value = serde_json::from_str(&s.replacement(id)?)?;
        let second: Value = serde_json::from_str(&s.replacement(2)?)?;
        assert_eq!(initial["id"], id);
        let mut edited = initial.clone();
        edited["pattern"] = json!("aa");
        edited["scope"] = json!("");
        s.db.execute(
            "UPDATE replace_rules SET [group]='New', sortOrder=91 WHERE id=?",
            [id],
        )?;
        s.call("begin", "", &[])?;
        s.call(
            "rules",
            "saveReplacement",
            &serde_json::to_vec(&(&initial, &edited))?,
        )?;
        assert_eq!(
            s.call(
                "rules",
                "timeoutReplacement",
                &serde_json::to_vec(&[&initial])?
            )?,
            b"[false]"
        );
        s.call("commit", "", &[])?;
        let merged: Value = serde_json::from_str(&s.replacement(id)?)?;
        assert_eq!(merged["group"], "New");
        assert_eq!(merged["order"], 91);
        assert!(merged["scope"].is_null());
        assert_eq!(merged["pattern"], "aa");
        s.call("begin", "", &[])?;
        let batch = serde_json::to_vec(&json!([[second, initial], null]))?;
        assert!(s.call("rules", "deleteReplacements", &batch).is_err());
        assert!(s.call("commit", "", &[]).is_err());
        assert!(s.read_replacement(2)?.is_some());
        Ok(())
    }
}
