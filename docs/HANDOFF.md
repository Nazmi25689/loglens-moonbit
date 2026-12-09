# TAKEOVER BRIEF — loglens

> 你是接手这个仓库的智能体。**这份文件是唯一交接依据**，你不需要任何之前的对话。
> 读完之后你应该能做到：克隆 → 验证基线是绿的 → 领走 T1 → 按本文的循环提交 → 对着 DoD 判断"做完了没有"。
>
> 项目：`Nazmi25689/loglens-moonbit`（MoonBit 写的日志采集与查询系统，对标 goaccess）
> 本文件路径：`docs/HANDOFF.md`。你每完成一个任务就更新第 1、5、6 节的状态。

---

## 0. 如果你只有 10 分钟

```bash
git clone https://github.com/Nazmi25689/loglens-moonbit.git
cd loglens-moonbit

moon version                 # 需要 MoonBit 工具链；没有先装：https://www.moonbitlang.com/download
moon fmt --check             # 必须 0 输出
moon check --deny-warn       # 必须 ok
moon test --target wasm-gc   # 必须 166 passed

# 看它现在能干什么
moon run cmd/main --target native -- examples/access.log
moon run cmd/main --target native -- --json examples/access.log | jq .total
moon run cmd/main --target native -- --html --out report.html examples/access.log
moon run cmd/main --target native -- --tui examples/access.log
moon run cmd/main --target native -- --conformance examples/access.log
```

四条命令都过 → 基线是绿的；DoD 全部 9 项已满足且 `Nazmi25689/loglens 0.3.0` 已发布到 `mooncakes.io`。
任何一条不过 → 先修到绿，**不要在一棵红树上加功能**（见第 10 节"遇阻协议"）。

---

## 1. 现在是什么状态

```
分支 main     HEAD 见 git log -1     版本 0.3.0     CI 绿（check + cli 两条作业）
moon.mod: Nazmi25689/loglens 0.3.0   preferred_target = native   零第三方依赖
```

| 指标 | 当前值 |
|---|---|
| MoonBit 源码 | 6987 行（库 6498 + CLI 489） |
| 测试 | 4044 行 / **166 个用例**（测试占比 36.7%，全项目共 **11031 行**） |
| 文档 | README（中/英） + AGENTS + conformance + DEVELOPMENT + QUERY + PROPOSAL + PITCH + CHANGELOG + 截图（`docs/images/`）+ 本文件 |
| 公开 API | 106 项（有 `moon info` 快照守护，改 API 必须更新 `.mbti`） |
| 支持的方言 | 6 种（CLF/Combined、JSON-lines、nginx-error、Caddy、Traefik、ALB） |
| 外部对拍样本 | 20（`bench/corpus/` + `bench/golden/` + `bench/verify_goaccess.sh` + CI 阻塞对拍） |
| 界面 | HTML5+SVG 仪表盘（`--html`）、框线终端 TUI（`--tui`）、纯路由 HTTP 实时服务（`serve --port N`） |

> 行数口径：`git grep -c -e '^' -- '*.mbt'` 按换行符逐文件计数，`_wbtest.mbt` 归测试、其余归源码（库 6498 + CLI 489）；`pkg.generated.mbti` 中以 `pub ` 开头的声明 106 条。

**能做**：6 种方言（CLF/Combined、JSON-lines、nginx-error 多行折叠、Caddy、Traefik、ALB）自动识别与解析、流式增量读取与聚合、gzip 自动解压、查询层 DSL（词法/AST/递归下降/Thompson NFA 正则/有界倒排索引下推 + `--max-index-bytes`）、20 份真实形态样本与 goaccess 阻塞对拍、文本/JSON/HTML5+SVG/ANSI TUI 报告与部署比对、`loglens serve` 实时查询服务、17 类坏行归因。
**不能做**：实时 `--follow` tail（非本期边界）；仓库交付物、界面截图与 `mooncakes.io` 发布（`0.3.0`）已全部就绪。

---

## 2. 项目要变成什么（预期与验收）

**一句话**：从"一个分析脚本"变成"一个有查询层、有界面、数字可被外部对拍的日志系统"。

