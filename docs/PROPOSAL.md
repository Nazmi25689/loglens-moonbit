# 参赛申报书：LogLens（基于 MoonBit 的零依赖日志采集与查询系统）

> 对应仓库：`https://github.com/Nazmi25689/loglens-moonbit`（当前版本 `0.3.1`，MIT 协议）

## 1. 项目概述与应用场景

运维与后端排障中，访问日志与错误日志分析是高频刚需。C 语言开源工具 `goaccess`（MIT）是单机场景的既有标准答案；**区别于生态中仅覆盖单一 JSONL/HTTP 格式的轻量解析 CLI，LogLens 是面向多方言运维场景的完整系统级实现**——提供 **6 种方言自动识别、纯 MoonBit 透明 gzip 解压、20 样本 GoAccess 1.9 阻塞式逐字段对拍、Thompson NFA + 有界索引 Query DSL 与 11,031 行零第三方依赖工程实现**。

**LogLens** 解决三个直接场景：
1. **单机高速流式统计**：直接解析 GB 级原生或 `.gz` 压缩日志，输出固定指标、多维排行与部署对比（支持 `clf` / `json` / `nginx-error` / `caddy` / `traefik` / `alb` 六类方言的 `--format auto` 首行自动识别）。
2. **线上故障即席检索**：通过自研 Query DSL 对状态码、主机、路径正则、小时、字节数做过滤、分组与 Top-N 聚合，且索引内存可设上限并在超限时自动退化为全表扫描，避免 OOM。
3. **跨载体报告与实时服务**：零成本切换文本报告、`--json`、逐行对拍视图 `--conformance`、自包含 HTML5+SVG 仪表盘（`--html`）、框线终端面板（`--tui`）与本地 HTTP 查询服务（`loglens serve`）。

## 2. 明确边界（Scope & Non-Goals）

### 我们做什么（In Scope）
- 零第三方依赖（仅 `@moonbitlang/core`），分析内核与文件 / 网络 / 环境变量完全隔离，支持 `native`、`wasm-gc`、`js` 三后端构建与测试。
- 6 种日志方言自动识别、多行错误日志折叠、纯 MoonBit RFC 1951/1952 `.gz` 流式解压。
- 基于词法 / 递归下降 / Thompson NFA / 有界倒排索引的离线与在线查询引擎。
- 以 `goaccess 1.9` 为外部基准的 20 样本逐字段对拍体系与公开差异台账（`docs/conformance.md`）。

### 我们明确不做什么（Non-Goals）
- **不做分布式集群采集 / 远程存储**：LogLens 定位为单机便携 CLI 与嵌入式内核，不替代 Loki / Elasticsearch 等重型集群。
- **不做交互式 curses 键盘事件循环**：优先保证框线 TUI（`--tui`）和单文件无外部依赖 HTML5 仪表盘（`--html` + `serve`）在任意 SSH / CI / 离线环境稳定输出。
- **不做隐式时区转换或宽松容错**：日志时间戳按原时区统计（D3），越界 HTTP 状态码与非数字字节数严格判错归因（D13），确保指标语义可被外部复核。

## 3. 系统架构与核心技术路线

1. **纯内核 / 薄边界分层**：
   - `parser` / `json_line` / `nginx_error` / `caddy_traefik` / `alb` / `gzip` / `ingest` / `stats` / `query_*` / `compare` / `report` / `json_report` / `conformance` / `dashboard` / `serve_router` 全为纯函数或内存状态机，零 I/O、零 panic。
   - `cmd/main` 是唯一的操作系统边界（文件分块流式读取、`@http.Server` 套接字监听与退出码控制）。
2. **流式状态机与有界压缩解包**：
   - `Aggregator` 按行缓冲跨块拼接记录，`nginx-error` 支持异常堆栈多行折叠，实测 **10,000,000 行 / 1,125.2 MiB 流式统计峰值 RSS 仅 3.5 MiB**。
   - 纯 MoonBit 实现 stored / fixed / dynamic Huffman 解码与多成员 `.gz` 流 CRC-32 / ISIZE 校验。
3. **Query DSL 编译器与 Thompson NFA 引擎**：
   - 完整实现 `query_lexer.mbt` -> `query_ast.mbt` -> `query_parse.mbt`（带精确 `line:col` 错误定位）-> `query_regex.mbt`（无回溯指数爆炸的 Thompson NFA）-> `query_index.mbt`（默认 `64 MiB` 上限的倒排索引，超限清表退化）-> `query_eval.mbt`。
