use base64::{Engine, engine::general_purpose::STANDARD};
use encoding_rs::Encoding;
use roxmltree::{Document, Node, ParsingOptions};
use serde_json::json;

pub(super) fn decode(bytes: &[u8]) -> Option<String> {
    let (label, data): (&str, &str) = serde_json::from_slice(bytes).ok()?;
    let data = STANDARD.decode(data).ok()?;
    let encoding = Encoding::for_bom(&data)
        .map(|v| v.0)
        .or_else(|| Encoding::for_label(label.as_bytes()))
        .or_else(|| Encoding::for_label(crate::charset::detect(&data).as_bytes()))?;
    let (text, _, errors) = encoding.decode(&data);
    if errors {
        return None;
    }
    serde_json::to_string(&text).ok()
}

fn field(row: Node<'_, '_>, names: &[&str]) -> Option<String> {
    names.iter().find_map(|name| {
        let node = row
            .children()
            .find(|c| c.is_element() && c.tag_name().name() == *name)?;
        let text = node
            .descendants()
            .filter(Node::is_text)
            .filter_map(|n| n.text())
            .collect::<String>();
        (!text.trim().is_empty()).then(|| text.trim().to_owned())
    })
}

pub(super) fn parse(bytes: &[u8]) -> Option<String> {
    let body: String = serde_json::from_slice(bytes).ok()?;
    let xml = Document::parse_with_options(
        &body,
        ParsingOptions {
            nodes_limit: 250_000,
            ..ParsingOptions::default()
        },
    )
    .ok()?;
    if !matches!(xml.root_element().tag_name().name(), "feed" | "rss" | "RDF") {
        return None;
    }
    let mut items = Vec::new();
    for row in xml
        .descendants()
        .filter(|n| n.is_element() && matches!(n.tag_name().name(), "item" | "entry"))
    {
        let link = row
            .children()
            .find_map(|child| {
                if child.tag_name().name() == "link"
                    && child.attribute("rel").unwrap_or("alternate") == "alternate"
                {
                    child.attribute("href").map(str::to_owned)
                } else {
                    None
                }
            })
            .or_else(|| field(row, &["link", "guid", "id"]));
        let Some(link) = link else {
            continue;
        };
        let image = row.children().find_map(|node| {
            if node.tag_name().name() == "thumbnail"
                || (matches!(node.tag_name().name(), "content" | "enclosure")
                    && node
                        .attribute("type")
                        .is_some_and(|t| t.starts_with("image/")))
            {
                node.attribute("url")
            } else {
                None
            }
        });
        items.push(json!({
            "title": field(row, &["title"]).unwrap_or_else(||link.clone()), "link":link,
            "pubDate":field(row, &["pubDate","published","updated","date"]),
            "description":field(row,&["description","summary"]), "content":field(row,&["encoded","content"]), "image":image,
        }));
    }
    serde_json::to_string(&items).ok()
}

#[test]
fn feeds_preserve_cdata_and_skip_self_links_and_dtds() {
    let xml = r#"<feed xmlns="http://www.w3.org/2005/Atom"><entry><title>A &amp; B</title><link rel="self" href="feed"/><link href="/read"/><content><![CDATA[<p>text</p>]]></content></entry></feed>"#;
    let parsed = parse(&serde_json::to_vec(xml).unwrap()).unwrap();
    let data: serde_json::Value = serde_json::from_str(&parsed).unwrap();
    assert_eq!(data[0]["title"], "A & B");
    assert_eq!(data[0]["link"], "/read");
    assert_eq!(data[0]["content"], "<p>text</p>");
    assert!(parse(br#""<!DOCTYPE rss [<!ENTITY x 'y'>]><rss>&x;</rss>""#).is_none());
}
