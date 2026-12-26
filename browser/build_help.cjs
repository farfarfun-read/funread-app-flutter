const fs = require('node:fs');
const path = require('node:path');
const help = path.resolve(__dirname, '../android/app/src/main/assets/web/help');
const output = path.join(__dirname, 'build/web/help');
const marked = require(path.join(help, 'js/marked.min.js'));
const {markedHighlight} = require(path.join(help, 'js/marked-highlight.umd.js'));
const hljs = require(path.join(help, 'js/highlight.min.js'));

marked.use(markedHighlight({
  langPrefix: 'theme-vs2015-min hljs language-',
  highlight(code, lang) {
    return hljs.highlight(code, {language: hljs.getLanguage(lang) ? lang : 'txt'}).value;
  },
}));

// Only render documents bundled with the app. The published pages need no JavaScript.
const template = fs.readFileSync(path.join(help, 'index.html'), 'utf8')
  .replace(/<script src="js\/require\.js".*?<\/script>/,
    '<meta http-equiv="Content-Security-Policy" content="script-src \'none\'; object-src \'none\'; base-uri \'none\'" />');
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
for (const file of fs.readdirSync(path.join(help, 'md')).sort()) {
  if (!file.endsWith('.md')) continue;
  const topic = file.slice(0, -3);
  const markdown = fs.readFileSync(path.join(help, 'md', file), 'utf8');
  const title = markdown.match(/^#+[ \t]+(.+)/m)?.[1].trim()
    ?? (topic === 'ExtensionContentType' ? '文件扩展名与 MIME 类型' : topic);
  writePage(topic, markdown);
  links.push('- [' + title + '](' + topic + '.html)');
}
writePage('index', '# FunRead 帮助文档\n\n' + links.join('\n'));