4. **GoAccess 外部对拍门禁**：
   - 先定义 `--conformance` 逐行规范视图与 `bench/jq/conformance.jq` 映射脚本，通过 20 份边界语料对拍并在 CI 中对对齐样本启用阻塞门禁，全部语义差异登记在 `docs/conformance.md`（D1–D15）。

## 4. 关键工程风险与对策

| 风险点 | 具体表现 | 已落地的工程对策 |
| --- | --- | --- |
| 超大日志导致查询索引 OOM | 百万行以上构建全量倒排表易触发内存暴涨 | 新增 `--max-index-bytes`（默认 `64 MiB`），超限时清空部分索引并退化为顺序扫描，已测与全表扫描结果逐字节一致 |
| 统计百分比 / 字节数溢出 | 高请求量时 `Int32 * 1000` 溢出为负百分比 | 所有比值、千分比（bps）与字节累加统一升维至 `Int64`，并补齐边界单测 |
| XSS 注入风险 | 恶意请求路径带 `<script>` 污染 HTML 仪表盘 | 统一经 `html_escape` 过滤控制字符与标签，并对内联 JSON 做 `\u003c` / `\u003e` / `\u0026` 转义 |
| 坏行归因与空白行语义歧义 | 历史曾出现 `--format clf` 与 `auto` 对空白行计数不一致 | 统一 `Blank` / 17 类 `LineIssue` 归因逻辑，并以 20 份 `bench/golden/` + GoAccess CI 阻塞门禁锁定 |

## 5. 可验证实证基础

以下数字均可在仓库直接复现验证（截至最新提交，`0.3.1`）：
- **代码体量与测试密度**：MoonBit 总代码 **11031 行**（源码 **6987** 行 + 测试 **4044** 行，测试占比 **36.7%**），共计 **166 个**单元测试、**106 项**公开 API（`.mbti` 快照守护）。
- **三后端移植性**：CI 每次提交强制跑通 `native` / `wasm-gc` / `js` 三后端全量测试、`moon fmt --check` 与 `moon check --deny-warn`（0 警告）。
- **外部对拍证明**：20 份真实形态语料（`bench/corpus/*.log`）金标准全部匹配；GoAccess 1.9 CI 阻塞差分 `scalars` 校验 18/20 对齐样本、`panels` 校验 19/20 对齐样本（余下 2 项刻意差异 D13/D14 见 `docs/conformance.md`）。
- **1.1 GiB 实测性能（Run `48294782751`，`--release --target native`）**：
  - 流式 `analyze --json`（10,000,000 行 / 1,125.2 MiB）：耗时 **25.76 s**，吞吐 **43.7 MiB/s**（**388,199 lines/s**），峰值内存 **3.5 MiB**。
  - Query DSL（1,000,000 行 / 112.5 MiB）：64 MiB 有界退化 **2.66 s**（峰值 RSS 673.1 MiB），`--max-index-bytes 0` 扫描 **2.27 s**（峰值 RSS 639.6 MiB），输出逐字节一致。

## 6. 个人与团队背景

- **仓库维护者**：Nazmi25689（GitHub `Nazmi25689/loglens-moonbit`）
- **教育背景与方向**：成都东软学院网络工程专业大三学生，技术方向偏 AI 应用开发；擅长结合 AI 编程工具快速把想法工程化落地为可运行、可演示的 Web / AI 与系统工具产品。
- **工程与竞赛经历**：
  - **C++ Socket 即时通讯系统**：基于 C++ Socket 实现多线程、多客户端即时通讯系统，具备扎实网络通信与并发编程基础。
  - **华为开发者大赛（独立参赛）**：独立完成多智能体互动课堂项目，实现知识点讲解、多 Agent 协同授课、随堂答题与学习评估报告的完整闭环并已提交。
  - **开源项目 `loglens-moonbit`**：初审版本即实现 MoonBit 日志分析 CLI、JSON 输出、Top 统计、双日志对比与按小时统计（18 项测试 + CI），已通过 **MoonBit 黑客松初审**；随后持续主导需求拆解、验收门禁制定与 GoAccess 外部对拍，将项目演进至当前 `0.3.1` 版本（11031 行、166 项测试、6 方言、Query DSL、HTML5/TUI/`serve` 并已发布至 `mooncakes.io`）。