### 2.1 三级目标

| 层级 | 硬指标 | 奖项区间（季度赛） |
|---|---|---|
| 保底 | ≥10k 行、3 方言、查询层可用、CI 绿、1 个演示、开发历程文章 | 优异奖 |
| 有竞争力 | 上面 + 5 方言、20 个 goaccess 基准 diff 为空、1 GB 吞吐数据、30 秒演示 | 三等 / 二等 |
| 冲奖 | 上面 + 自研查询 DSL（词法/AST/索引下推）、wasm 浏览器面板、mooncakes 发布 + 文档站 | 一等 / 特等 |

### 2.2 v1.0 的命令面

```bash
loglens analyze access.log
loglens analyze --json --format nginx-error error.log
loglens analyze --format json --follow app.jsonl
loglens query 'status >= 500 and path ~ "/api/*" | group by path, hour | top 10 by requests'
loglens compare before.log after.log --json
loglens serve --port 8080
```

### 2.3 完成定义（DoD，全部满足才算可提交）

1. `moon check --deny-warn`、`moon fmt --check` 干净；三后端（native/wasm-gc/js）测试绿。
2. 体量 ≥ 10,000 行，其中测试 ≥ 30%；测试用例 ≥ 120 个。
3. 至少 5 种日志方言，`--format auto` 能识别。
4. 查询层可用，≥30 条用例，语法错误带行列定位。
5. `bench/golden/` 有 ≥20 个真实日志的 goaccess 基准，`diff` 为空或差异全部登记在 `docs/conformance.md`。
6. 一个 30 秒可复现的演示（TUI 或仪表盘），README 有命令。
7. `docs/conformance.md` 每条差异都写了"为什么"。
8. 开发历程文章发布，文中每条命令可复现。
9. 仓库历史连续可追溯，一条提交一个关注点。

### 2.4 数字目标

| 指标 | 现在 | 目标 |
|---|---|---|
| MoonBit 总行数 | **11031**（源码 6987 / 测试 4044，占比 36.7%） | ≥10,000 |
| 测试用例 | **166** | ≥120 |
| 方言数 | **6**（CLF/JSON/nginx-error/Caddy/Traefik/ALB）+ gzip | ≥5 |
| 外部对拍样本 | **20**（阻塞金标准 + GoAccess CI 阻塞门禁） | ≥20 |
| 可演示界面 | **3**（HTML5+SVG、`--tui`、`serve` 实时服务）+ `demo.sh` | 1 |
| 1.1 GiB 实测性能 | **43.7 MiB/s（388,199 行/s） / 3.5 MiB 峰值 RSS**（Run `48294782751`） | 实测记录 |

---

## 3. 硬约束（违反即返工）

1. **分析内核不做 I/O**。`parser` / `json_line` / `stats` / `compare` / `report` / `json_report` / `conformance` 只收 `String`、只返回值。文件与进程只在 `cmd/main`。这条让库能跑在 wasm-gc/js 上、能用内存字符串测。
2. **库代码不许 panic**。坏行是数据：必须落到 `LineIssue` 的某一类。
3. **公开输出是兼容面**。JSON 键名、报告分节、对拍视图格式变更 = 破坏性变更，必须同一条提交里改 `docs/conformance.md`。
4. **提交前必须 `moon fmt`**，CI 的 Format gate 会拦。
5. **量化行为必须有精确断言**。计数/百分比/转义/排序都要 exact expectation；`contains(...)` 只用于"文档存在性"这类弱断言。
6. **排序用 `Array::sort_by`**，禁止手写 O(n²)。
7. **Int32 乘法先升 Int64**（历史事故：2,147,484 请求处输出 `-99.-9%`）。
8. **JSON 转义只走 `@json`**（历史事故：手写转义表漏掉 `0x00-0x1f`，输出非法 JSON）。
9. **不要手改 `bench/golden/` 让测试变绿**。数字错了改代码，口径不同就写进台账。

---

## 4. 架构地图

