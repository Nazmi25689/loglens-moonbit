# LogLens

用 MoonBit 写的**日志采集与查询系统**。当前版本是 Phase 0：一个可信的
Common Log Format 分析内核，加上一套"数字可被外部证明"的对拍骨架。

零第三方依赖（只用 MoonBit core），分析内核不做 I/O，因此在 native /
wasm-gc / js 上都能跑，也能用内存字符串直接测。

## 为什么做这个

日志分析在运维里是刚需，单机场景的标准答案是 goaccess（C 编写，MIT）。
MoonBit 生态里还没有对应的东西，而这类工具的难点不在"解析一行日志"，
而在于**统计口径必须可被验证**：同一个文件，两个工具必须给出同一个数。

所以本项目把"对拍"当成产品的一部分：每条指标都有明确的定义、一个可
逐行 diff 的 canonical 视图，和一份写明差异的台账
（[`docs/conformance.md`](docs/conformance.md)）。

## 当前状态

| 模块 | 状态 | 说明 |
| --- | --- | --- |
| `parser.mbt` | 可用 | CLF / Combined，坏行归入 6 类 `LineIssue` |
| `stats.mbt` | 可用 | 总量、4xx+、404、静态资源、按小时、Top 榜 |
| `compare.mbt` | 可用 | 部署前后 5xx 错误率对比（basis point） |
| `report.mbt` / `json_report.mbt` | 可用 | 文本 / JSON 双输出，JSON 转义交给 `@json` |
| `conformance.mbt` | 可用 | 对拍视图，逐行可 diff |
| `json_line.mbt` | 可用 | JSON-lines 日志（`--format json`）+ 格式自动识别 |
| 流式读取、查询层、TUI | 未开始 | 见路线图 W2–W5 |

## 快速开始

```bash
moon fmt                      # 首次提交前跑一次
moon check --deny-warn
moon test --target native

moon run cmd/main --target native -- examples/access.log
moon run cmd/main --target native -- --json examples/access.log
moon run cmd/main --target native -- --conformance examples/access.log
moon run cmd/main --target native -- --format json examples/access.jsonl
moon run cmd/main --target native -- --compare examples/before.log examples/after.log
```

## 输入格式

- `--format clf`（默认回退）：Common / Combined Log Format，坏行按 6 类
  `LineIssue` 归类。
- `--format json`：每行一个 JSON 对象，字段名取两套常见 nginx 布局的并集——
  地址 `host` / `remote_addr` / `client_ip`，状态 `status`，字节
  `bytes` / `body_bytes_sent`（缺省 0，`"-"` 也算 0），路径 `path` /
  `request_uri` / `uri`（缺省 `-`），时间 `time` / `timestamp` /
  `time_iso8601`（ISO-8601 或裸 `HH:MM:SS`，取小时、不换算时区）。
  缺 `host` 或 `status`、状态越界、字节非法都归为坏行并给出原因。
- `--format auto`（默认）：按首个非空行的首个字符判断，`{` 即 JSON。

## 输出契约

- **文本报告**：给人看，字段固定，末尾不带空行。
- **JSON**：给人写脚本用。键名稳定，新字段只追加不改名不改语义；`stdout`
  永远是合法 JSON，错误只走 `stderr`。
- **conformance 视图**：给对拍用，格式见 `docs/conformance.md`，面板永不
  截断（`--conformance` 内部按 `top_n = 0` 分析）。
- **退出码**：`0` 成功；`1` 用法错误或文件不可读。

## 架构与边界

分析内核（`parser` / `stats` / `compare` / `report` / `json_report` /
`conformance`）只接受 `String`、只返回值，不碰文件系统和环境变量；
`cmd/main` 是唯一的 I/O 边界。模块职责与可替换边界写在
[`AGENTS.md`](AGENTS.md)。

## 本轮修复的三个缺陷

这三个都是"小样本测不出来、真实日志会踩到"的类型，现在各有一条回归测试：

1. **百分比在 21 万请求以上溢出**。`count * 1000` 用 Int32 计算，
   `2,147,484` 次请求时错误率打印成 `-99.-9%`。现改为 Int64 中间量。
2. **JSON 转义漏控制字符**。请求路径可含 `0x00-0x1f`，原先只转义
   `" \ \n \r \t`，一个含 `0x01` 的路径会让整个 `--json` 文档非法。现在转义
   委托给 `@json`，与标准库的转义集合始终一致。
3. **Top 榜用插入排序**。去重路径数一上万就是 O(n²)。改用
   `Array::sort_by`，并保留"计数降序、键升序"的确定性排序。

## 验证

- 每个数据性行为都有精确断言的单元测试（`*_wbtest.mbt`）。
- CI 门禁：`moon fmt --check`、`moon check --deny-warn`、公开接口快照
  （`moon info` + `git diff`）、三后端测试、CLI 冒烟（JSON 用 `jq` 断言、
  conformance 视图两次运行必须一致、缺文件必须非零退出且 stdout 为空）。
- 对拍状态：**目前是自证 + 自稳定性**。接入 goaccess 作为黄金基准在 W4，
  数据与差异台账见 `bench/golden/` 和 `docs/conformance.md`。

## 已知边界

- 一次只读一个文件，整文件进内存；流式与 `--follow` 在 W2。
- 支持 CLF / Combined 与 JSON lines（`--format`）；nginx error、Caddy、
  Traefik 在 W2 余下部分。
- `unique_visitors` 定义为去重客户端地址，goaccess 用的是 (IP, date, UA)。
- 静态资源用 30 个扩展名的子集，不是 goaccess 的完整 MIME 表。
- 按小时的桶按日志里 `[date]` 原样统计，不做时区换算。
- 没有索引与查询层，只有固定面板（W3）。

差异逐条记录在 [`docs/conformance.md`](docs/conformance.md)，而不是留在
代码注释里。

## 路线图

| 周 | 目标 |
| --- | --- |
| W1 | 内核重构、三个缺陷、对拍骨架、CI 门禁（本轮） |
| W2 | 流式读取 + 多格式：JSON lines 已完成（`--format json`），剩余流式读取、nginx error、gzip |
| W3 | 查询层 v0：过滤、分组、时间桶、Top-k |
| W4 | goaccess 全字段对拍 + 1 GB 性能基准 |
| W5 | TUI 实时面板（或 wasm + HTTP 仪表盘） |
| W6 | 文档、开发历程、发布到 mooncakes |

## 与 goaccess 的关系

goaccess 是本项目的对拍基准与设计参照，两者都是 MIT。本仓库不包含
goaccess 的任何代码；`bench/` 只存放由 goaccess 生成的参考输出，用于
比对数字。

## 参与

先读 [`AGENTS.md`](AGENTS.md)：里面是提交前必须成立的不变量、测试规则、
以及对拍数据的处理方式。接手开发（人或智能体）从
[`docs/HANDOFF.md`](docs/HANDOFF.md) 开始：现状事实、待办 T1–T7、每条任务的
验收标准与语言坑都在那里。

## 许可

MIT。
