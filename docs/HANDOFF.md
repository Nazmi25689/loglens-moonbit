# HANDOFF — 给下一个智能体的施工说明

> 读者：接手这个仓库的 AI 智能体（或人）。
> 目标：让它在 10 分钟内知道**已经做了什么、现在能跑什么、下一步做什么、做到什么算合格**。
> 所有数字与状态截至 commit `a2af8e6`（2026-12-08），文档更新时请同步刷新第 3 节。

---

## 0. 30 秒速览

| 项 | 现状 |
|---|---|
| 项目 | LogLens：MoonBit 写的日志采集与查询系统，对标 goaccess |
| 形态 | 当前是**单文件 CLF/JSON-lines 分析 CLI**，还不是系统 |
| 代码量 | 1,800 行 MoonBit（源码 1,177 / 测试 623），文档 578 行 |
| 测试 | 33 个用例，`moon test --target wasm-gc` 全绿 |
| 门禁 | `moon fmt --check`、`moon check --deny-warn`、`moon info` 快照、三后端测试、CLI 六项契约，CI 全绿 |
| 依赖 | 零第三方依赖（只用 MoonBit core） |
| 下一步（按 ROI） | 流式读取 → 查询层 → goaccess 对拍 → TUI → 发布 |

**一句话任务**：把它从"一个分析脚本"做成"一个有查询层、有界面、数字可被外部对拍的日志系统"，体量到 10k+ 行。

---

## 1. 开工前必须做的三件事

1. 读 `AGENTS.md`（工作契约）和 `docs/conformance.md`（与 goaccess 的映射与差异台账）。它们是硬约束，不是参考资料。
2. 跑通验证循环，确认起点是绿的：

   ```bash
   moon fmt --check
   moon check --deny-warn
   moon test --target native     # 或 --target wasm-gc
   ```

3. 跑一次端到端，看输出长什么样：

   ```bash
   moon run cmd/main --target native -- examples/access.log
   moon run cmd/main --target native -- --json examples/access.log | jq .total
   moon run cmd/main --target native -- --conformance examples/access.log
   moon run cmd/main --target native -- --json --format json examples/access.jsonl | jq .
   moon run cmd/main --target native -- --json --compare examples/before.log examples/after.log | jq .
   ```

如果第 2 步不是绿的，**先修到绿再动别的**；不要在一棵红树上加功能。

---

## 2. 不可违反的硬约束

1. **分析内核不做 I/O**。`parser` / `json_line` / `stats` / `compare` / `report` / `json_report` / `conformance` 只收 `String`、只返回值。文件与进程只出现在 `cmd/main`。这条保证了库能在 wasm-gc/js 上跑、能用内存字符串测。
2. **库代码不许 panic**。坏行是数据，不是异常：必须落到 `LineIssue` 的某一类。
3. **公开输出是兼容面**。JSON 键名、报告分节、conformance 视图格式变更 = 破坏性变更，必须同一条提交里改 `docs/conformance.md`。
4. **`moon fmt` 之后才能提交**。CI 的 `Format gate` 会拦。
5. **量化行为必须有精确断言**。任何计数、百分比、转义、排序都要有 exact expectation；`contains(...)` 只允许出现在"文档存在性"这类弱断言上。
6. **排序用 `Array::sort_by`**。禁止手写 O(n²)。
7. **Int32 上的乘法先升到 Int64**。仓库曾因此在 2,147,484 请求处输出 `-99.-9%`。
8. **JSON 转义只走 `@json`**。禁止手写转义表（曾漏掉 `0x00-0x1f` 导致输出非法 JSON）。

---

## 3. 现状事实（更新文档时同步这一节）

```
HEAD: 见 `git log -1`    提交总数: 27+    CI: 绿（check + cli 两条作业）
moon.mod: Nazmi25689/loglens 0.2.0, preferred_target = native, 无依赖
```

