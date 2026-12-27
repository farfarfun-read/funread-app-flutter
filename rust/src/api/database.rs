use serde::Deserialize;
use serde_json::Value;
use std::collections::BTreeMap;
use std::sync::LazyLock;

// Schema 75. Reopening must preserve user names, positions and hidden groups.
const DATABASE_OPEN: [&str; 5] = [
    r#"INSERT OR IGNORE INTO book_groups(groupId,groupName,"order",enableRefresh,show) VALUES
        (-1,'全部',-10,1,1),(-2,'本地',-9,0,1),(-3,'音频',-8,1,1),
        (-4,'网络未分组',-7,1,1),(-5,'本地未分组',-6,1,0),(-11,'更新失败',-1,1,1)"#,
    "UPDATE book_sources SET loginUi=NULL WHERE loginUi='null'",
    "UPDATE rssSources SET loginUi=NULL WHERE loginUi='null'",
    "UPDATE httpTTS SET loginUi=NULL WHERE loginUi='null'",
    "UPDATE httpTTS SET concurrentRate='0' WHERE concurrentRate IS NULL",
];

mod store;
pub(crate) use store::{ShelfQuery, Store};

struct Catalog {
    version: i32,
    identity: String,
    create: Vec<String>,
    tracking: Vec<String>,
    book_fields: Vec<String>,
    queries: BTreeMap<String, String>,
}

static CATALOG: LazyLock<Option<Catalog>> = LazyLock::new(catalog);

// The exported 75 schema, including its identity and the exact view text, is the only creation path.
const SCHEMA: &str =
    include_str!("../../../android/app/schemas/com.farfarfun.funread.data.AppDatabase/75.json");
const QUERIES: &str = include_str!("database/queries.json");

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Entity {
    table_name: String,
    create_sql: String,
    fields: Vec<Column>,
    primary_key: PrimaryKey,
    indices: Vec<Index>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Column {
    column_name: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct PrimaryKey {
    auto_generate: bool,
    column_names: Vec<String>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Index {
    create_sql: String,
}

fn statements(table: &Entity, queries: &mut BTreeMap<String, String>) -> Option<()> {
    let name = &table.table_name;
    let columns: Vec<_> = table
        .fields
        .iter()
        .map(|c| c.column_name.as_str())
        .collect();
    let keys = &table.primary_key.column_names;
    let mut values = Vec::new();
    let mut fields = Vec::new();
    let mut update = Vec::new();
    for (i, col) in columns.iter().enumerate() {
        fields.push(format!("[{col}]"));
        let index = i + 1;
        update.push(format!("[{col}]=?{index}"));
        values.push(
            if table.primary_key.auto_generate && keys.iter().any(|key| key.as_str() == *col) {
                "nullif(?,0)"
            } else {
                "?"
            },
        );
    }
    let mut matching = Vec::new();
    let mut deleting = Vec::new();
    for key in keys {
        let index = columns.iter().position(|col| *col == key.as_str())? + 1;
        matching.push(format!("[{key}]=?{index}"));
        deleting.push(format!("[{key}]=?"));
    }
    let mut add = |operation: &str, sql: String| queries.insert(format!("{name}.{operation}"), sql);
    let insert = if name == "rssReadRecords" {
        "IGNORE"
    } else {
        "REPLACE"
    };
    let operation = if insert == "IGNORE" {
        "insertIgnore"
    } else {
        "insert"
    };
    let sql = format!(
        "INTO [{name}] ({}) VALUES ({})",
        fields.join(","),
        values.join(",")
    );
    add(operation, format!("INSERT OR {insert} {sql}"));
    if name == "rssStars" {
        add("insertIgnore", format!("INSERT OR IGNORE {sql}"));
    }
    let replace = matches!(name.as_str(), "servers" | "txtTocRules");
    let conflict = if replace { "REPLACE" } else { "ABORT" };
    add(
        if replace { "updateReplace" } else { "update" },
        format!(
            "UPDATE OR {conflict} [{name}] SET {} WHERE {}",
            update.join(","),
            matching.join(" AND ")
        ),
    );
    add(
        "delete",
        format!("DELETE FROM [{name}] WHERE {}", deleting.join(" AND ")),
    );
    Some(())
}

fn catalog() -> Option<Catalog> {
    let root: Value = serde_json::from_str(SCHEMA).ok()?;
    let schema = &root["database"];
    let tables: Vec<Entity> = serde_json::from_value(schema["entities"].clone()).ok()?;
    let mut queries: BTreeMap<String, String> = serde_json::from_str(QUERIES).ok()?;
    let mut create = Vec::new();
    let mut tracking =
        vec!["CREATE TEMP TABLE IF NOT EXISTS changed_tables (name TEXT PRIMARY KEY)".to_owned()];
    for table in &tables {
        let name = &table.table_name;
        create.push(table.create_sql.replace("${TABLE_NAME}", name));
        for index in &table.indices {
            create.push(index.create_sql.replace("${TABLE_NAME}", name));
        }
        statements(table, &mut queries)?;
        // Connection-local triggers also capture cascading deletes and rollback with the writer.
        for event in ["INSERT", "UPDATE", "DELETE"] {
            tracking.push(format!(
                "CREATE TEMP TRIGGER IF NOT EXISTS [watch_{name}_{event}] AFTER {event} ON [{name}]
                WHEN NOT EXISTS (SELECT 1 FROM changed_tables WHERE name='{name}')
                BEGIN INSERT INTO changed_tables VALUES ('{name}'); END"
            ));
        }
    }
    for view in schema["views"].as_array()? {
        create.push(
            view["createSql"]
                .as_str()?
                .replace("${VIEW_NAME}", view["viewName"].as_str()?),
        );
    }
    for setup in schema["setupQueries"].as_array()? {
        create.push(setup.as_str()?.to_owned());
    }
    Some(Catalog {
        version: schema["version"].as_i64()?.try_into().ok()?,
        identity: schema["identityHash"].as_str()?.to_owned(),
        create,
        tracking,
        book_fields: tables
            .iter()
            .find(|table| table.table_name == "books")?
            .fields
            .iter()
            .map(|field| field.column_name.clone())
            .collect(),
        queries,
    })
}

#[test]
fn schema_keeps_primary_key_order_and_binds_values_separately() {
    let data = CATALOG.as_ref().unwrap();
    assert_eq!(data.version, 75);
    assert_eq!(data.tracking.len(), 64);
    let queries = &data.queries;
    assert_eq!(
        queries["readRecord.delete"],
        "DELETE FROM [readRecord] WHERE [deviceId]=? AND [bookName]=?"
    );
    assert!(queries["replace_rules.insert"].contains("nullif(?,0)"));
    assert!(queries["chapters.update"].ends_with("WHERE [url]=?1 AND [bookUrl]=?5"));
    assert!(queries["Book.saveReaderProgress"].contains("durChapterTime <= ?"));
    assert!(queries["servers.updateReplace"].starts_with("UPDATE OR REPLACE"));
    assert!(queries["rssStars.insertIgnore"].starts_with("INSERT OR IGNORE"));
}
