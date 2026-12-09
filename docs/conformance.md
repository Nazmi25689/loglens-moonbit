# Conformance with goaccess

loglens is not a goaccess clone, but it claims the same numbers for the
metrics below. This document is the contract: what we compare, how, and where
we deliberately differ. Every divergence is a decision, not an accident.

Reference implementation: goaccess `1.9.x` (pin the exact version in
`bench/README.md` once the harness is wired up; do not compare against `master`).

## The conformance view

`loglens --conformance access.log` prints one metric per line so two
implementations can be diffed directly:

```
total <n>
malformed <n>
bytes <n>
unique_visitors <n>
requested_files <n>
not_found <n>
static_requests <n>
status <code> <hits>
requested <path> <hits>
host <ip> <hits>
hour <hour> <requests> <errors4xx+>
```

Rules: scalars first in fixed order; panel sections sorted by key ascending;
no trailing newline. Panels are never truncated, so `--conformance` always
analyzes with `top_n = 0`.

## Field mapping

| conformance view | goaccess JSON | Our definition |
| --- | --- | --- |
| `total` | `general.valid_requests` | lines that parsed |
| `malformed` | `general.failed_requests` | non-blank lines that did not parse |
| `bytes` | `general.bandwidth` | sum of the CLF byte field, `-` counted as 0 |
| `unique_visitors` | `general.unique_visitors` | distinct client address (see D1) |
| `requested_files` | `panels.requests` ∪ `panels.static_requests` ∪ `panels.not_found`, distinct paths | distinct request paths, query string kept |
| `not_found` | `panels.not_found` | responses with status 404 |
| `static_requests` | `general.static_requests` | path extension in `is_static_path` (see D2) |
| `status` | `panels.status_codes` | hits per status code |
| `requested` | the same three panels, grouped by path and summed | hits per raw path |
| `host` | `panels.hosts` | hits per client address |
| `hour` | `panels.visit_time` | requests and 4xx+ per hour, taken from `[date]` as written |

Two mapping details are easy to get wrong, and both were caught by running the
differential rather than by reading the goaccess docs:

1. `general.requested_files` **does not exist** in goaccess 1.9 JSON, so the
   count is derived from the panels instead of read from `general`.
2. goaccess splits one logical request table into three panels: `requests`
   (dynamic pages), `static_requests` (assets) and `not_found` (404s). Reading
   only `requests` silently drops every asset, so the union is what both the
   `requested` panel and `requested_files` are built from.

`bench/jq/conformance.jq` implements exactly this; its header comment states the
same reasoning next to the code.

## Known divergences

