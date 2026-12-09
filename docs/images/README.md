# 界面截图

README 里的截图从这里取。三张就够，每张都能用下面的一条命令复现。

**状态：三张均已就位**（基于 `670e82d` 生成，合计约 142 KB）：

| 文件 | 大小 | 内容 |
| --- | --- | --- |
| `report.png` | 72 KB | `--html` 静态页（含 Methods / Top Referers / Top User Agents 三个面板） |
| `serve.png` | 36 KB | `serve` 页面 + Query DSL Explorer 跑出结果 |
| `tui.png` | 34 KB | `--tui` 框线面板 |

## 1. 静态仪表盘（`--html`）

```bash
moon run cmd/main --target native -- --html --out report.html examples/access.log
# 浏览器打开 report.html（1280px 宽），截整页
```

存成 `docs/images/report.png`。

> 用 `--out` 而不是 `>`：PowerShell 5.1 的 `>` 写 UTF-16，与页面里的
> `charset=utf-8` 不一致；`--out` 与 stdout 已由 CI 断言逐字节一致。

## 2. 本地查询服务（`serve`）

```bash
moon run cmd/main --target native -- serve examples/access.log
# 浏览器打开 http://127.0.0.1:8080/
# 在 Query DSL Explorer 里贴：status >= 400 | group by path | top 5 by requests
# 点 Run，截「结果表 + 查询框」这一块
```

存成 `docs/images/serve.png`。

## 3. 终端面板（`--tui`）

```bash
moon run cmd/main --target native -- --tui examples/access.log
```

存成 `docs/images/tui.png`（终端建议 100×40，深色主题）。

## 约定

- PNG，宽度 1280（终端那张按真实字符宽度即可），单张控制在 300 KB 以内。
- 不要放进个人路径、主机名、真实域名；示例日志里没有敏感信息，直接截即可。
- 深浅色主题都支持（CSS 里有 `prefers-color-scheme`），按系统截即可。

## README 引用（已接入，`9bab85d`）

```markdown
![静态仪表盘](docs/images/report.png)
![查询服务](docs/images/serve.png)
![终端面板](docs/images/tui.png)
```

重拍截图时记得同步更新上面的表格（文件大小、基线与可见面板）。
