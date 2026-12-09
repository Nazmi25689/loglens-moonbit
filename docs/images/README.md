# 界面截图

README 里的截图从这里取。三张就够，每张都能用下面的一条命令复现。

## 1. 静态仪表盘（`--html`）

```bash
moon run cmd/main --target native -- --html examples/access.log > /tmp/report.html
# 浏览器打开 /tmp/report.html，1280px 宽，截整页
```

存成 `docs/images/report.png`。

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
- 三张都进仓库后，在 `README.md` 的「界面」小节引用：

```markdown
![静态仪表盘](docs/images/report.png)
![查询服务](docs/images/serve.png)
![终端面板](docs/images/tui.png)
```

在图片就位之前，README 只链接到本文件，避免出现空图。