| 文件 | 行数 | 职责 | 状态 |
|---|---|---|---|
| `parser.mbt` | 270 | CLF/Combined → `LineResult`；`LineIssue` 10 类 | 稳定 |
| `json_line.mbt` | 196 | JSON-lines 方言 + `detect_format` + `format_of_label` | 稳定 |
| `stats.mbt` | 181 | 聚合（总量/4xx+/404/静态/小时/Top 榜/坏行原因） | 稳定 |
| `compare.mbt` | 162 | 部署前后 5xx 变化（basis point） | 稳定 |
| `report.mbt` | 81 | 文本报告 | 稳定 |
| `json_report.mbt` | 76 | JSON 报告（转义委托 `@json`） | 稳定 |
| `conformance.mbt` | 63 | 对拍视图（逐行可 diff） | **骨架**，缺基准 |
| `cmd/main/main.mbt` | 148 | 参数、文件 IO、退出码 | 稳定 |
| 测试 5 个文件 | 623 | 33 个用例 | 覆盖上述全部 |

**已经能做的**：CLF/Combined/JSON-lines 解析、两种输出、部署对比、对拍视图、格式自动识别。
**还做不了的**：流式读取（整文件进内存）、nginx error/Caddy/Traefik、gzip、查询、任何界面、与真实 goaccess 的数字对拍。

---

## 4. 架构地图与可替换边界

```
            ┌──────────── cmd/main（唯一 I/O 边界）
            │  args → CliOptions → 选格式 → 读文件 → 派发
            ▼
  parser.mbt / json_line.mbt   ← 方言边界：classify_line / classify_line_as
            ▼
       stats.mbt               ← 分类边界：is_static_path（静态资源）
            ▼
  report.mbt / json_report.mbt / conformance.mbt   ← 输出边界
            │
            └── compare.mbt（独立入口，同样只吃 String）
```

改动时要守住的三条线：

- **加一种日志格式** → 只改 `json_line.mbt` 里的方言函数 + `classify_line_as` 的分支，`stats` 之后全部不动。
- **改静态资源判定** → 只改 `is_static_path`，并同步 `docs/conformance.md` 的 D2 条目。
- **加一个输出格式** → 新文件，复用 `Stats` 的只读字段，不要碰 `stats.mbt`。

---

## 5. 已完成（附证据）

| 里程碑 | 内容 | 证据 |
|---|---|---|
| W1 | 坏行分类（6→10 类 `LineIssue`） | `parser_wbtest.mbt` "malformed lines are classified" |
| W1 | 百分比 Int32 溢出修复 | `report_wbtest.mbt` "percent stays correct at the 2.1M-request boundary" |
| W1 | JSON 转义委托 `@json` | `report_wbtest.mbt` "control characters in a request path stay escaped" |
| W1 | 排行插入排序 → `sort_by` | `stats_wbtest.mbt` "equal counts fall back to key order" |
| W1 | 对拍视图 + 映射表 + 差异台账 | `conformance.mbt`、`docs/conformance.md`、`stats_wbtest.mbt` "conformance view matches the committed golden" |
| W1 | CI 门禁（8 项） | `.github/workflows/ci.yml` |
| W2 | JSON-lines 方言 + `--format auto/clf/json` | `json_line_wbtest.mbt`（7 例）、CI 步骤 `JSON-lines dialect run/assert` |
| W2 | 提交历史可追溯 | 26 条提交，一条提交一个关注点 |

---

## 6. 待办（按 ROI 排序，每条都有验收标准）

> 规则：一次只做一条；做完跑第 7 节的循环；提交信息写"为什么对"。

### T1 流式读取（预计 +400 行）
- **目标**：`analyze` 不再要求整文件在内存；按块读、按行切、边读边聚合。
- **先验证 API**：`moon ide doc "@moonbitlang/core/async/fs"` 看有没有流式读；没有就做"分块读 + 行缓冲"，接口先定成 `pub fn feed_line(state, line)` 之类的可增量形式。
- **验收**：
  - 新测试：同一份内容，一次性喂入与按 7 字节分块喂入，`Stats` 完全相等（含 `issues` 与 `hourly`）；
  - 新增 `--chunk-size` 或环境变量注入，CLI 上能跑 `examples/access.log` 且输出与旧路径逐字节一致。
