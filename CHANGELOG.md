# Changelog

All notable changes to `Nazmi25689/loglens` are documented in this file.

## [0.3.0] - 2026-12-09

### Added
- **Interactive UI & Live Server (`T6`)**:
  - Self-contained HTML5 + inline SVG dashboard (`--html [--out FILE]`) for `analyze`, `compare`, and `query` with XSS-safe HTML and script-JSON escaping (`dashboard.mbt`).
  - Box-drawn ANSI TUI views (`--tui`) for terminal dashboards and deployment comparisons.
  - Pure HTTP router (`serve_router.mbt`) and live `loglens serve [--port N] [--format X] [--max-index-bytes N] <file>` server exposing `/`, `/api/stats`, `/api/query?q=...`, and `/health`.
- **Dialects & Panels**:
  - AWS Application Load Balancer (`alb`) access log dialect (`alb.mbt`) with quoted-field parsing and URL normalization, auto-detected by `--format auto`.
  - HTTP method, referrer, and User-Agent ranking panels (`method_counts`, `referrer_counts`, `agent_counts`).
- **Safety, Benchmarks & Productization**:
  - Configurable `--max-index-bytes` posting-index memory cap (default `64 MiB`) with automatic sequential-scan fallback (`query_index.mbt`).
  - Reproducible 1 GB / 10M-line native benchmark (`bench/perf.sh` + `.github/workflows/perf.yml`), measuring `43.7 MiB/s` (`388,199 lines/s`) and `3.5 MiB` peak RSS on 10,000,000 lines (`1,125.2 MiB`).
  - Blocking GoAccess 20-sample differential CI gate (`scalars` compares 18 of 20 samples, `panels` 19 of 20: `11_malformed_mix`/`D13` is skipped in both modes and `12_blank_lines`/`D14` in scalars only, each still locked by `bench/golden/`), with documented divergences `D12`–`D15`.
  - Package hygiene (`.moonignore`), `demo.sh`, `docs/QUERY.md`, `README.en.md`, `CHANGELOG.md`, and competition delivery docs (`docs/PROPOSAL.md`, `docs/PITCH.md`).

### Changed
- Bumped package version from `0.2.0` to `0.3.0` (`moon.mod`, `cmd/main/main.mbt`).
- Unified `html_escape` in `html_report.mbt` so control characters are always stripped cleanly across both `html_report.mbt` and `dashboard.mbt`.

## [0.2.0] - 2026-12-09

### Added
- Streaming incremental parser & `Aggregator` (`ingest.mbt`) with bounded memory across chunked inputs.
- Multiline `nginx-error` log dialect (`nginx_error.mbt`) and nested JSON `caddy` / `traefik` dialects (`caddy_traefik.mbt`).
- Pure-MoonBit RFC 1951/1952 gzip decompression (`gzip.mbt`) supporting stored, fixed, and dynamic Huffman blocks and multi-member streams.
- Composable Query DSL (`query_lexer.mbt`, `query_ast.mbt`, `query_parse.mbt`, `query_regex.mbt`, `query_index.mbt`, `query_eval.mbt`) with `line:col` errors and Thompson NFA regex matching.
- 20-sample conformance corpus, golden outputs, and `bench/verify_goaccess.sh`.
- Development log (`docs/DEVELOPMENT.md`).

## [0.1.0] - 2026-12-08

### Added
- Initial pure-MoonBit CLF/Combined and JSON-lines analyzer, deployment 5xx comparison (`compare.mbt`), text/JSON/conformance reports, and native CLI shell (`cmd/main`).
