const fs = require('node:fs');
const path = require('node:path');
const help = path.join(__dirname, 'help');
const documents = path.resolve(__dirname, '../android/app/src/main/assets/web/help/md');
const output = path.join(__dirname, 'build/web/help');
const marked = require(path.join(help, 'lib/marked.min.js'));
const {markedHighlight} = require(path.join(help, 'lib/marked-highlight.umd.js'));
const hljs = require(path.join(help, 'lib/highlight.min.js'));

marked.use(markedHighlight({
  langPrefix: 'theme-vs2015-min hljs language-',
  highlight(code, lang) {
    return hljs.highlight(code, {language: hljs.getLanguage(lang) ? lang : 'txt'}).value;
  },
}));

// Only render documents bundled with the app. The published pages need no JavaScript.
const template = fs.readFileSync(path.join(help, 'article.html'), 'utf8');
if (template.includes('<script') || !template.includes('id="mdviewer"')) throw Error('Unexpected help template');
fs.mkdirSync(output, {recursive: true});
fs.cpSync(path.join(help, 'css'), path.join(output, 'css'), {recursive: true});
function writePage(name, markdown) {
  const html = marked.parse(markdown);
  const page = template.replace('class="markdown-body"></div>', () => 'class="markdown-body">' + html + '</div>');
  fs.writeFileSync(path.join(output, name + '.html'), page);
}

// The navigation link has no hash. Give it a static directory of the packaged articles.
const links = [];
const topics = [];
for (const file of fs.readdirSync(documents).sort()) {
  if (!file.endsWith('.md')) continue;
  const topic = file.slice(0, -3);
  if (!/^[A-Za-z0-9_-]+$/.test(topic)) throw Error('Invalid help topic');
  topics.push(topic);
  const markdown = fs.readFileSync(path.join(documents, file), 'utf8');
  const title = markdown.match(/^#+[ \t]+(.+)/m)?.[1].trim()
    ?? (topic === 'ExtensionContentType' ? '文件扩展名与 MIME 类型' : topic);
  writePage(topic, markdown);
  links.push('- [' + title + '](' + topic + '.html)');
}
writePage('index', '# FunRead 帮助文档\n\n' + links.join('\n'));

// Old /help/#topic bookmarks carry the article in the client-only URL fragment.
// Only this compatibility entry runs script. All destination documents remain static.
fs.writeFileSync(path.join(output, 'entry.html'), `<!doctype html>
<html lang="zh-CN"><meta charset="utf-8"><title>FunRead 帮助文档</title>
<a href="/flutter/help/index.html">FunRead 帮助文档</a>
<script>
const topic = location.hash.slice(1).trim();
const file = ${JSON.stringify(topics)}.includes(topic) ? topic : 'index';
location.replace('/flutter/help/' + file + '.html');
</script></html>`);
