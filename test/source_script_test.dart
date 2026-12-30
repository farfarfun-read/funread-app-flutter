import 'package:flutter_test/flutter_test.dart';
import 'package:funread_app_flutter/api.dart';
import 'package:funread_app_flutter/source_reader.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const site = 'https://example.org/books/';
  const html = '<ul id="list"><li><a href="../1">第一卷</a></li><li><a href="2">第二卷</a></li></ul>';
  final source = scriptSource({'bookSourceName': '内网', 'bookSourceUrl': site, 'header': {'Cookie': 'private'}});
  dynamic run(String script) => sourceScript(script, {'result': html, 'baseUrl': site, 'source': source}, query: scriptQuery);

  test('调试输出只返回给当前调用；选择器重放不重复记录，非调试调用保留原返回值', () {
    final logs = <String>[];
    const code = 'java.log("开始"); java.logType("书"); java.toast("提示"); java.log(java.getString("a@text"))';
    expect(sourceScript(code, {'result': html}, logs: logs, query: scriptQuery), '第一卷\n第二卷');
    expect(logs, ['开始', 'java.lang.String', '提示', '第一卷\n第二卷']);
    expect(run('java.log(42)'), 42);
    expect(logs, hasLength(4));
    sourceScript('for(let i=0;i<100;i++) java.log("雪".repeat(1000))', {}, logs: logs);
    expect(logs, hasLength(64));
    expect(logs.last.length, 512);
  });

  test('书源脚本按需加载阅读器简繁字典并保留非中文字符', () async {
    final result = await evaluateSource(const {}, (_) =>
        sourceScript('java.t2s("書") + java.s2t("书🎵")', {}));
    expect(result, '书書🎵');
  });

  test('脚本按源标识选择本地网页元素并解析相对地址，不暴露请求头', () {
    expect(run('''
      const list = java.getElements('@@id.list@li');
      const first = list.get(0).select('a').first();
      [java.getSource().getKey(), source.getTag(), typeof source.header, list.size(), first.tagName(),
       first.attr('href'), first.hasAttr('href'), first.text(), list.last().text(), java.getElement('aside'),
       java.getStringList('a@href', null, true), java.getString('a@text')]
    '''), [site, '内网', 'undefined', 2, 'a', '../1', true, '第一卷', '第二卷', null,
            ['https://example.org/1', 'https://example.org/books/2'], '第一卷\n第二卷']);
    expect(run('''
      java.setContent('<i>天</i><p>地</p>');
      const u=java.toURL("../article?title=%E9%9B%AA+A&tag=1&tag=2&skip",baseUrl);
      [java.getString("i@text"), u.host, u.origin, u.pathname, u.searchParams.get("title"),
       u.searchParams.tag, u.searchParams.get("skip"), java.toURL(baseUrl).searchParams]
    '''), ['天', 'example.org', 'https://example.org', '/article', '雪 A', '2', null, null]);
    expect(() => run("java.toURL('file:///secret')"), throwsFormatException);
    expect(() => run("cachedQuery('[]')"), throwsFormatException);
    expect(() => run("java.getElement('a'); java.ajax('/page')"), throwsA(isA<ScriptRequest>()));
  });

  test('脚本从当前元素读取相邻字段，也可显式切换 JSON 内容', () {
    final rows = sourceRows(html, Uri.parse(site), {
      'list': 'li', 'name': "a@text@js:result+java.getString('a@href')",
    }, 'list', {'name': 'name'});
    expect(rows.map((row) => row['name']), ['第一卷../1', '第二卷2']);
    expect(run(r'''java.setContent({a:[{x:1},{x:2}]}); java.getStringList('$.a[*].x')'''), ['1', '2']);
  });

  test('原版选择器按每个父节点分别处理负下标、排除和闭区间，支持省略元素名前缀', () {
    const body = '<section><b>〇</b><b>一</b><b>二</b><b>三</b></section><section><b>甲</b><b>乙</b></section>';
    List values(String list) => sourceRows(body, Uri.parse(site), {'list': list, 'value': 'text'},
        'list', {'name': 'value'}).map((entry) => entry['name']).toList();
    expect(values('tag.section@tag.b.-1:1'), ['三', '一', '乙']);
    expect(values('section@b!0:-1'), ['一', '二']);
    expect(values('section@b[-1:0:2,1]'), ['三', '一', '乙']);
    expect(values('section@[!0,2:]'), ['一']); // Omitted end clamps the start back to the last child.
    expect(values('section@[!0,2:3]'), ['一', '乙']);
    expect(values('section@children[-1:0]'), ['三', '二', '一', '〇', '乙', '甲']);
    expect(values('section@text.二'), ['二']);
    expect(values('section@b.0%%section@b'), ['〇', '〇', '甲', '一']);
    expect(() => values('section@b[0:1:]'), throwsFormatException);
  });

  test('Jsoup 组合选择器支持嵌套、相对路径和含括号的正则，结果按文档顺序去重', () {
    const body = '<div class="intro">正文(上)</div><div>附录</div>'
        '<ul class="chapter"><li>A-1</li><li>章节<b><a href="/1">甲</a></b></li>'
        '<li><a href="/2" data-id="xx,()">乙</a></li><li>完</li></ul>'
        '<ul><li>续</li><li>尾</li></ul>';
    Object read(String selector) => scriptQuery(['strings', '@css:$selector@text', body, null]);
    expect(read('div.intro:matches(正文)~ul.chapter a'), ['甲', '乙']);
    expect(read('li:has(a)'), ['章节甲', '乙']);
    expect(read('li:has(>a)'), ['乙']);
    expect(read('li:has(>b a)'), ['章节甲']);
    expect(read('li:not(:has(a)):not(:matchesOwn(^[A-Z]-[0-9]+))'), ['完', '续', '尾']);
    expect(read('li:contains(甲)'), ['章节甲']);
    expect(read('li:containsOwn(甲)'), isEmpty);
    expect(read('li:has(a[data-id="xx,()"])'), ['乙']);
    expect(read(r'div:matches(正文\(上\)) + div'), ['附录']);
    expect(read('li:matchesOwn(^章节) a, li:eq(2), li:containsOwn(章节) a'), ['甲', '乙']);
    expect(read('li:has(+li:containsOwn(章节))'), ['A-1']);
    expect(read('li:not(.no):eq(0)'), ['A-1', '续']);
    expect(() => read('li:matches(坏'), throwsFormatException);
    expect(() => read('li:has()'), throwsFormatException);
    expect(() => read('li:matches(*bad)'), throwsFormatException);
    expect(() => read("${':not(' * 18}li${')' * 18}"), throwsFormatException);
    expect(run("java.getElements('li:has(a)').last().attr('class')"), '');
    expect(run("java.getString('li:has(a):eq(0)@all')"), '<li><a href="../1">第一卷</a></li>');
  });

  test('Jsoup 兄弟序号忽略文本，支持同标签倒序、奇偶、属性正则与空节点', () {
    const body = '<div> 前 <b property="book:category">甲</b> 后 <i data-a="1">标记</i>'
        '<b property="other">乙</b><b property="book:update_time">丙</b><b>丁</b>'
        '<a href="/a"></a><a href="/b">戊</a></div>';
    Object read(String path) => scriptQuery(['strings', path, body, null]);
    expect(read('b:eq(3), b:eq(0), b:lt(2)@text'), ['甲', '丙']);
    expect(read('b:gt(2)@text'), ['丙', '丁']);
    expect(read('b:nth-child(3)@text'), ['乙']);
    expect(read('b:nth-of-type(n+2)@text'), ['乙', '丙', '丁']);
    expect(read('b:nth-of-type(-n+2)@text'), ['甲', '乙']);
    expect(read('b:nth-last-of-type(odd)@text'), ['乙', '丁']);
    expect(read('b:first-of-type, b:last-of-type, i:only-of-type@text'), ['甲', '标记', '丁']);
    expect(read('[property~=category|status|update_time]@text'), ['甲', '丙']);
    expect(read('b[property!=other]@text'), ['甲', '丙', '丁']);
    expect(read('[^data-]@text'), ['标记']);
    expect(read('a:empty@href'), ['/a']);
    expect(read('a:not(:empty)@href'), ['/b']);
    expect(read('div@> b:gt(0)@text'), ['乙', '丙', '丁']);
    expect(read('i@i:contains(标记)@text'), ['标记']);
  });

  test('网页字段区分本层文本、分行文字、过滤后的外层标签和原样标签，链接取首项', () {
    final row = sourceRows(
      '<li data-n="书">先 <i>中</i> 后<script>1</script><style>b{}</style>'
      '<a href="one">甲</a><a href="one">乙</a><a href="two">丙</a></li>',
      Uri.parse(site), {
        'list': 'li', 'own': 'ownText', 'direct': 'textNodes',
        'clean': 'html', 'original': 'all', 'id': 'data-n',
        'href': 'a@href', 'path': '@css:a@href', 'attr': '@css:a[href="two"]@text',
      }, 'list', {
        'own': 'own', 'direct': 'direct', 'clean': 'clean', 'original': 'original', 'id': 'id',
        'href': 'href', 'url': 'path', 'attr': 'attr',
      }).single;
    expect(row['own'], '先 后');
    expect(row['direct'], '先\n后');
    expect(row['clean'], startsWith('<li data-n="书">'));
    expect(row['clean'], isNot(contains('<script')));
    expect(row['clean'], isNot(contains('<style')));
    expect(row['original'], contains('<script>1</script>'));
    expect(row['id'], '书');
    expect(row['href'], 'one\ntwo');
    expect(row['url'], 'https://example.org/books/one');
    expect(row['attr'], '丙');
  });

  test('正则列表先拼接匹配段，再按捕获组取值，数据中的脚本标记和替换符不执行', () {
    const body = '忽略0[第一|1][第二|2][{{throw 1}}|3]';
    final rows = sourceRows(body, Uri.parse(site), {
      'list': r':\[.*?\]&&\[([^|]+)\|(\d+)\]',
      'name': r'$1', 'url': r'../novel/$2',
      'field': r'$2 / $1@js:result.trim()', 'other': r'$1##第(.)##序$1##',
    }, 'list', {'name': 'name', 'url': 'url', 'field': 'field', 'other': 'other'});
    expect(rows, hasLength(3));
    expect(rows.first, {'name': '第一', 'url': 'https://example.org/novel/1', 'field': '1 / 第一', 'other': '序一'});
    expect(rows.last['name'], '{{throw 1}}');
    expect(rows.last['other'], '');
    expect(sourceField({'v': '前12中34后'}, r'$.v##(\d+)##【$1】###'), '【12】');
    expect(sourceField({'v': '前12中34后'}, r'$.v##(\d+)##【$1】'), '前【12】中【34】后');
    expect(sourceField({'v': '(原文)'}, r'$.v##(##起'), '起原文)');
    expect(() => sourceRows(body, Uri.parse(site), {'list': ':('}, 'list', {}), throwsFormatException);
  });

  test('文章标记与章节、书籍变更分离，删除后不会读回旧值', () {
    final values = <String, String?>{}, book = <String, String?>{};
    final result = sourceScript('''
      const saved=java.get('id');
      rssArticle.putVariable('id',null);
      java.put('token','文章');
      [saved,rssArticle.getVariable('id'),java.get('id'),rssArticle.getVariable('token')];
    ''', {'rssArticle': {'variable': '{"id":"原值"}'}, 'ruleValues': {'id': '本页'}},
          onPut: values.addAll, onBookPut: book.addAll);
    expect(result, ['本页', '', '', '文章']);
    expect(values, {'id': null, 'token': '文章'});
    expect(book, isEmpty);
    values.clear();
    expect(sourceScript('''
      chapter.putVariable('id','此章');
      book.putVariable('id','此书');
      [java.get('id'),book.getVariable('id'),chapter.getVariable('id')];
    ''', {'chapter': {}, 'book': {}}, onPut: values.addAll, onBookPut: book.addAll),
      ['此章', '此书', '此章']);
    expect(values, {'id': '此章'});
    expect(book, {'id': '此书'});
  });

  test('脚本摘要、HMAC 与 Android 的 UTF-8 小写十六进制输出一致', () {
    expect(run("[java.md5Encode16('雪'), java.HMacHex('雪','HmacSHA1','key')]"),
        ['d11f976ecc6c1e57', 'b194f62856e2016a7b26eb0463bd5de30b97a16e']);
    expect(run("java.digestHex('雪','SHA-256')"), '53058fe2e03c00d93c4ba9361889dd7569d7d7b9674ed172266ee66265208cc6');
  });
}