```
            ┌──────── cmd/main（唯一 I/O 边界：args → 选格式 → 读文件 → 派发）
            ▼
  parser.mbt / json_line.mbt      ← 方言边界：classify_line / classify_line_as
            ▼
        stats.mbt                 ← 分类边界：is_static_path（静态资源）
            ▼
  report.mbt / json_report.mbt / conformance.mbt   ← 输出边界
            │
            └── compare.mbt（独立入口，同样只吃 String）
```

| 文件 | 行数 | 职责 | 状态 |
|---|---|---|---|
| `parser.mbt` | 340 | CLF/Combined → `LineResult`，`LineIssue` 17 类 | 稳定 |
| `json_line.mbt` | 280 | JSON-lines 方言、`detect_format`、`format_of_label`、方言分发 | 稳定 |
| `caddy_traefik.mbt` | 260 | Caddy / Traefik JSON 访问日志解析、`detect_json_dialect` 与端口剥离 | 稳定 |
| `nginx_error.mbt` | 270 | nginx error 解析与 7 类坏行归因 | 稳定 |
| `gzip.mbt` | 764 | 纯 MoonBit RFC 1952/1951 解压、CRC-32 与 12 类 `GzipError` | 稳定 |
| `ingest.mbt` | 340 | 流式行缓冲、多行折叠、`feed_gzip` 与 `Aggregator` 增量聚合 | 稳定 |
| `stats.mbt` | 127 | 聚合封装、`is_static_path`、`ranked` | 稳定 |
| `compare.mbt` | 162 | 部署前后 5xx 变化（basis point） | 稳定 |
| `report.mbt` | 90 | 文本报告 | 稳定 |
| `json_report.mbt` | 82 | JSON 报告（转义委托 `@json`） | 稳定 |
| `conformance.mbt` | 63 | 对拍视图（逐行可 diff），配套 `bench/` 20 份基准与 goaccess 对拍脚本 | 稳定 |
| `query_lexer.mbt` | 319 | 查询 DSL 词法器（1-based `line:col` 报错定位） | 稳定 |
| `query_regex.mbt` | 453 | 线性时间 Thompson NFA 正则引擎 | 稳定 |
| `query_ast.mbt` | 167 | 查询计划、`FilterExpr`、`QueryMetric`、`QueryTable` | 稳定 |
| `query_parse.mbt` | 523 | 递归下降解析器与类型/正则语义校验 | 稳定 |
| `query_index.mbt` | 447 | 倒排/分桶索引、谓词下推与 `--max-index-bytes` 超限退化 | 稳定 |
| `query_eval.mbt` | 545 | 查询求值、`run_query_with_limit`、`format_query_table`、`json_query_table` | 稳定 |
| `alb.mbt` | 139 | AWS ALB 访问日志解析与绝对 URL 归约 | 稳定 |
| `dashboard.mbt` | 892 | 统一自包含 HTML5+SVG 仪表盘（含 `html_report`）、框线 TUI、对比/查询视图、`html_escape` | 稳定 |
| `serve_router.mbt` | 235 | 纯 HTTP 路由（`/`、`/api/stats`、`/api/query`、`/health`） | 稳定 |
| `cmd/main/main.mbt` | 489 | 参数、`query`/`compare`/`serve`、流式 IO、透明 `.gz` 解压、退出码 | 稳定 |
| 15 个 `*_wbtest.mbt` | 4044 | 166 个用例（测试占比 36.7%） | 覆盖上述全部 |

改动的三条安全线：

- **加方言** → 只改 `json_line.mbt` 的方言函数 + `classify_line_as` 分支，`stats` 之后不动。
- **改静态资源判定** → 只改 `is_static_path`，同步台账 D2。
- **加输出格式** → 新文件，复用 `Stats` 只读字段，别碰 `stats.mbt`。

---

## 5. 已完成（附证据，可逐条验证）