- **禁区**：不要把流式状态塞进 `Stats`；聚合状态另立类型，`Stats` 保持"结果快照"。

### T2 nginx error 日志方言（预计 +250 行）
- **目标**：`--format nginx-error`，多行一条记录（首行 `2026/12/07 10:00:01 [error] 123#0: *45 ...`）。
- **验收**：新方言的 6 类坏行原因；`docs/conformance.md` 增 D8（goaccess 对此需自定义 log-format）；`examples/error.log` + 一个 CI 步骤。

### T3 gzip 输入（预计 +600 行，可延后）
- **目标**：直接读 `.gz` 访问日志（运维最常见形态）。
- **先查 registry**：有成熟 inflate 就复用，没有就实现 fixed+dynamic Huffman 的 inflate 子集。
- **验收**：与 `gzip -d` 解压后的内容做逐字节对比；压缩率不达标要写进 `docs/conformance.md`。

### T4 查询层 v0（预计 +3,000 行，**最关键**）
- **目标**：`loglens query 'status >= 500 and path ~ "/api/*" | group by path, hour | top 10 by requests'`。
- **拆分**：`query_lexer.mbt` → `query_ast.mbt` → `query_parse.mbt` → `query_eval.mbt`；索引放 `query_index.mbt`（时间桶 / 状态 / 路径前缀）。
- **验收**：
  - 语法错误必须有位置信息（行:列 + 期望 token）；
  - 同一查询对 `examples/access.log` 的结果，与等价的 `--conformance` 视图里对应字段一致；
  - 30 条语法/求值用例，含空结果、除零、`~` 正则边界。
- **禁区**：不要在 `stats.mbt` 里加查询分支；查询层吃 `LogEntry` 序列，产出通用 `Table`。

### T5 goaccess 对拍基准（预计 +300 行脚本 + 数据）
- **目标**：把"自证"换成"外部证明"。
- **做法**：pin 一个 goaccess 版本；`bench/corpus/` 放 20 个真实形态日志；`bench/jq/conformance.jq` 把 goaccess JSON 转成视图格式；`bench/golden/*.txt` 提交基准。
- **验收**：`diff` 为空，或每条差异都在 `docs/conformance.md` 有编号（D1–D7 已有先例）。
- **注意**：**不要手改 golden 让测试过**。

### T6 TUI 或 wasm 仪表盘（预计 +2,000 行）
- **目标**：用户体验那 25% 目前是 0 分。
- **先验证**：`moon ide doc "@moonbitlang/core/async"` 看终端/HTTP 能力；有就做 TUI（实时面板），没有就退化成分块渲染 + `--follow` 刷新。
- **验收**：30 秒可复现演示（README 里贴命令 + 截图位置）；`--follow` 下不阻塞聚合。

### T7 开发历程 + 发布（预计 +200 行文档）
- **目标**：可解释性 25%。
- **内容**：选题对标、AI 使用方式、对 goaccess 的取舍（对应 `docs/conformance.md` 的 D1–D8）、三次真实 bug 的发现过程（Int32 溢出、缺 `]`、CI 漏 `--json`）。
- **验收**：`moon package` 能出包；`mooncakes.io` 页面可访问；文章里的每条命令可复现。

---

## 7. 工作流（照做即可）

### 7.1 本地循环

```bash
moon fmt                     # 先格式化，再验证
moon check --deny-warn
moon test --target wasm-gc   # 沙箱/无 C 编译器时的可用后端
```

### 7.2 用 CI 当诊断工具（重要技巧）

**读不到 Actions 日志时**（无 admin 权限），把每个断言拆成两步：

```yaml
- name: X run      # 只跑命令 + cat 输出
  run: moon run ... > out.json; cat out.json
- name: X assert   # 只做断言
  run: jq -e '...' out.json
```

失败**步骤名**就成了诊断信号：`run` 红 = CLI 崩了/没输出；`assert` 红 = 数字或格式不对。这一轮靠它定位了三个 bug。

### 7.3 提交规范

