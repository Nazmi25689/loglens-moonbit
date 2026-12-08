# loglens-moonbit

A Common Log Format analyzer written in [MoonBit](https://www.moonbitlang.com/).
It reads a web server access log and reports request totals, malformed lines,
unique IPs/paths, error rate, traffic bytes, per-hour request/error counts,
status-code distribution, top paths and top source IPs, as text or JSON.

LogLens can also compare two access-log snapshots to identify request paths
whose HTTP 5xx rate increased after a deployment.

## Requirements

- MoonBit toolchain (`moon version` to verify)
- Install: `curl -fsSL https://cli.moonbitlang.com/install/unix.sh | bash`
  (Linux/macOS) or see https://www.moonbitlang.com/download

## Usage

```bash
moon run cmd/main --target native -- examples/access.log
moon run cmd/main --target native -- --json examples/access.log
moon run cmd/main --target native -- --top 5 examples/access.log
```

Options:

- `--json` output JSON instead of the text report
- `--top N` rows shown in top paths / top source IPs (default 10)

## Compare two deployments

Choose two comparable log windows, such as the 15 minutes before and after a
release, then run:

```bash
moon run cmd/main --target native -- --compare examples/before.log examples/after.log
moon run cmd/main --target native -- --json --compare examples/before.log examples/after.log
```

In the sample, `/api/orders` goes from 0/2 to 1/2 HTTP 5xx responses, an
increase of 50 percentage points (5000 basis points). `/health` goes from
1/2 to 2/4, so its error rate stays at 50% as traffic doubles.

The comparison groups requests by path with the query string stripped, so
`/api/orders?id=1` and `/api/orders?id=2` count as the same endpoint. It
counts HTTP statuses 500–599 as server errors. Malformed (unparseable,
non-blank) lines are excluded from the rates but reported per side:
`malformed lines: before=N after=M` in text output, and
a trailing `{"summary":true,"before_malformed":N,"after_malformed":M}`
element in JSON output, whose per-path rows form the rest of the top-level
array. Rows with traffic in
both files are ranked by the change in error rate, largest first. Paths present
in only one file appear after comparable rows and have no rate change (`null`
in JSON). Rates are truncated to whole basis points before subtraction.
`--top N` caps comparison rows and `--top 0` shows all paths.

## Input format

Common Log Format, one request per line:

```
192.168.1.10 - - [07/Dec/2026:10:00:01 +0800] "GET /index.html HTTP/1.1" 200 2326
```

Combined-format trailing fields (referer, user agent) are tolerated, as
are IPv6 hosts and paths containing unescaped spaces. Status codes
outside 100-599 make the line malformed. The hourly section counts
requests and 4xx+ errors per hour of day taken from the `[date]` field
as written (no timezone conversion); lines whose timestamp is missing
or invalid still count everywhere else but are excluded from the hourly
counts. In JSON this is the `hourly` array of
`{"hour":H,"requests":N,"errors":M}` objects.
A `-` byte count is treated as 0. Byte counts and total traffic use 64-bit
integers, so totals above 2 GiB are reported correctly; a byte count that
would overflow 64 bits makes the line malformed. Blank lines are skipped;
malformed lines are counted and excluded from other statistics. See
`examples/access.log`.

## Scope and limits

loglens is meant for offline log snapshots (for example, the minutes before
and after a deployment). Each file is read fully into memory and rankings
are sorted in memory, so very large files or huge numbers of distinct
paths/IPs will use proportionally more memory and time. It is not a
streaming or real-time log processor.

CLI errors (unreadable file, invalid arguments) are written to stderr and
exit with a non-zero status, so `--json` output on stdout stays clean and
scripts can detect failure.

## Development

```bash
moon check --target native
moon test --target native
```

CI (`.github/workflows/ci.yml`) runs the unit tests plus CLI checks:
sample text/JSON/compare runs, a missing-file run that must exit non-zero
with empty stdout, and a >2 GiB traffic fixture.

Layout: `parser.mbt` (line parsing), `stats.mbt` (aggregation),
`compare.mbt` (deployment comparison),
`report.mbt` / `json_report.mbt` (output), `cmd/main/` (CLI entry).

## License

MIT
