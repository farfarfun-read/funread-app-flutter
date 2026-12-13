# FunRead Flutter

目标是完整复现 [FunRead Android v1.3.1](https://github.com/farfarfun-read/funread-app/tree/2c7cffdb9b13eb72d2b86d6cf8dc6adfc5c13e2c)。应用在本机运行，保留离线阅读和可选的局域网服务。

- `android/` 来自原版提交 `2c7cffdb9b13eb72d2b86d6cf8dc6adfc5c13e2c` 的 Git 跟踪文件，保留 Android 宿主和待替换的原版实现。原项目版权声明和 GPL-3.0 许可继续适用。
- [复现清单](docs/parity.md) 记录基准清点出的 497 个检查项，包含交叉项及综合流程。只有通过新旧版本对照并记录证据才勾选。新增发现单独记录，原生保留部分不计入已迁移。
- [迁移记录](docs/progress.md) 记录每次变更的范围、验证与遗留项。
