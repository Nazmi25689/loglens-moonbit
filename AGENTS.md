# AGENTS.md — working agreement for loglens

This file is the contract for anyone (human or agent) changing this repository.
It exists because most of this codebase is written with AI assistance: the
reviewer must be able to check the invariants below without reading everything.

## Non-negotiables

1. `moon check --deny-warn` and `moon fmt --check` must be clean before a commit.
2. `moon test --target native` (and `--target wasm-gc`) must pass.
3. The analysis core never performs I/O. `parser.mbt`, `stats.mbt`,
   `compare.mbt`, `report.mbt`, `json_report.mbt` and `conformance.mbt` take
   `String` in and produce values out. Only `cmd/main` touches the filesystem
   or the environment. This is what keeps the core runnable on wasm-gc/js and
   testable with in-memory fixtures.
4. No `panic`/`abort` in library code. Errors are `Option`, an enum case, or a
   raised error caught at the CLI boundary. A malformed log line is data, not a
   crash: it must classify into a `LineIssue`.
5. Public output is a compatibility surface. Renaming a JSON key, reordering a
   report section, or changing the conformance view is a breaking change:
   update `docs/conformance.md` in the same commit.

## Where things live

| File | Responsibility | Replaceable boundary |
| --- | --- | --- |
| `parser.mbt` | one raw line → `LineResult` | log-format support hangs off `classify_line` |
| `stats.mbt` | aggregation over whole content | MIME/static classification is `is_static_path` alone |
| `compare.mbt` | before/after 5xx rate comparison | grouping key is `strip_query(path)` |
| `report.mbt` | text output | — |
| `json_report.mbt` | JSON output | escaping is delegated to `@json`, never hand-written |
| `conformance.mbt` | canonical diffable view | the format is documented in `docs/conformance.md` |
| `cmd/main` | argument parsing, file I/O, exit codes | — |

## Test rules

- Every behaviour change needs a white-box test next to the code
  (`*_wbtest.mbt`), named after the behaviour, not the function.
- Anything that could regress a number (a count, a percentage, an escape, an
  ordering) needs an exact expectation, not a smoke assertion.
- Two specific regressions must never come back:
  - `percent` computing `count * 1000` in Int32 (overflowed at 2,147,484);
  - a hand-written JSON escape table missing control characters.
- Blank lines are not malformed. A trailing `\n` must never inflate
  `malformed`.

## Conformance work

- `bench/golden/` holds reference data, never generated noise. Do not edit a
  golden file to make a test pass; if our number is wrong, fix the code, and if
  goaccess disagrees on purpose, add a row to `docs/conformance.md` first.
- The conformance view is compared line by line. New metrics are appended at
  the end of their section so old goldens diff cleanly.

## Commits

- One concern per commit; the message says what changed and why it is correct
  (`fix: percent overflowed Int32 at 2.1M requests`, not `update`).
- Commit history is part of the submission: keep it continuous and traceable.
- Do not commit generated files (`target/`, `*.json` produced by CI runs).

## Scaling rules

- Rankings must use `Array::sort_by` (O(n log n)). The 2026-12 review found an
  insertion sort that was O(n²) in the number of distinct paths.
- Byte totals are Int64. Request counts are Int32 and every multiplication on
  them must be widened before use.
