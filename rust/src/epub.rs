use crate::content::read;
use jni::JNIEnv;
use jni::objects::{JCharArray, JObject, JObjectArray};
use jni::sys::{jboolean, jbyteArray};
use std::ptr;

fn paragraphs(text: &str, space: impl Fn(char) -> bool + Copy) -> String {
    let mut html = String::with_capacity(text.len());
    for line in text.split('\n') {
        let line = line.trim_matches(space);
        if line.is_empty() {
            continue;
        }
        let image = line
            .get(..4)
            .filter(|tag| tag.eq_ignore_ascii_case("<img"))
            .and_then(|_| line[4..].strip_prefix(space))
            .and_then(|rest| rest.strip_suffix('>'))
            .filter(|attrs| !attrs.is_empty() && !attrs.contains('>'));
        if let Some(attrs) = image {
            // The original greedy capture includes the slash of a self-closing tag.
            html.push_str("<div class=\"duokan-image-single\"><img class=\"picture-80\" ");
            html.push_str(attrs);
            html.push_str("/></div>");
        } else {
            html.push_str("<p>");
            html.push_str(line);
            html.push_str("</p>");
        }
    }
    html
}

fn render(model: &str, fields: &[String], unicode: bool) -> Option<String> {
    let space = |c: char| c.is_whitespace() && (unicode || c.is_ascii());
    match fields {
        [title, text] => {
            let mut heading = title.clone();
            if let Some(i) = title.find(space) {
                let end = title.len() - title[i..].trim_start_matches(space).len();
                heading.replace_range(i..end, "</span><br />");
            }
            if heading.contains("</span>") {
                heading.insert_str(0, "<span class=\"chapter-sequence-number\">");
            }
            Some(
                model
                    .replace("{title}", &heading)
                    .replace("{ori_title}", title)
                    .replace("{content}", &paragraphs(text, space)),
            )
        }
        [name, author, intro, genre, words] => Some(
            model
                .replace("{name}", name)
                .replace("{author}", author)
                .replace("{kind}", genre)
                .replace("{wordCount}", words)
                .replace("{intro}", &paragraphs(intro, space)),
        ),
        _ => None,
    }
}

#[unsafe(no_mangle)]
pub extern "system" fn Java_com_farfarfun_funread_model_NativeCore_epubHtml(
    mut env: JNIEnv,
    _object: JObject,
    model: JCharArray,
    input: JObjectArray,
    unicode: jboolean,
) -> jbyteArray {
    let result = (|| {
        let model = String::from_utf16(&read(&env, &model)?).ok()?;
        let mut fields = Vec::new();
        for i in 0..env.get_array_length(&input).ok()? {
            let field = JCharArray::from(env.get_object_array_element(&input, i).ok()?);
            fields.push(String::from_utf16(&read(&env, &field)?).ok()?);
        }
        let html = render(&model, &fields, unicode != 0)?;
        Some(env.byte_array_from_slice(html.as_bytes()).ok()?.into_raw())
    })();
    result.unwrap_or(ptr::null_mut())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn single_images_and_inline_images_are_distinct() {
        let text = " a<img x> \r\n<IMG x/>\n \n　雪";
        let body = paragraphs(text, char::is_whitespace);
        let image = "<div class=\"duokan-image-single\"><img class=\"picture-80\" x//></div>";
        assert_eq!(body, format!("<p>a<img x></p>{image}<p>雪</p>"));
    }
}