- 一条提交一个关注点；信息里写"改了什么 + 为什么这样是对的"。
- 多行提交信息**写进文件再 `git commit -F`**（shell 里多行字符串会踩 MoonBit/引号问题）。
- 作者身份用仓库既有身份；**不要 force push**，出错就补一条修正提交并说明。
- 提交前确认 `git status --short` 为空。

### 7.4 环境坑（实测）

| 现象 | 原因 | 解法 |
|---|---|---|
| `@process.run(...)`: 沙箱拦截 `NUL` | Windows 上 `stdin=Empty` 会碰 NUL 设备 | 用 `stdin=Inherit` |
| `moon test --target native` 失败于 gcc | 沙箱拦子进程编译 C 运行时 | 本地用 `--target wasm-gc`，native 交给 CI |
| `git -C ...` 被拒 | 全局选项在子命令前被策略拒绝 | 用脚本级 `cwd` 切目录 |
| `moonbitlang/x` 解析不到 | 环境 registry 只有 core | 保持零依赖，只用 core |

### 7.5 MoonBit 语言坑（本仓库踩过）

- `test` 是关键字，不能当变量名（写 `test_lines`）。
- `.is_ok()` / `.is_err()` 已移除，用 `x is Ok(_)` / 模式匹配。
- `pub struct` 的字段**默认可读**，字段上再写 `pub` 会报 `redundant_modifier`。
- 多行字符串 `#|...` 作为函数实参被弃用，要包一层括号 `( #|... )`。
- `if` 表达式不能直接当二元运算的操作数（`er + if c {1} else {0}` 解析失败），先绑定成 `let`。
- `Map::length()` 返回 Int32，`Array::length()` 返回 Int，别混。
- `Json::String/Number(...)` 只能用于模式匹配；构造用 `Json(value)` 与 `Json::number(d, repr=...)`。`Json(Int64)` 会序列化成字符串，必须走 `repr`。

---

## 8. 最终预期（做到什么算完成）

### 8.1 验收口径（赛事原文）

- 完成度 25%：按**申报书声明的 Scope** 验构建、运行、关键路径可触发、可复现。
- 工程质量 25%：模块职责、可替换边界、风格一致、测试覆盖关键路径与异常。
- 可解释性 25%：开发历程文章 + AI 使用方式 + 对开源工作的取舍。
- 用户体验 25%：目标用户（含 AI 代理）的上手难度与全流程流畅度。
- 规模参考：**建议 ≥10,000 行有效 MoonBit**（当前 1,800 行 = 18%）。

### 8.2 本项目的完成定义（Definition of Done）

全部满足才算"可以提交"：

1. `moon check --deny-warn`、`moon fmt --check` 干净；三后端测试绿。
2. 体量 ≥ 10,000 行，其中测试 ≥ 30%；测试用例 ≥ 120 个。
3. 至少 5 种日志方言；`--format auto` 能识别它们。
4. 查询层可用，带 30 条以上用例与错误定位。
5. `bench/golden/` 里 ≥20 个真实日志的 goaccess 基准，`diff` 为空或差异全部登记在 `docs/conformance.md`。
6. 一个 30 秒可复现的演示（TUI 或仪表盘），README 有命令。
7. `docs/conformance.md` 的每一条差异都有"为什么"。
8. 开发历程文章发布，其中每条命令可复现。
9. 仓库历史连续可追溯，每条提交一个关注点。

### 8.3 数字目标

| 指标 | 现在 | 目标 |
|---|---|---|
| MoonBit 总行数 | 1,800 | ≥10,000 |
| 测试用例 | 33 | ≥120 |
| 方言数 | 2 | ≥5 |
| 外部对拍样本 | 0 | ≥20 |
| 可演示界面 | 无 | 1 个 |

---

## 9. 约定

- 状态词：**稳定**（有测试且无已知缺陷）/ **骨架**（接口定了、逻辑未全）/ **未开始**。
- 待办编号 `T1..T7` 与第 6 节一致；提交信息里可引用（如 `feat(query): T4 lexer`）。
- 差异编号 `D1..Dn` 只增不改，写在 `docs/conformance.md`。
- 本文档每完成一个 `T` 项就更新第 3 节的事实表与第 6 节的状态。
