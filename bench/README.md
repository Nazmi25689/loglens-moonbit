# LogLens Conformance Benchmarks (`bench/`)

This directory holds the 20-sample external conformance corpus and reference
outputs used to verify `loglens --conformance` against `goaccess`.

## Pinned Reference Implementation

- **Tool**: `goaccess`
- **Pinned version**: `1.9.x` (Ubuntu 24.04 package `1.9.1`; see `docs/conformance.md`)
- **Log format**: `COMBINED` (`--log-format=COMBINED --date-format=%d/%b/%Y --time-format=%H:%M:%S`)

## Directory Layout

- `bench/corpus/*.log` — 20 realistic CLF/Combined access logs covering redirects,
  404s, 5xx bursts, static assets, query strings, `-`/`0` bytes, 24-hour buckets,
  IPv4/IPv6 hosts, malformed lines, blank lines, HTTP methods/protocols, large
  Int64 byte totals, tie-breaking, authenticated users, and a 200-line burst.
- `bench/golden/*.txt` — canonical `loglens --conformance` reference output for
  each corpus file.
- `bench/jq/conformance.jq` — transforms `goaccess --output=json` into the
  comparable canonical view.
- `bench/verify_goaccess.sh` — runs both golden conformance diffs and `goaccess`
  differential checks (automatically when `goaccess` is installed).

## Reproducing Locally or in CI

```bash
# 1. Verify all 20 corpus files against bench/golden/*.txt
bash bench/verify_goaccess.sh

# 2. Differential check against goaccess (Linux/macOS with goaccess + jq installed)
sudo apt-get install -y goaccess jq
bash bench/verify_goaccess.sh
```

Any deliberate divergence between `loglens` and `goaccess` (such as `D1`
`unique_visitors`, `D2` `static_requests`, and `D11` per-hour `errors4xx+`) is
documented in [`docs/conformance.md`](../docs/conformance.md).
