# LogLens Query DSL Reference

LogLens includes a zero-dependency log query engine (`query_lexer.mbt`, `query_ast.mbt`, `query_parse.mbt`, `query_regex.mbt`, `query_index.mbt`, `query_eval.mbt`). Queries run from the CLI (`loglens query ...` or `--query ...`) or live over HTTP (`loglens serve` -> `/api/query?q=...`).

## Grammar

```text
<filter> [| group by <field>[, <field>...]] [| top <N> by <metric>] [| sort by <field> [asc|desc]]
```

- Every query starts with a boolean `<filter>` expression.
- Pipeline stages are separated by `|` and are optional.
- When `group by` is omitted, matching rows are summarized as a single aggregate group (`group = "all"`).
- Default ordering when `top` / `sort` are omitted sorts descending by `requests` (with deterministic key tie-breaking).

## Fields

| Field | Type | Description |
| --- | --- | --- |
| `status` | Integer (`Int32`) | HTTP status code (e.g., `200`, `404`, `502`) |
| `host` | String | Normalized client IP / host |
| `path` | String | Request path (with query string preserved) |
| `method` | String | HTTP method (`GET`, `POST`, etc.) |
| `hour` | Integer (`Int32`) | Hour of day (`0`–`23`) extracted from timestamp |
| `bytes` | Integer (`Int64`) | Response payload size in bytes (`-` counts as `0`) |

## Operators & Regular Expressions

- **Boolean combinators** (lowest to highest precedence: `or`, `and`, `not`, parentheses `(...)`)
- **Comparisons**:
  - Numeric (`status`, `hour`, `bytes`): `==`, `!=`, `<`, `<=`, `>`, `>=`
  - String (`host`, `path`, `method`): `==`, `!=`
  - Regex (`~`): matches a string field against a quoted pattern powered by a built-in **Thompson NFA** regex engine (zero backtracking exponential blowup).
- **Regex semantics**:
  - Globs inside `/.../` or standard regex atoms such as `.`, `*`, `+`, `?`, `[abc]`, `^`, `$`, `|` are supported (`*` directly after `/` behaves safely for path patterns like `"/api/*"`).
  - Unterminated strings, invalid escapes, or invalid operators report exact `line <L>:<C>: ...` positions to `stderr` and exit non-zero (with empty `stdout`).

## Aggregation & Sorting

- **`group by`**: single key (`host`, `path`, `method`, `status`, `hour`) or composite keys (`group by path, hour`).
- **`top N by <metric>`**: metrics supported are `requests`, `errors`, `error_rate_bps` (4xx+ rate in basis points, `0`–`10000`), and `bytes`.
- **`sort by <field> [asc|desc]`**: explicit ordering over `requests`, `errors`, `error_rate_bps`, `bytes`, or the grouping key.

## Bounded Inverted Index (`--max-index-bytes`)

To execute equality/bucket filters (`status == 500`, `hour == 12`, `host == ...`, `path == ...`) without scanning every entry repeatedly:

1. `LogIndex` indexes entries by status code, hour, host, and path up to `--max-index-bytes` bytes (**default: `67108864` / `64 MiB`**).
2. If estimated posting memory would exceed the budget (or `--max-index-bytes 0` is passed), LogLens immediately clears partial posting tables (`degraded = true`) and executes the query via sequential full scan over `entries`.
3. Every query path guarantees **bit-identical results** between indexed execution and `--max-index-bytes 0` full scan (verified in unit tests, CI, and the 1M-line performance benchmark).

## JSON Output Schema (`--json` & `/api/query`)

```json
{
  "matched": 2,
  "total": 11,
  "malformed": 1,
  "row_count": 1,
  "rows": [
    {
      "path": "/api/users",
      "requests": "2",
      "errors": "1",
      "error_rate_bps": "5000",
      "bytes": "2048"
    }
  ]
}
```

Metric fields in `--json` rows are formatted as JSON strings so `Int64` totals never lose precision in downstream tools like `jq` or browsers.

## Examples

```bash
# Find top 10 endpoints returning 5xx responses
moon run cmd/main --target native -- query 'status >= 500 | group by path | top 10 by requests' access.log

# Regex filter + composite group + JSON output on gzip input
moon run cmd/main --target native -- query 'status >= 200 and path ~ "/api/*" | group by path | top 5 by requests' --json examples/access.log.gz

# Force sequential scan (disable inverted index allocations)
moon run cmd/main --target native -- query 'status == 404 | group by host' --max-index-bytes 0 examples/access.log

# Render an HTML5 report table for query results
moon run cmd/main --target native -- query 'bytes > 1000 | group by path | top 10 by bytes' --html --out heavy.html examples/access.log

# Live query over HTTP
moon run cmd/main --target native -- serve --port 8080 examples/access.log
curl -G --data-urlencode 'q=status >= 500 | group by host' http://127.0.0.1:8080/api/query
```