| id | Divergence | Why | Status |
| --- | --- | --- | --- |
| D1 | goaccess counts a unique visitor as (IP, date, user agent); loglens counts distinct IPs. | The CLF-only path has no user agent, and the CLI takes one file at a time. | Open; revisit when `--combined` parsing lands |
| D2 | `static_requests` uses a 30-extension subset, not goaccess's full MIME table. | Keeping the table small makes the classification auditable. | Open; extend per real-world demand |
| D3 | No timezone conversion: hourly buckets use the `[date]` field as written. | An access log's zone is the operator's choice; silently converting invents data. | By design |
| D4 | `hours` excludes lines with a missing or invalid timestamp instead of bucketing them. | Reported by `malformed` only when the whole line fails; otherwise the line still counts in every other metric. | By design |
| D5 | `bytes` excludes headers; goaccess reports the CLF byte field too, so this should agree — listed here until the harness proves it on 20 samples. | Unverified. | Open |
| D6 | goaccess classifies a request as `not_found` by status 404 only; we match it, but do not yet build the distinct-404 panel. | Not implemented. | Open |
| D7 | The JSON-lines dialect has no goaccess equivalent unless the user writes a `--log-format` spec per layout. | goaccess needs a field spec per layout; we ship the union of the two common nginx JSON layouts instead. | By design |
| D12 | The goaccess differential (`bench/verify_goaccess.sh` with goaccess installed) is advisory, not a gate. | The 20-sample corpus deliberately contains edge cases: malformed mixes, whitespace-only lines, IPv6 hosts, `-`/`0` byte counts and >2 GiB totals. goaccess accepts a different subset of them, so the diff has to be triaged sample by sample. Triaged items get their own D-entry and then move into the blocking comparison. The blocking gate today is the 20-sample golden diff, which needs no third-party tool. | Open |
| D8 | The `nginx-error` dialect folds multiline continuation lines onto the preceding `YYYY/MM/DD HH:MM:SS` record, maps `[level]` to synthetic HTTP statuses (`debug`/`info`/`notice` -> 200, `warn` -> 400, `error` -> 500, `crit`/`alert`/`emerg` -> 503), sets `bytes` to `0`, and defaults missing `client`/`request` paths to `"-"`. | goaccess parses single-line access logs only and has no multiline error-log state machine; mapping severities onto `LogEntry` lets `--json`, `--conformance`, and streaming `Aggregator` treat error logs uniformly without changing `Stats`. | By design |
| D9 | Gzip inputs are detected transparently by RFC 1952 magic bytes (`0x1f 0x8b`), supporting single- and multi-member streams with CRC-32 and ISIZE verification. All metrics (`total`, `bytes`, `malformed`, etc.) are computed over the decompressed log stream (matching `gzip -dc file.gz \| goaccess -`), not compressed file size (for example, `examples/access.log` compresses from 933 B to 338 B at `gzip -6`, ~2.8x on a tiny sample and typically 5x–15x on real multi-MB logs, while `bytes` measures HTTP payload bytes and stays invariant to compression). Corrupt gzip files fail fast at the CLI boundary with non-zero exit and empty stdout; non-UTF-8 bytes in decompressed payloads decode lossily (`U+FFFD`). | goaccess does not inflate `.gz` files natively and relies on shell pipelines (`zcat` / `gzip -dc`); transparent pure-MoonBit inflation keeps single-file and `--compare` workflows identical across plain and `.gz` logs without spawning external processes or touching `Stats`. | By design |
| D10 | `caddy` (`request.client_ip`/`remote_ip`, `status`, `size`, numeric epoch or ISO `ts`) and `traefik` (`ClientHost`/`ClientAddr`, `DownstreamStatus`, `DownstreamContentSize`, `RequestPath`, `StartLocal`/`StartUTC`) JSON-lines dialects strip `:port` suffixes (including `[ipv6]:port`) to normalize client IPs and extract UTC hours when Caddy logs use numeric Unix epoch `ts` (while Traefik prefers `StartLocal` as written per D3). | goaccess requires custom format specs for nested Caddy JSON and CamelCase Traefik JSON; shipping built-in schema matchers lets `--format auto` identify all five dialects from the first non-blank line without user flags. | By design |
| D11 | `hour` lines emit `hour <h> <requests> <errors4xx+>` with an integer hour `0`–`23`, whereas `goaccess --output=json` `visit_time` omits per-hour 4xx+ counts. | Tracking per-hour error spikes is central to `loglens` deployment triage; `bench/verify_goaccess.sh` strips the fourth column on `hour` rows when diffing against `goaccess` while preserving the full four-column golden contract in `bench/golden/*.txt`. | By design |

## Capturing a golden

```bash
# ours
moon run cmd/main --target native -- --conformance bench/corpus/access.log \
  > bench/golden/access.txt

# theirs (write the jq mapping once the shape is verified against the pinned
# version; the mapping itself lives in bench/jq/conformance.jq)
goaccess bench/corpus/access.log --log-format=COMBINED --output=json \
  > bench/golden/access.json
jq -r -f bench/jq/conformance.jq bench/golden/access.json > /tmp/theirs.txt
diff bench/golden/access.txt /tmp/theirs.txt
```

A diff is a bug report, not a failing build: either our number is wrong, or the
difference belongs in the table above. Both outcomes end with a commit that
explains which.
