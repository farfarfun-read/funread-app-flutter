# FunRead API

接口实现位于 [app/src/main/java/com/farfarfun/funread/api/controller](app/src/main/java/com/farfarfun/funread/api/controller)。

## Web 服务配置

使用前需在应用设置中启用“Web 服务”。

## HTTP / WebSocket 接口

以下示例假设本机访问且 Web 服务端口为 `1234`（WebSocket 端口为 HTTP 端口 + 1，即 `1235`）。远程访问时请将 `127.0.0.1` 替换为设备 IP。

### 插入单个书源 / 订阅源

请求 Body 为 JSON 字符串，结构参考 [BookSource.kt](app/src/main/java/com/farfarfun/funread/data/entities/BookSource.kt) 与 [RssSource.kt](app/src/main/java/com/farfarfun/funread/data/entities/RssSource.kt)。

```text
URL = http://127.0.0.1:1234/saveBookSource
URL = http://127.0.0.1:1234/saveRssSource
Method = POST
```

### 插入多个书源 / 订阅源

请求 Body 为 JSON 数组字符串。

```text
URL = http://127.0.0.1:1234/saveBookSources
URL = http://127.0.0.1:1234/saveRssSources
Method = POST
```

### 获取单个 / 全部书源或订阅源

```text
URL = http://127.0.0.1:1234/getBookSource?url=xxx
URL = http://127.0.0.1:1234/getRssSource?url=xxx
URL = http://127.0.0.1:1234/getBookSources
URL = http://127.0.0.1:1234/getRssSources
Method = GET
```

### 删除多个书源 / 订阅源

请求 Body 为 JSON 数组字符串。

```text
URL = http://127.0.0.1:1234/deleteBookSources
URL = http://127.0.0.1:1234/deleteRssSources
Method = POST
```

### 调试源（WebSocket）

`key` 为搜索关键词，`tag` 为源链接：

```text
URL = ws://127.0.0.1:1235/bookSourceDebug
URL = ws://127.0.0.1:1235/rssSourceDebug
Message = { key: [String], tag: [String] }
```

### 替换规则管理

结构参考 [ReplaceRule.kt](app/src/main/java/com/farfarfun/funread/data/entities/ReplaceRule.kt)。

```text
GET  http://127.0.0.1:1234/getReplaceRules
POST http://127.0.0.1:1234/saveReplaceRule    Body = [ReplaceRule]
POST http://127.0.0.1:1234/deleteReplaceRule  Body = [ReplaceRule]
POST http://127.0.0.1:1234/testReplaceRule    Body = { rule: [ReplaceRule], text: [String] }
```

### 书籍与阅读接口

数据结构参考 [Book.kt](app/src/main/java/com/farfarfun/funread/data/entities/Book.kt) 与 [BookProgress.kt](app/src/main/java/com/farfarfun/funread/data/entities/BookProgress.kt)：

```text
WS   ws://127.0.0.1:1235/searchBook                         Message = { key: [String] }
POST http://127.0.0.1:1234/saveBook                         Body = Book JSON
POST http://127.0.0.1:1234/deleteBook                       Body = Book JSON
POST http://127.0.0.1:1234/addLocalBook                     Multipart Form (`fileName`, `fileData`)
GET  http://127.0.0.1:1234/getBookshelf
GET  http://127.0.0.1:1234/getChapterList?url=xxx
GET  http://127.0.0.1:1234/refreshToc?url=xxx
GET  http://127.0.0.1:1234/getBookContent?url=xxx&index=1
GET  http://127.0.0.1:1234/cover?path=xxxxx
GET  http://127.0.0.1:1234/image?url=${bookUrl}&path=${picUrl}&width=${width}
POST http://127.0.0.1:1234/saveBookProgress                 Body = BookProgress JSON
GET  http://127.0.0.1:1234/getReadConfig
POST http://127.0.0.1:1234/saveReadConfig                   Body = ReadConfig JSON
```

## ContentProvider 接口

实现位于 [ReaderProvider.kt](app/src/main/java/com/farfarfun/funread/api/ReaderProvider.kt)。

> 出于安全考虑，正式版默认设置 `android:exported="false"`，禁止外部第三方应用未经授权读写书架与书源数据。跨端或外部工具集成请使用上面的 Web 服务（HTTP / WebSocket API）。

- `providerHost` 为 `com.farfarfun.funread.readerProvider`。
- 写入操作通过 `ContentValues` 传入 `Key = "json"`；查询操作通过 `Cursor.getString(0)` 取出返回 JSON。

```text
insert: content://providerHost/bookSource/insert
insert: content://providerHost/bookSources/insert
insert: content://providerHost/rssSource/insert
insert: content://providerHost/rssSources/insert
delete: content://providerHost/bookSources/delete
delete: content://providerHost/rssSources/delete
query:  content://providerHost/bookSource/query?url=xxx
query:  content://providerHost/bookSources/query
query:  content://providerHost/rssSource/query?url=xxx
query:  content://providerHost/rssSources/query
insert: content://providerHost/book/insert
query:  content://providerHost/books/query
query:  content://providerHost/book/chapter/query?url=xxx
query:  content://providerHost/book/content/query?url=xxx&index=1
query:  content://providerHost/book/cover/query?path=xxxx
```
