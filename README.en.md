# LogLens

[![mooncakes](https://img.shields.io/badge/mooncakes-Nazmi25689%2Floglens-6ea8fe)](https://mooncakes.io/docs/Nazmi25689/loglens)
[![CI](https://github.com/Nazmi25689/loglens-moonbit/actions/workflows/ci.yml/badge.svg)](https://github.com/Nazmi25689/loglens-moonbit/actions/workflows/ci.yml)
[![license](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

A **log ingestion, query, and conformance reporting system** written in MoonBit, targeting parity with [goaccess](https://goaccess.io/). **Unlike minimal single-format JSONL/HTTP log CLIs**, LogLens ships **6 auto-detected log dialects, pure-MoonBit transparent `.gz` inflation, `3.5 MiB` constant-scale RSS streaming (`1.1 GiB` benchmarked), a Thompson NFA Query DSL, three zero-build UI surfaces, and a 20-sample blocking differential gate against GoAccess 1.9** across **11,031** zero-dependency lines.

Install from `mooncakes.io`:

```bash
moon add Nazmi25689/loglens                # as a library
moon install Nazmi25689/loglens/cmd/main   # as a CLI binary
```

Zero third-party dependencies (`@moonbitlang/core` only). The analysis core performs zero I/O, so the entire engine runs uniformly across `native`, `wasm-gc`, and `js`, and can be unit-tested directly on in-memory strings.

LogLens supports **6 auto-detected log dialects**, transparent `.gz` inflation, chunked streaming aggregation, a composable **Query DSL** (Thompson NFA regex + memory-bounded inverted index), **multiple report & UI surfaces** (text, JSON, conformance diff view, self-contained HTML5 + inline SVG dashboard, ANSI TUI, and live HTTP `serve`), plus a **blocking differential gate against `goaccess` 1.9**.

> 中文版说明见 [`README.md`](README.md).

## Interfaces

One dataset, three zero-dependency surfaces (system light/dark theme adaptive):

**Static HTML5 + SVG Dashboard (`--html`):**

![Static Dashboard](https://raw.githubusercontent.com/Nazmi25689/loglens-moonbit/main/docs/images/report.png)

**Live Query Service (`serve`):**

![Live Query Service](https://raw.githubusercontent.com/Nazmi25689/loglens-moonbit/main/docs/images/serve.png)

**Terminal TUI Dashboard (`--tui`):**

![Terminal TUI](https://raw.githubusercontent.com/Nazmi25689/loglens-moonbit/main/docs/images/tui.png)

Reproduction commands for all three screenshots are documented in [`docs/images/README.md`](docs/images/README.md).

## Capabilities

| Module | Responsibility | Status |
| --- | --- | --- |
| `parser.mbt` | CLF / Combined parsing and 17-class malformed attribution | Stable |
| `json_line.mbt` | JSON-lines dialect & `--format auto` detector | Stable |
| `nginx_error.mbt` | `nginx-error` dialect with multiline folding | Stable |
| `caddy_traefik.mbt` | Nested Caddy & CamelCase Traefik JSON access logs | Stable |
| `alb.mbt` | AWS Application Load Balancer access logs | Stable |
| `gzip.mbt` | Pure-MoonBit RFC 1952 / 1951 inflate (single & multi-member) | Stable |
| `ingest.mbt` | Chunked streaming `Aggregator` | Stable |
| `stats.mbt` | Totals, 4xx+, 404, static assets, hourly buckets, top paths/hosts/methods/referers/UAs, issues | Stable |
| `query_*.mbt` | Query DSL lexer, recursive-descent parser, Thompson NFA regex, 64 MiB bounded inverted index, evaluator | Stable |
| `compare.mbt` | Pre/post-deployment 5xx comparison (basis points) | Stable |
| `report.mbt` / `json_report.mbt` | Text and JSON reporters | Stable |
| `conformance.mbt` | Canonical line-by-line conformance view | Stable |
| `dashboard.mbt` | Unified self-contained HTML5 + SVG dashboards (`html_report`, comparison/query tables, ANSI TUI) | Stable |
| `serve_router.mbt` | Pure HTTP router (`/`, `/api/stats`, `/api/query`, `/health`) | Stable |
| `cmd/main` | CLI flags, file I/O, `serve` shell (snapshot at startup), exit codes | Stable |

Current codebase size: **11031 MoonBit lines** (**6987** source + **4044** tests = **36.7%**), **166** unit tests, **6** dialects, **106** public API items.

## Quick Start

```bash
moon fmt --check
moon check --deny-warn
moon test --target wasm-gc   # or --target native / --target js

# Analyze & report surfaces
moon run cmd/main --target native -- examples/access.log
moon run cmd/main --target native -- --json examples/access.log | jq .total
moon run cmd/main --target native -- --html --out report.html examples/access.log
moon run cmd/main --target native -- --tui examples/access.log
moon run cmd/main --target native -- serve --port 8080 examples/access.log

# Dialects & transparent .gz decompression
moon run cmd/main --target native -- --format json examples/access.jsonl
moon run cmd/main --target native -- --format nginx-error examples/error.log
moon run cmd/main --target native -- --format alb examples/alb.log
moon run cmd/main --target native -- examples/access.log.gz

# Query DSL & bounded index
moon run cmd/main --target native -- query 'status >= 200 and path ~ "/api/*" | group by path | top 5 by requests' --json examples/access.log
moon run cmd/main --target native -- query 'status >= 500 | group by host' --max-index-bytes 67108864 examples/access.log

# Deployment comparison & conformance
moon run cmd/main --target native -- compare --json examples/before.log examples/after.log | jq .
moon run cmd/main --target native -- --conformance examples/access.log

# 30-second end-to-end demo
bash demo.sh
```

## Performance Benchmark

Measured on GitHub Actions `ubuntu-latest` (`--release --target native`) with [`bench/perf.sh`](bench/perf.sh) (workflow Run `48294782751`):

| Workload | Lines | Input Size | Wall Time | Throughput | Rate | Peak RSS |
| --- | --- | --- | --- | --- | --- | --- |
| Streaming `analyze --json` | 10,000,000 | 1,125.2 MiB | 25.76 s | **43.7 MiB/s** | **388,199 lines/s** | **3.5 MiB** |
| Query DSL (`--max-index-bytes 64MiB`) | 1,000,000 | 112.5 MiB | 2.66 s | 42.3 MiB/s | - | 673.1 MiB |
| Query DSL (`--max-index-bytes 0`, full scan) | 1,000,000 | 112.5 MiB | 2.27 s | 49.6 MiB/s | - | 639.6 MiB |

Streaming ingestion parses **1.1 GiB / 10M lines in 3.5 MiB constant-scale RAM** without buffering the file in memory, and indexed queries automatically clear partial postings and fall back to sequential scan when exceeding `--max-index-bytes` (`diff`-verified identical output).

## Dialects & Auto-Detection (`--format`)

- `clf`: Common / Combined Log Format (`LineIssue` bad-line diagnostics)
- `json`: JSON-lines union of common nginx schemas
- `nginx-error`: `YYYY/MM/DD HH:MM:SS [level] ...` with multiline continuation folding
- `caddy` / `traefik`: structured Caddy and Traefik JSON access logs
- `alb`: AWS Application Load Balancer access logs (strips client port and normalizes absolute URLs)
- `auto` (default): identifies dialect from the first non-blank line; `.gz` streams are auto-inflated via RFC 1952 magic bytes (`0x1f 0x8b`).

## Conformance & Documentation

- Conformance suite (`bench/verify_goaccess.sh`): **20/20** golden checks and **blocking GoAccess differential gates** in CI (`18/20` aligned scalar samples, `19/20` aligned panel samples; intentional edge cases `11_malformed_mix` / `D13` and `12_blank_lines` / `D14` skipped in differential and locked in `bench/golden/`).
- [`docs/conformance.md`](docs/conformance.md): field mapping and divergence ledger (`D1`–`D15`)
- [`docs/QUERY.md`](docs/QUERY.md): full Query DSL grammar, operators, NFA semantics, and JSON schema
- [`docs/DEVELOPMENT.md`](docs/DEVELOPMENT.md): engineering log, AI collaboration workflow, and real bug postmortems
- [`docs/PROPOSAL.md`](docs/PROPOSAL.md) & [`docs/PITCH.md`](docs/PITCH.md): competition proposal and 4-page defense outline
- [`CHANGELOG.md`](CHANGELOG.md): release history

## License

MIT.