| 项 | 内容 | 证据 |
|---|---|---|
| W1 | 坏行分类（6→10 类） | `parser_wbtest.mbt` "malformed lines are classified" |
| W1 | 百分比 Int32 溢出修复 | `report_wbtest.mbt` "percent stays correct at the 2.1M-request boundary" |
| W1 | JSON 转义委托 `@json` | `report_wbtest.mbt` "control characters in a request path stay escaped" |
| W1 | 排行插入排序 → `sort_by` | `stats_wbtest.mbt` "equal counts fall back to key order" |
| W1 | 对拍视图 + 映射表 + 差异台账 | `conformance.mbt`、`docs/conformance.md` |
| W1 | CI 门禁 8 项 | `.github/workflows/ci.yml` |
| W2 | JSON-lines 方言 + `--format` | `json_line_wbtest.mbt`（7 例）、CI 步骤 `JSON-lines dialect run/assert` |
| W2 | 对比 JSON 闭合修复 | `compare_wbtest.mbt` "the comparison example produces the document the CLI job asserts" |
| T1 | 流式读取与增量聚合 | `ingest.mbt`、`ingest_wbtest.mbt`（7 例，含 7 字节/1 字节分块与整块字段等价及 CLI 流式读取） |
| T2 | nginx error 方言与多行折叠 | `nginx_error.mbt`、`nginx_error_wbtest.mbt`（5 例，含 8 级别/7 类坏行/多行折叠与 7 字节分块）、CI 步骤 `Nginx error dialect run/assert`、台账 D8 |
| T3 | gzip 输入 | `gzip.mbt`、`gzip_wbtest.mbt`（10 例，含 stored/fixed/dynamic/可选头/多成员/32 KiB 窗口与跨块 UTF-8/RLE/12 类错误）、`ingest.mbt::feed_gzip`、`examples/access.log.gz`、CI Gzip 步骤、台账 D9 |
| T4 | 查询层 v0 | `query_lexer.mbt`/`query_regex.mbt`/`query_ast.mbt`/`query_parse.mbt`/`query_index.mbt`/`query_eval.mbt`、`query_wbtest.mbt`（34 例，含词法/正则/递归下降/索引下推等价/空结果/除零/溢出/与 conformance 一致）、CLI `query` 子命令与 CI `Query DSL` 步骤 |
| 方言扩展 | Caddy 与 Traefik JSON 访问日志 | `caddy_traefik.mbt`、`caddy_traefik_wbtest.mbt`（5 例）、`examples/caddy.jsonl`、`examples/traefik.jsonl`、5 方言自动识别、台账 D10 与 CI 步骤 |
| T5 | goaccess 对拍基准 | `bench/README.md`、`bench/jq/conformance.jq`、`bench/corpus/*.log`（20 份）、`bench/golden/*.txt`（20 份）、`bench/verify_goaccess.sh`、`conformance_wbtest.mbt`（8 例）、台账 D11 与 CI 对拍步骤 |
| P0 | 查询索引内存上限与超限退化 | `query_index.mbt::build_log_index_with_limit`、`DEFAULT_MAX_INDEX_BYTES`、`cmd/main/main.mbt --max-index-bytes`、`query_wbtest.mbt`（4 例，含 34→38 例等价/退化/边界测试）与 CI `Query DSL` 步骤 |
| P0 | GoAccess 对拍阻塞门禁（D12 结项） | `bench/verify_goaccess.sh`、`.github/workflows/ci.yml` 阻塞门禁（`scalars` 18/20、`panels` 19/20）、`docs/conformance.md` D12/D13/D14 |
| T6 | HTML5+SVG 仪表盘、ANSI TUI 与 HTTP 实时服务 | `dashboard.mbt`（HTML5/SVG/TUI/Compare/Query 视图）、`serve_router.mbt`（`ServeState`/`route_request`）、`dashboard_wbtest.mbt`（27 例）、`serve_router_wbtest.mbt`（16 例）、CI 面板与 `Live serve` 步骤、台账 D15 |
| P0 | 1.1 GiB / 1000 万行实测性能基准 | `bench/perf.sh`、`.github/workflows/perf.yml`、Workflow Run `48294782751`（43.7 MiB/s、388,199 行/s、3.5 MiB RSS） |
| T7 | 产品化包装、开发历程与竞赛交付包 | `.moonignore`、`CHANGELOG.md`（0.3.0）、`demo.sh`、`docs/QUERY.md`、`README.en.md`、`docs/DEVELOPMENT.md`、`docs/PROPOSAL.md`、`docs/PITCH.md` |

