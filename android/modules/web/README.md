# FunRead Web 端

使用 Vue 3 + Vite + TypeScript 实现的 Web 书架与源编辑器。

## 路由

* `http://localhost:8080/` 书架
* `http://localhost:8080/#/bookSource` 书源编辑
* `http://localhost:8080/#/rssSource` 订阅源编辑

## 开发与构建

> 需要趣读（FunRead）App 开启 Web 服务提供后端接口

```bash
pnpm install
pnpm dev
```

构建并同步产物到 Android `app/src/main/assets/web/vue/`：

```bash
SYNC_ASSETS=1 pnpm build
```
