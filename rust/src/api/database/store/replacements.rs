use super::{Result, Store};
use rusqlite::{OptionalExtension, params};
use serde::{Deserialize, Serialize};

#[derive(Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
struct Replacement {
    id: i64,
    name: String,
    group: Option<String>,
    pattern: String,
    replacement: String,
    scope: Option<String>,
    scope_title: bool,
    scope_content: bool,
    exclude_scope: Option<String>,
    is_enabled: bool,
    is_regex: bool,
    timeout_millisecond: i64,
    order: i32,
}

fn same(a: &Option<String>, b: &Option<String>) -> bool {
    a.as_deref().unwrap_or_default() == b.as_deref().unwrap_or_default()
}

impl Replacement {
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

impl Store {
    fn read_replacement(&self, id: i64) -> Result<Option<Replacement>> {
        let mut statement = self
            .db
            .prepare_cached(&self.catalog.queries["ReplaceRule.findById"])?;
        Ok(statement
            .query_row([id], |r| {
                Ok(Replacement {
                    id,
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
            })
            .optional()?)
    }

    pub(crate) fn replacement(&self, id: i64) -> Result<String> {
        Ok(serde_json::to_string(&self.read_replacement(id)?)?)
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
                let query = match (base, self.read_replacement(draft.id)?) {
                    (Some(base), Some(current)) => {
                        draft.merge(&base, current)?;
                        "replace_rules.update"
                    }
                    (Some(_), None) => return Err("规则已删除，请重新打开".into()),
                    (None, Some(_)) => return Err("规则已存在，请勿覆盖".into()),
                    (None, None) => {
                        let max: Option<i32> =
                            self.db
                                .query_row(&sql["ReplaceRule.maxOrder"], [], |r| r.get(0))?;
                        draft.order = max
                            .unwrap_or_default()
                            .checked_add(1)
                            .ok_or("规则序号超出范围")?;
                        "replace_rules.insert"
                    }
                };
                self.db.execute(
                    &sql[query],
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
            "enableReplacements" | "deleteReplacements" => {
                let (rows, enabled): (Vec<Replacement>, Option<bool>) =
                    serde_json::from_slice(input)?;
                if enabled.is_some() != (key == "enableReplacements") {
                    return Err("无效规则操作".into());
                }
                for row in rows {
                    let current = self
                        .read_replacement(row.id)?
                        .filter(|r| r.same_content(&row))
                        .ok_or("所选规则已变更，请重新选择")?;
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