---

## 6. 任务队列（按 ROI 排序，一次只做一条）

> 领任务的规矩：读完该条 → 改代码 → 跑第 7 节循环 → 提交 → 更新本表状态 → 再做下一条。
> 状态词：`TODO` / `WIP(你)` / `DONE(<commit>)` / `BLOCKED(原因)`。

| # | 任务 | 预算 | 状态 |
|---|---|---|---|
| T1 | 流式读取 | +400 行 | DONE(Nazmi25689) |
| T2 | nginx error 方言 | +250 行 | DONE(Nazmi25689) |
| T3 | gzip 输入 | +600 行 | DONE(Nazmi25689) |
| T4 | 查询层 v0 | +3,000 行 | DONE(Nazmi25689) |
| T5 | goaccess 对拍基准 | +300 行 + 数据 | DONE(Nazmi25689) |
| T6 | HTML5 仪表盘 + ANSI TUI + `serve` | +2,200 行 | DONE(60a5863) |
| T7 | 产品化包装、性能实测与竞赛交付文档 | +600 行文档/脚本 | DONE(已发布 `mooncakes.io` `0.3.0` 并补齐 `PROPOSAL.md`、3 张界面截图与首页安装说明) |

### T1 流式读取

- **为什么**：现在整文件进内存，1 GB 日志直接劝退；查询层（T4）也必须建在流式之上。
- **改哪里**：新增 `ingest.mbt`；`stats.mbt` 的 `analyze_with` 改为"喂行"驱动。
- **接口建议**：`pub struct Aggregator`，`pub fn Aggregator::feed_line(self, line : String) -> Unit`，`pub fn Aggregator::finish(self) -> Stats`；`analyze_with` 退化为 `Aggregator` 的一层薄封装（保持现有测试不改）。
- **验收**：
  - 新测试：同一内容"一次性喂"与"按 7 字节分块喂"得到的 `Stats` 逐字段相等（含 `issues` 与 `hourly`）；
  - CLI 输出与改动前逐字节一致（把旧输出存文件做 golden）。
- **禁区**：不要把流式状态塞进 `Stats`；`Stats` 永远是结果快照。
- **做不了的退路**：若 `moon ide doc "@moonbitlang/core/async/fs"` 显示没有流式读 API，就只做"按行缓冲 + 增量聚合"（`String` 分块喂入即可），文件层留到 T3 一起处理。

### T2 nginx error 方言

- **为什么**：运维日志一半是 `error.log`，且是**多行一条记录**，与访问日志形态不同。
- **改哪里**：新增 `nginx_error.mbt`；`LogFormat` 加一个 case；`classify_line_as` 加分支。
- **验收**：新方言的坏行原因 ≥6 类；`examples/error.log` + 一个 CI 步骤（run/assert 拆开）；台账加 D8。

### T3 gzip 输入

- **为什么**：线上访问日志默认 `gzip`。
- **先查**：`moon search` 或 registry 里有没有现成 inflate；没有就实现 fixed+dynamic Huffman 的 inflate 子集。
- **验收**：与 `gzip -d` 的结果逐字节一致；压缩率差异写进台账。

### T4 查询层 v0（最关键）

- **为什么**：这是"脚本 → 系统"的分水岭，也是答辩唯一能讲深的技术点。
- **拆五步，每步独立可提交**：
  1. `query_lexer.mbt`：标识符/数字/字符串/运算符/管道，错误带 `行:列`；
  2. `query_ast.mbt`：`Filter(expr)`、`GroupBy(keys)`、`Top(k, metric)`；
  3. `query_parse.mbt`：递归下降，错误信息写"期望 token，实际 token"；
  4. `query_eval.mbt`：对 `LogEntry` 序列求值，产出通用 `Table`；
  5. `query_index.mbt`：时间桶 / 状态 / 路径前缀索引（可选，做不完不影响发布）。
