# 答辩展示大纲（对应四个 25% 评审维度）

> 每页聚焦 **1 个核心主张 + 可核验数字证据 + 1 条现场可跑命令**，全部命令已在仓库实测与 CI 覆盖。

---

## 第 1 页：工程规模与可验证性（25%）

- **核心主张**：**不靠口头自夸，每个统计数字和性能指标都由外部工具（GoAccess 1.9 + 1.1 GiB 真机跑分）直接证明。**
- **关键证据**：
  - 全仓库 **11031 行** MoonBit（零第三方依赖），测试 **4044 行 / 166 个用例（36.7%）**，`native` / `wasm-gc` / `js` 三后端全绿。
  - 20 份边界日志语料对拍 `goaccess 1.9`：`scalars` 18/20、`panels` 19/20 在 GitHub Actions 作为**阻塞门禁**运行，仅有的 2 处刻意差异（D13 / D14）白纸黑字写在 [`docs/conformance.md`](conformance.md)。
  - **10,000,000 行 / 1,125.2 MiB 实测基准**（`--release --target native`）：**43.7 MiB/s**（**388,199 行/s**），峰值内存仅 **3.5 MiB**（Run `48294782751`）。
- **现场演示命令**：
  ```bash
  bash bench/verify_goaccess.sh
  ```

---

## 第 2 页：系统设计与核心技术（25%）

- **核心主张**：**用纯函数内核把流式解析、RFC 1951/1952 解压与带内存守护的 Query DSL 编译器做成一个可嵌入、可证明不 OOM 的系统。**
- **关键证据**：
  - **纯内核隔离**：17 个核心 `.mbt` 模块全部零 I/O，只吃 `String`/`BytesView`、只返回值；`cmd/main` 独占文件流式分块、HTTP 监听与退出码。
  - **手写核心算法**：纯 MoonBit 动态哈夫曼 `.gz` 解压（720 行）、`Aggregator` 增量流式聚合（327 行）、自研查询编译器（词法 / 递归下降 / Thompson NFA 正则 / 有界倒排索引，共 2,363 行）。
  - **防爆内存守护**：`--max-index-bytes`（默认 64 MiB）超限自动释放倒排表退化为全表扫描，且保证输出结果逐字节相等。
- **现场演示命令**：
  ```bash
  moon run cmd/main --target native -- query 'status >= 200 and path ~ "/api/*" | group by path | top 5 by requests' --json examples/access.log
  ```

---

## 第 3 页：用户体验与产品化（25%）

- **核心主张**：**一条命令覆盖 6 种主流日志格式，既能出文本/JSON 给脚本，也能零依赖生成 SVG 仪表盘、框线 TUI 和本地查询服务（启动时读取日志）。**
- **关键证据**：
  - **6 方言自动识别 + 透明 gzip**：`clf`、`json`、`nginx-error`（多行折叠）、`caddy`、`traefik`、`alb`，首行自动判定；`.gz` 按魔数自动流式解压。
  - **六位一体交互载体**：文本报告、`--json`、`--conformance`、`--html`（带内联 SVG 柱状图与 XSS 转义，支持分析/对比/查询）、`--tui` 框线终端面板、以及 `loglens serve --port 8080`（含 `/api/stats` 和 `/api/query`）。
  - **开箱即用包装**：30 秒一键脚本 `demo.sh`、`.moonignore` 包体洁净检查（`moon package --list` 校验）、双语 README 与独立 `docs/QUERY.md`。
- **现场演示命令**：
  ```bash
  bash demo.sh
  ```

---

## 第 4 页：可解释性与生态价值（25%）

- **核心主张**：**项目开发全过程、AI 协作方法、真实踩坑复盘与提交历史完全透明，拆箱即可复用到 MoonBit 生态。**
- **关键证据**：
  - **透明工程脉络**：[`docs/DEVELOPMENT.md`](DEVELOPMENT.md) 记录了“先写验收与 golden，再写功能”的任务卡模式、人机分工边界，以及 Int32 溢出 / 对比 JSON 少括号 / 空白行口径漂移三次真实缺陷的定位过程。
  - **语义契约台账**：[`docs/conformance.md`](conformance.md) 用 D1–D15 逐条解释“为什么这样设计”。
  - **历史连续可追溯 + 已发布可用**：一次提交聚焦一个关注点（提交信息写明修改内容与正确性理由）；通过 `.moonignore` 剥离测试语料，已发布 `Nazmi25689/loglens@0.3.0` 至 `mooncakes.io`（106 项公开 API），支持直接通过 `moon add Nazmi25689/loglens` 复用。
- **现场演示命令**：
  ```bash
  git log --oneline -n 15
  ```

---

## 90 秒现场演示脚本（四幕节奏）

1. **0–10 s · 多方言秒级解析**：`moon run cmd/main --target native -- --top 5 examples/access.log` — “一条命令，6 种日志方言自动识别 + 17 类坏行归因”。
2. **10–30 s · 带内存防线的查询层**：`moon run cmd/main --target native -- query 'status >= 500 | group by path | top 5 by requests' --json examples/access.log` — “不是 grep，是 Thompson NFA 正则 + 倒排索引下推；索引超 64 MiB 自动退化为顺序扫描，结果逐字节一致”。
3. **30–55 s · 同一份数据的多端呈现**：展示 `--tui` 与 `--html`（或 `docs/images/` 三图） — “同一套无 I/O 内核同时驱动终端面板、自包含 SVG 仪表盘和本地 HTTP 查询服务，零构建工具链”。
4. **55–90 s · 外部基准阻塞对拍**：`bash bench/verify_goaccess.sh` — “20 份边界语料逐字段对拍 GoAccess 1.9，CI 阻塞门禁把关，每一条指标差异都有台账可查”。
