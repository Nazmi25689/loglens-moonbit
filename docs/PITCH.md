# 答辩展示大纲（1:1 对照官网四维评分表与完成支持验收清单）

> 每页聚焦 **1 个核心主张 + 可核验数字证据 + 1 条现场可跑命令**，全部命令与数据均在仓库实测及 GitHub Actions CI 覆盖。

---

## 第 1 页：工程深度与实现强度（25 分）

- **核心主张**：**完整交付可验证的多方言流式日志采集与查询系统，经过 1.1 GiB 真机压测与三后端实测验证，主动交代边界与范围取舍。**
- **关键证据**：
  - **体量与完整性**：全仓库 **11,031 行** MoonBit（源码 **6,987** 行 + 测试 **4,044** 行，占比 **36.7%**），**166 个**单元测试、**0 第三方依赖**，覆盖 **6 种方言自动识别 + 透明 gzip + Query DSL + 部署对比 + 三端可视化界面**。
  - **压测实证**：`10,000,000` 行 / `1,125.2 MiB` 日志流式分析耗时 **25.76 s**，吞吐 **43.7 MiB/s**（**388,199 行/s**），峰值内存仅 **3.5 MiB**（Workflow Run `48294782751`，`--release --target native`）。
  - **范围变化与未完成事项（主动交代）**：
    - **主动增量（超出初审范围）**：在初审 CLI 基础上补齐了 AWS ALB 方言、纯 MoonBit RFC 1951/1952 `.gz` 解压、`--max-index-bytes` 防爆退化、HTML5/TUI/`serve` 三端界面与 GoAccess CI 阻塞对拍。
    - **刻意边界与未实现项（Non-Goals）**：明确不做分布式集群抓取、不做交互式 curses 键盘事件循环、本期不含实时 `--follow` tail（详见 [`docs/PROPOSAL.md`](PROPOSAL.md) §2 与 [`docs/HANDOFF.md`](HANDOFF.md) §1）。
- **现场演示命令**：
  ```bash
  bash demo.sh
  ```

---

## 第 2 页：技术贡献与攻关（25 分）

- **核心主张**：**以纯无 I/O 内核隔离副作用，手写动态哈夫曼解压、Thompson NFA 与防爆内存倒排索引，解决“零依赖、可移植、不 OOM”三大难点。**
- **关键证据**：
  - **零 I/O 纯函数内核设计**：20 个核心库 `.mbt` 模块（`6,498` 行）全部零 I/O、零 panic（17 类 `LineIssue` 归因），仅 `cmd/main`（`489` 行）负责分块读文件、HTTP 监听与退出码，使核心库天然跑通 `native` / `wasm-gc` / `js` 三后端。
  - **核心算法手写攻关**：
    - 纯 MoonBit RFC 1951/1952 `.gz` 流式解压（`720` 行，支持 stored/fixed/dynamic 块、多成员流与 CRC-32）。
    - 自研 Query DSL 编译器与 Thompson NFA 线性时间正则引擎（共 `2,363` 行，从根源避免正则回溯指数爆炸，错位精确到 `line:col`）。
  - **约束与边界取舍**：`--max-index-bytes`（默认 `64 MiB`）超限时自动清空倒排索引并退化为顺序扫描，并通过 `diff` 验证结果逐字节一致；占比与 bps 累加统一升维 `Int64` 防止 `Int32` 溢出；HTML 页面全链路 `html_escape` + 内联 JSON `\u003c` 防 XSS。
- **现场演示命令**：
  ```bash
  moon run cmd/main --target native -- query 'status >= 200 and path ~ "/api/*" | group by path | top 5 by requests' --json examples/access.log
  ```

---

## 第 3 页：生态增量（25 分）

- **核心主张**：**补齐 MoonBit 生态“多方言、可外部对拍、可作库嵌入”的系统级日志分析空白，用 GoAccess 1.9 阻塞差分与 mooncakes 分发证明生态价值。**
- **关键证据**：
  - **独立外部基线对拍**：构建 20 份真实边界语料与 [`docs/conformance.md`](conformance.md) 语义台账（D1–D15），在 GitHub Actions 中以 `goaccess 1.9` 作为**阻塞门禁**（`scalars` 18/20、`panels` 19/20 逐字段对齐；D13/D14 刻意差异公开记录并由 `bench/golden/` 锁定）。
  - **显著生态增量**：区别于仅覆盖单一 JSONL/HTTP 格式的轻量 CLI，本仓库提供 6 方言自动识别、透明 `.gz` 解压与零构建 HTML5/TUI/`serve` 界面。
  - **开箱可复用发布**：已正式发布 `Nazmi25689/loglens@0.3.1` 至 `mooncakes.io`（`106` 项 `.mbti` 守护的纯内存公开 API），可通过 `moon add Nazmi25689/loglens` 作库嵌入，或 `moon install Nazmi25689/loglens/cmd/main` 安装 CLI（`.moonignore` 剥离语料与文档）。