- **语法草案**：`<filter> [| group by a, b [| top N by metric]]`；`filter` 支持 `and/or/not`、`== != < <= > >=`、`~`（正则）、字段名 `status/host/path/method/hour/bytes`。
- **验收**：30 条用例（含空结果、除零、正则边界、非法语法定位）；同一查询结果与 `--conformance` 视图对应字段一致。
- **禁区**：不要在 `stats.mbt` 里加查询分支。

### T5 goaccess 对拍基准

- **为什么**：把"自证"换成"外部证明"，这是评委最容易验证的一项。
- **做法**：pin 一个 goaccess 版本（写进 `bench/README.md`）；`bench/corpus/` 放 20 个真实形态日志；`bench/jq/conformance.jq` 把 goaccess JSON 转成对拍视图；`bench/golden/*.txt` 提交基准。
- **验收**：`diff` 为空，或差异在台账有 D 编号。

### T6 TUI 或 wasm 仪表盘

- **为什么**：用户体验 25% 目前是 0 分，也是最容易补的一维。
- **先验证**：`moon ide doc "@moonbitlang/core/async"` 看终端/HTTP 能力；有就做 TUI（`--follow` 实时面板），没有就做静态 HTML 导出 + 浏览器打开。
- **验收**：30 秒可复现演示（README 贴命令），`--follow` 下不阻塞聚合。

### T7 开发历程 + 发布

- **内容**：选题对标（为什么做 goaccess 的 MoonBit 版）、AI 使用方式、对 goaccess 的取舍（对应台账 D1–D8）、三次真实缺陷的发现过程（Int32 溢出 / 对比 JSON 缺 `]` / CI 漏 `--json`）。
- **验收**：`moon package` 出包；`mooncakes.io` 页面可访问；文中命令可复现。

---

## 7. 工作循环（每条任务都走这个环）

```bash
moon fmt                     # 1. 先格式化
moon check --deny-warn       # 2. 0 warning
moon test --target wasm-gc   # 3. 全绿（无 C 编译器时用这个后端）
git status --short           # 4. 确认改动范围就是你以为的那些
git add -A && git commit -F msg.txt   # 5. 多行信息写文件再提交（见第 8 节）
git push origin main         # 6. 推
```

**用 CI 当诊断工具**：如果你读不到 Actions 日志（无 admin 权限很常见），把每个断言拆成两步，失败**步骤名**就是诊断信号：

```yaml
- name: X run      # 只跑命令并 cat 输出
  run: moon run ... > out.json; cat out.json
- name: X assert   # 只做断言
  run: jq -e '...' out.json
```

`run` 红 = CLI 崩了/没输出；`assert` 红 = 数字或格式不对。

**不占 API 配额看 CI 结论**：API 有 60 次/小时限制，抓这页 HTML 里的 `"conclusion":"WORKFLOW_RUN_CONCLUSION_SUCCESS|FAILURE"` 即可（每个 run 一段 JSON，按 sha 定位）。

---

## 8. 提交规范

- 一条提交一个关注点；信息写"改了什么 + **为什么这是对的**"，不写"update"。
- 多行信息**写进文件**再 `git commit -F msg.txt`（shell 里多行字符串容易踩引号/转义问题）。
- 不要 force push。改错了就补一条修正提交，说明上一版哪里错。
- 提交信息里可引用任务号：`feat(ingest): T1 streaming aggregator`。

---

## 9. 环境与语言坑（省你半天）

### 9.1 工具链

| 现象 | 原因 | 解法 |
|---|---|---|
| `moon test --target native` 在 Windows 上失败于 gcc | 缺可用的 C 编译器 | 本地用 `--target wasm-gc`，native 交给 CI（ubuntu 有 gcc） |
| `moon test --target js` 报 `program not found` | 没装 node | 同上，交给 CI |
| 依赖解析失败 `module was not found in the registry` | 环境 registry 只含 core | 本项目**零第三方依赖**，不要随意 `moon add` |

### 9.2 MoonBit 速查（不熟悉这门语言时先看这个）

