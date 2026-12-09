# LogLens

[![mooncakes](https://img.shields.io/badge/mooncakes-Nazmi25689%2Floglens-6ea8fe)](https://mooncakes.io/docs/Nazmi25689/loglens)
[![CI](https://github.com/Nazmi25689/loglens-moonbit/actions/workflows/ci.yml/badge.svg)](https://github.com/Nazmi25689/loglens-moonbit/actions/workflows/ci.yml)
[![license](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

用 MoonBit 写的**日志采集与查询系统**，对标 [goaccess](https://goaccess.io/)。**区别于仅支持单一 JSONL/HTTP 格式的轻量解析 CLI**，LogLens 提供 **6 种自动识别方言、纯 MoonBit 透明 gzip 解压、`1.1 GiB` 仅 `3.5 MiB` RSS 的流式聚合、Thompson NFA Query DSL、HTML5+SVG/TUI/`serve` 三端界面，以及 20 份语料对标 GoAccess 1.9 的阻塞式逐字段对拍**（11,031 行零第三方依赖）。

安装（库与 CLI 两个包）：

```bash
moon add Nazmi25689/loglens          # 作为库
moon install Nazmi25689/loglens/cmd/main   # 作为 CLI
```

> English overview: [`README.en.md`](README.en.md) · 查询语法手册：[`docs/QUERY.md`](docs/QUERY.md) · 更新日志：[`CHANGELOG.md`](CHANGELOG.md)

零第三方依赖（只用 MoonBit core），分析内核不做 I/O，所以在 native /
wasm-gc / js 上都能跑，也能用内存字符串直接测。

支持 6 种日志方言、透明 gzip、流式聚合、一个可组合的查询 DSL、多种输出
与交互形态（文本 / JSON / 对拍视图 / HTML5+SVG 仪表盘 / ANSI TUI / `serve` 本地查询服务），以及与 goaccess 的阻塞式逐字段对拍。

## 为什么做这个

日志分析在运维里是刚需，单机场景的标准答案是 goaccess（C 编写，MIT）。
MoonBit 生态里还没有对应的东西，而这类工具的难点不在"解析一行日志"，
而在于**统计口径必须可被验证**：同一个文件，两个工具必须给出同一个数。

所以本项目把"对拍"当成产品的一部分：每条指标都有明确定义、一个可逐行
diff 的 canonical 视图、20 份语料与基准，以及一份写明差异的台账
（[`docs/conformance.md`](docs/conformance.md)）。

## 界面

同一份数据，三种载体，零依赖、无构建步骤。

**静态仪表盘**（`--html`，单文件、内联 CSS/SVG、无脚本）：

![静态仪表盘](https://raw.githubusercontent.com/Nazmi25689/loglens-moonbit/main/docs/images/report.png)

**本地查询服务**（`serve`，页面内直接跑查询 DSL）：

![查询服务](https://raw.githubusercontent.com/Nazmi25689/loglens-moonbit/main/docs/images/serve.png)

**终端面板**（`--tui`）：

![终端面板](https://raw.githubusercontent.com/Nazmi25689/loglens-moonbit/main/docs/images/tui.png)

三张图的复现命令见 [`docs/images/README.md`](docs/images/README.md)。

## 现在能做什么

| 文件 | 职责 | 状态 |
| --- | --- | --- |
| `parser.mbt` | CLF / Combined 解析，坏行归因 | 稳定 |
| `json_line.mbt` | JSON-lines 方言、方言识别 | 稳定 |
| `nginx_error.mbt` | nginx error 日志、多行折叠 | 稳定 |
| `caddy_traefik.mbt` | Caddy / Traefik JSON 访问日志 | 稳定 |
| `alb.mbt` | AWS ALB 访问日志（带引号字段、绝对 URL 归约） | 稳定 |
| `gzip.mbt` | 纯 MoonBit 的 RFC 1952/1951 解压 | 稳定 |
| `ingest.mbt` | 流式聚合器（分块喂行，不整文件进内存） | 稳定 |
| `stats.mbt` | 聚合：总量 / 4xx+ / 404 / 静态 / 小时 / Top 榜 / 方法 / 来路 / UA / 坏行原因 | 稳定 |
| `query_*.mbt` | 查询 DSL：词法、NFA 正则、AST、解析、有界索引下推、求值 | 稳定 |
| `compare.mbt` | 部署前后 5xx 变化（basis point） | 稳定 |
| `report.mbt` / `json_report.mbt` | 文本 / JSON 输出 | 稳定 |
| `conformance.mbt` | 对拍视图（逐行可 diff） | 稳定 |
| `dashboard.mbt` | 统一 HTML5+SVG 仪表盘（`html_report` / `html_dashboard` / `--tui` / 部署对比 / 查询表渲染，XSS 转义） | 稳定 |
| `serve_router.mbt` | 纯逻辑 HTTP 路由（`/`、`/api/stats`、`/api/query`、`/health`） | 稳定 |
| `cmd/main` | 参数、文件 IO、`serve` 服务外壳、退出码 | 稳定 |

当前规模：共 **11031 行** MoonBit（源码 6987 / 测试 4044，占比 36.7%），**166 个用例**，**6 种方言**。

## 快速开始

```bash
moon fmt                     # 提交前跑
moon check --deny-warn
moon test --target native    # 无 C 编译器时用 --target wasm-gc

# 分析与视图
moon run cmd/main --target native -- examples/access.log
moon run cmd/main --target native -- --json examples/access.log | jq .total
moon run cmd/main --target native -- --html --out report.html examples/access.log
moon run cmd/main --target native -- --tui examples/access.log
moon run cmd/main --target native -- serve --port 8080 examples/access.log

# 方言与压缩
moon run cmd/main --target native -- --format json examples/access.jsonl
moon run cmd/main --target native -- --format nginx-error examples/error.log
moon run cmd/main --target native -- --format caddy access.caddy.log

# 查询
moon run cmd/main --target native -- --query 'status >= 500 | group by path | top 10 by requests' examples/access.log
moon run cmd/main --target native -- query 'status >= 500 | group by host' --max-index-bytes 67108864 examples/access.log

# 部署对比
moon run cmd/main --target native -- --json --compare examples/before.log examples/after.log | jq .

# 对拍视图
moon run cmd/main --target native -- --conformance examples/access.log

# 30 秒端到端演示（一次看全所有能力）
bash demo.sh
```

## 性能基准（实测）

在 GitHub Actions `ubuntu-latest`（`moon build --release --target native`）上运行 [`bench/perf.sh`](bench/perf.sh) 的实测数据（Workflow Run `48294782751`）：

| 场景 | 行数 | 输入体积 | 耗时 | 吞吐量 | 处理速率 | 峰值内存（RSS） |
| --- | --- | --- | --- | --- | --- | --- |
| 流式 `analyze --json` | 10,000,000 | 1,125.2 MiB | 25.76 s | **43.7 MiB/s** | **388,199 lines/s** | **3.5 MiB** |
| 查询 DSL（默认 `--max-index-bytes 64MiB`） | 1,000,000 | 112.5 MiB | 2.66 s | 42.3 MiB/s | - | 673.1 MiB |
| 查询 DSL（`--max-index-bytes 0` 全表扫描） | 1,000,000 | 112.5 MiB | 2.27 s | 49.6 MiB/s | - | 639.6 MiB |

得益于分块流式聚合器（`Aggregator`），**1.125 GiB / 1000 万行日志的统计只占用 3.5 MiB 峰值内存**；有界倒排索引在超出 `64 MiB` 预算时自动退化为顺序扫描，并通过 `diff` 保证结果逐字节一致。

## 输入方言

- `--format clf`：Common / Combined Log Format，坏行按 `LineIssue` 归因。
- `--format json`：每行一个 JSON 对象，字段名取两套常见 nginx 布局的并集
  （`host`/`remote_addr`/`client_ip`、`bytes`/`body_bytes_sent`、
  `path`/`request_uri`/`uri`、`time`/`timestamp`/`time_iso8601`）。
- `--format nginx-error`：`YYYY/MM/DD HH:MM:SS [level] ...`，续行折叠到首行。
- `--format caddy` / `--format traefik`：两者的结构化 JSON 访问日志。
- `--format alb`：AWS Application Load Balancer 访问日志（`http 2026-12-07T…`），
  客户端端口与绝对 URL 的主机会被去掉，只留 path + query。
- `--format auto`（默认）：按首个非空行判断。
- `.gz` 输入按 RFC 1952 魔数自动识别并解压，单成员与多成员流都支持。

## 输出形态

- **文本报告**：字段固定，末尾不带空行。
- **JSON**：键名稳定，新字段只追加；`stdout` 永远是合法 JSON，错误只走 `stderr`。
- **对拍视图**：`--conformance`，格式见 `docs/conformance.md`，面板永不截断。
- **HTML 仪表盘**：`--html`（可选 `--out FILE`），自包含 HTML5 仪表盘与内联 SVG 图表（支持 `analyze` / `compare` / `query`）。所有进入页面的值均经过 `html_escape` 与脚本内 JSON 转义（请求路径是攻击者可控的，不能被当成 markup）。
- **ANSI TUI 面板**：`--tui`，框线终端仪表盘与部署对比视图（兼容只读终端与 CI 快照）。
- **HTTP 查询服务（快照）**：`loglens serve [--port N] [--format X] [--max-index-bytes N] <access.log>`，启动本地 Web 服务（`/`、`/api/stats`、`/api/query?q=...`、`/health`）。
- **退出码**：`0` 成功；`1` 用法错误或文件不可读。

界面有三种形态（`--html` 静态页、`serve` 查询服务、`--tui` 终端面板），
配色跟随系统深浅色、窄屏下表格横向滚动。截图与逐张复现命令见
[`docs/images/README.md`](docs/images/README.md)。

## 查询 DSL

```
<filter> [| group by 字段, ...] [| top N by 度量] [| sort by 字段 asc|desc]
```

过滤支持 `and / or / not`、`== != < <= > >=`、`~`（正则）、字段名
`status / host / path / method / hour / bytes`。词法与解析错误带行列定位。
倒排索引默认内存预算为 `64 MiB`（`--max-index-bytes` 可调，`0` 表示关闭倒排），超限时自动清空倒排表并退化为顺序扫描，防止大日志查询 OOM。完整语法与 JSON Schema 见 [`docs/QUERY.md`](docs/QUERY.md)。

## 对拍

```bash
bash bench/verify_goaccess.sh          # 20 份语料 vs 提交的基准
sudo apt-get install -y goaccess jq    # 再跑一次即为与 goaccess 的差分
```

`bench/corpus/` 有 20 份真实形态日志，`bench/golden/` 是基准视图，
`bench/jq/conformance.jq` 把 goaccess 的 JSON 转成同一格式。每条已知差异
（D1–D15）都在 [`docs/conformance.md`](docs/conformance.md) 写了"为什么"。

20 份金标准 diff 与 `goaccess` 差分（`scalars` 校验 18/20 对齐样本，
`panels` 校验 19/20 对齐样本）现均已作为**阻塞门禁**运行在 CI 中；
仅有的两处有意语义差异（`11_malformed_mix` 见 D13、`12_blank_lines` 的
标量统计见 D14）在 `goaccess` 差分中跳过，并继续由 `bench/golden/` 严格锁定。

## 架构与边界

分析内核（`parser` / `json_line` / `nginx_error` / `caddy_traefik` / `alb` / `gzip` /
`ingest` / `stats` / `query_*` / `compare` / `report` / `json_report` /
`conformance` / `dashboard` / `serve_router`）只接受 `String`、只返回值，不碰文件系统和
环境变量；`cmd/main` 是唯一的 I/O 边界。模块职责与可替换边界写在
[`AGENTS.md`](AGENTS.md)。

## 质量门禁

CI 两条作业、51 个步骤：`moon fmt --check`、`moon check --deny-warn`、
`moon info` + `git diff` 快照、native/wasm-gc/js 三后端测试，以及 CLI 契约
（JSON 合法性、各方言、gzip 一致性、查询、HTML、缺文件退出码、20 份金标准
diff、goaccess 差分）。

## 路线图

| 任务 | 内容 | 状态 |
| --- | --- | --- |
| T1 | 流式读取与增量聚合 | 完成 |
| T2 | nginx error 方言与多行折叠 | 完成 |
| T3 | gzip 输入 | 完成 |
| T4 | 查询层 v0 | 完成 |
| T5 | goaccess 对拍基准（20 样本） | 完成 |
| T6 | HTML5 仪表盘 + ANSI TUI + `serve` | 完成 |
| T7 | 开发历程与发布 | 完成（[`docs/DEVELOPMENT.md`](docs/DEVELOPMENT.md)，已发布 `0.3.1` 至 `mooncakes.io`） |

## 参与与交付材料

- 工程与质量约定：[`AGENTS.md`](AGENTS.md) · 任务交接：[`docs/HANDOFF.md`](docs/HANDOFF.md)
- 开发历程（可解释性正文）：[`docs/DEVELOPMENT.md`](docs/DEVELOPMENT.md)
- 参赛申报书：[`docs/PROPOSAL.md`](docs/PROPOSAL.md) · 四维答辩大纲：[`docs/PITCH.md`](docs/PITCH.md)

## 许可

MIT。
