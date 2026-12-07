# loglens-moonbit

A Common Log Format analyzer written in [MoonBit](https://www.moonbitlang.com/).
It reads a web server access log and reports request totals, malformed lines,
unique IPs/paths, error rate, traffic bytes, status-code distribution,
top paths and top source IPs, as text or JSON.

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

## Input format

Common Log Format, one request per line:

```
192.168.1.10 - - [07/Dec/2026:10:00:01 +0800] "GET /index.html HTTP/1.1" 200 2326
```

Combined-format trailing fields (referer, user agent) are tolerated.
A `-` byte count is treated as 0. Blank lines are skipped; malformed lines
are counted and excluded from other statistics. See `examples/access.log`.

## Development

```bash
moon check --target native
moon test --target native
```

Layout: `parser.mbt` (line parsing), `stats.mbt` (aggregation),
`report.mbt` / `json_report.mbt` (output), `cmd/main/` (CLI entry).

## License

MIT