```moonbit
///|                                  // 顶层声明之间必须有这个分隔符
pub struct Stats { total : Int32 }   // pub struct 的字段默认可读，字段上别再写 pub
pub enum LineResult { Parsed(LogEntry); Blank }   // 构造器带括号传参

fn percent(count : Int32, total : Int32) -> String {
  let tenths = count.to_int64() * 1000L / total.to_int64()   // Int32 先升 Int64
  "\{tenths / 10L}.\{tenths % 10L}%"                        // 插值是 \{expr}
}

test "名字" { inspect(1 + 1, content="2") }   // inspect 断言值；assert_eq 断言相等
```

- `test` 是关键字，不能当变量名（写 `test_lines`）。
- `.is_ok()` / `.is_err()` 已移除，用 `x is Ok(_)` 或模式匹配。
- 多行字符串 `#|...` 当函数实参要包括号：`( #|... )`。
- `if` 表达式不能直接当二元操作数（`a + if c {1} else {0}` 解析失败），先 `let` 绑定。
- `Map::length()` 返回 Int32，`Array::length()` 返回 Int。
- JSON 构造用 `Json(value)` 与 `Json::number(d, repr=...)`；`Json::String/Number(...)` 只用于模式匹配。`Json(Int64)` 会序列化成**字符串**，大整数必须走 `repr`。
- `String` 的切片 `s[a:b]` 得到 `StringView`，需要 `String` 时 `.to_owned()`；切片越界会截断而不是 panic。

工具链命令：`moon ide doc "@moonbitlang/core/async/fs"` 查 API、`moon info` 生成 `.mbti` 快照、`moon explain --diagnostic <code>` 查警告含义。

---

## 10. 接管协议

1. **先只读，不改**。跑完第 0 节四条命令，在下面的接管记录里写一行，确认基线。
2. **一次只领一个任务**。领了就把第 6 节该行改成 `WIP(<你的名字>)`，并提交（这也是你的第一条提交）。
3. **保持仓库永远是绿的**。做不完的功能用 `#cfg(false)` 隔离或放在新文件里不接进 CLI，不要留半个编译不过的状态。
4. **卡住了怎么办**：
   - 无法访问网络/装不了依赖 → 把任务标 `BLOCKED(原因)`，先做不依赖它的任务（T1/T2/T4 都不需要网络）。
   - API 不存在（比如没有流式读）→ 按任务里的"退路"降级实现，并在提交信息里写明降级理由。
   - 数字对不上 goaccess → **先记台账，不阻塞**；台账条目写清"谁的语义不同、为什么我们这样选"。
5. **每完成一个任务**：更新第 1 节数字、第 5 节证据表、第 6 节状态，一起提交。

### 接管记录

| 日期 | 接手方 | 基线是否绿 | 备注 |
|---|---|---|---|
| 2026-12-08 | 初始实现（见 git log） | 绿 | 33 用例 / 1,800 行 / 零依赖 |
| 2026-12-09 | Nazmi25689 | 绿（wasm-gc 33/33，native 交 CI） | 认领 T1 |

---

## 11. 一页速查

| 我要… | 命令 |
|---|---|
| 验证基线 | `moon fmt --check && moon check --deny-warn && moon test --target wasm-gc` |
| 跑示例 | `moon run cmd/main --target native -- examples/access.log` |
| 看 JSON | `moon run cmd/main --target native -- --json examples/access.log \| jq .` |
| 看对拍视图 | `moon run cmd/main --target native -- --conformance examples/access.log` |
| 看部署对比 | `moon run cmd/main --target native -- --json --compare examples/before.log examples/after.log \| jq .` |
| 加一种方言 | 改 `json_line.mbt` + `classify_line_as`，然后加 `examples/` 与 CI 步骤 |
| 查 API | `moon ide doc "@moonbitlang/core/async/fs"` |
| 查警告 | `moon explain --diagnostic <code>` |
| 看 CI | `https://github.com/Nazmi25689/loglens-moonbit/actions` |
| 看口径台账 | `docs/conformance.md`（D1–D8） |
| 看工作契约 | `AGENTS.md` |