- **现场演示命令**：
  ```bash
  bash bench/verify_goaccess.sh
  ```

---

## 第 4 页：开发与验证能力（25 分）

- **核心主张**：**建立“任务卡拆解 → Golden 回归 → 外部基线门禁 → 真实 Bug 复盘”的可重复 AI 协同验证闭环。**
- **关键证据**：
  - **稳定可重复的协作 Harness**：[`docs/HANDOFF.md`](HANDOFF.md)（T1–T7 任务预算/禁区/验收）配合 [`AGENTS.md`](../AGENTS.md) 和 51 步自动化 CI（`.github/workflows/ci.yml` 的 `check` + `cli` 两作业，覆盖 `moon fmt --check`、`--deny-warn`、`moon info` `.mbti` 快照、`native`/`wasm-gc`/`js` 全量测试与 CLI 契约）。
  - **实战拦截与防错闭环**：[`docs/DEVELOPMENT.md`](DEVELOPMENT.md) 完整记录了人机分工原则与 3 次真实缺陷的发现、定位与回归锁定过程（2.1M 请求 `Int32` 溢出为负百分比、对比 JSON 少闭合括号、空白行计数在 `--format clf` 与 `auto` 间口径漂移）。
  - **提交历史清晰可追溯**：一提交聚焦一个关注点，提交信息写明修改内容与正确性理由。
- **现场演示命令**：
  ```bash
  git log --oneline -n 15
  ```

---

## 完成支持（9 项官方门槛）逐条自查

1. **MoonBit 为主实现语言**：11,031 行纯 MoonBit，零第三方依赖。
2. **GitHub 仓库公开、提交清晰**：`https://github.com/Nazmi25689/loglens-moonbit` 公开可访问，历史连续可追溯。
3. **源码结构清晰、核心完整**：20 个零 I/O 核心库模块 + `cmd/main` 唯一 I/O 边界，功能全部闭环。
4. **README 含目标、安装、用法与可复现示例**：[`README.md`](../README.md) 与 [`README.en.md`](../README.en.md) 均含三张实机截图、安装命令与复现流程。
5. **CI 覆盖检查、构建、测试**：`check` + `cli` 共 51 步门禁全绿（含三后端与 GoAccess 对拍）。
6. **至少一个可运行示例**：`examples/` 目录含 9 份多方言与 `.gz` 样例，以及 `demo.sh` 30 秒一键脚本。
7. **完整测试覆盖核心路径**：166 个单元测试（4,044 行，占比 36.7%）+ 20 份 Golden 回归。
8. **发布到 mooncakes.io**：`Nazmi25689/loglens@0.3.1` 已在线发布并验证 `moon add` 可拉取。
9. **OSI 认可开源许可证及合规**：根目录 `LICENSE` 为 MIT；零外部拷贝代码，对标 `goaccess`（MIT）规范无侵权。

---

## 90 秒现场演示脚本（四幕节奏）

1. **0–10 s · 多方言秒级解析**：`moon run cmd/main --target native -- --top 5 examples/access.log` — “一条命令，6 种日志方言自动识别 + 17 类坏行归因”。
2. **10–30 s · 带内存防线的查询层**：`moon run cmd/main --target native -- query 'status >= 500 | group by path | top 5 by requests' --json examples/access.log` — “不是 grep，是 Thompson NFA 正则 + 倒排索引下推；索引超 64 MiB 自动退化为顺序扫描，结果逐字节一致”。
3. **30–55 s · 同一份数据的多端呈现**：展示 `--tui` 与 `--html`（或 `docs/images/` 三图） — “同一套无 I/O 内核同时驱动终端面板、自包含 SVG 仪表盘和本地 HTTP 查询服务，零构建工具链”。
4. **55–90 s · 外部基准阻塞对拍**：`bash bench/verify_goaccess.sh` — “20 份边界语料逐字段对拍 GoAccess 1.9，CI 阻塞门禁把关，每一条指标差异都有台账可查”。
