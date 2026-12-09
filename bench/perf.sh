#!/usr/bin/env bash
#
# Reproducible throughput and peak-RSS benchmark for loglens (--release --target native).
#
# Defaults:
#   LINES=10000000        (~1.0 GiB CLF stream for `analyze --json`)
#   QUERY_LINES=1000000   (~100 MiB CLF log for bounded `query` vs `--max-index-bytes 0` scan)

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

LINES="${LINES:-10000000}"
QUERY_LINES="${QUERY_LINES:-1000000}"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "Building release native binary..."
moon build --release --target native >/dev/null
BIN="$(find _build/native/release -type f -name 'main.exe' -path '*cmd/main*' | head -n 1)"
if [ -z "$BIN" ] || [ ! -x "$BIN" ]; then
  echo "error: release binary not found under _build/native/release" >&2
  exit 1
fi
echo "Binary: $BIN"

SEED100="${TMP_DIR}/seed100.log"
SEED10K="${TMP_DIR}/seed10k.log"
ANALYZE_LOG="${TMP_DIR}/access_analyze.log"
QUERY_LOG="${TMP_DIR}/access_query.log"

awk 'BEGIN {
  statuses[0] = 200; statuses[1] = 200; statuses[2] = 200; statuses[3] = 200; statuses[4] = 200;
  statuses[5] = 304; statuses[6] = 404; statuses[7] = 500; statuses[8] = 200; statuses[9] = 502;
  paths[0] = "/index.html"; paths[1] = "/api/orders"; paths[2] = "/static/app.css";
  paths[3] = "/api/users"; paths[4] = "/docs/guide"; paths[5] = "/assets/logo.png";
  paths[6] = "/missing"; paths[7] = "/api/checkout"; paths[8] = "/static/app.js";
  paths[9] = "/api/orders";
  methods[0] = "GET"; methods[1] = "POST"; methods[2] = "GET"; methods[3] = "GET"; methods[4] = "GET";
  methods[5] = "GET"; methods[6] = "GET"; methods[7] = "POST"; methods[8] = "GET"; methods[9] = "POST";
  for (i = 0; i < 100; i++) {
    ip_last = (i % 50) + 1;
    hr = sprintf("%02d", i % 24);
    st = statuses[i % 10];
    pa = paths[i % 10];
    me = methods[i % 10];
    sz = 512 + ((i * 73) % 4096);
    printf "192.0.2.%d - - [07/Dec/2026:%s:15:30 +0800] \"%s %s HTTP/1.1\" %d %d \"https://example.com/\" \"Mozilla/5.0\"\n", ip_last, hr, me, pa, st, sz;
  }
}' >"$SEED100"

# Build a 10,000-line chunk so writing 10M lines takes ~1-2 seconds.
: >"$SEED10K"
for _ in $(seq 1 100); do
  cat "$SEED100" >>"$SEED10K"
done

write_lines() {
  local target="$1"
  local count="$2"
  local full_chunks=$((count / 10000))
  local rem=$((count % 10000))
  : >"$target"
  for _ in $(seq 1 "$full_chunks"); do
    cat "$SEED10K" >>"$target"
  done
  if [ "$rem" -gt 0 ]; then
    local q=$((rem / 100))
    local r=$((rem % 100))
    for _ in $(seq 1 "$q"); do
      cat "$SEED100" >>"$target"
    done
    if [ "$r" -gt 0 ]; then
      head -n "$r" "$SEED100" >>"$target"
    fi
  fi
}

echo "Generating ${LINES} CLF lines for streaming analyze benchmark..."
write_lines "$ANALYZE_LOG" "$LINES"
echo "Generating ${QUERY_LINES} CLF lines for query benchmark..."
write_lines "$QUERY_LOG" "$QUERY_LINES"

ANALYZE_BYTES="$(wc -c <"$ANALYZE_LOG")"
QUERY_BYTES="$(wc -c <"$QUERY_LOG")"
ANALYZE_MB="$(awk -v b="$ANALYZE_BYTES" 'BEGIN { printf "%.1f", b / 1048576.0 }')"
QUERY_MB="$(awk -v b="$QUERY_BYTES" 'BEGIN { printf "%.1f", b / 1048576.0 }')"

TIME_BIN="$(command -v /usr/bin/time || true)"

run_timed() {
  local out_file="$1"
  local time_file="$2"
  shift 2
  local start_ns end_ns
  start_ns="$(date +%s%N)"
  if [ -n "$TIME_BIN" ]; then
    "$TIME_BIN" -v "$@" >"$out_file" 2>"$time_file"
  else
    "$@" >"$out_file" 2>"$time_file"
  fi
  end_ns="$(date +%s%N)"
  LAST_SEC="$(awk -v s="$start_ns" -v e="$end_ns" 'BEGIN { d=(e-s)/1000000000.0; if (d < 0.001) d=0.001; printf "%.2f", d }')"
  local rss_kb
  rss_kb="$(awk -F: '/Maximum resident set size/ { gsub(/[^0-9]/, "", $2); print $2; exit }' "$time_file")"
  LAST_RSS_MIB="$(awk -v kb="${rss_kb:-0}" 'BEGIN { printf "%.1f", kb / 1024.0 }')"
}

# 1. Streaming analyze --json
run_timed "$TMP_DIR/analyze.json" "$TMP_DIR/analyze.time" \
  "$BIN" --json "$ANALYZE_LOG"
jq -e ".total == ${LINES}" "$TMP_DIR/analyze.json" >/dev/null
ANALYZE_SEC="$LAST_SEC"
ANALYZE_RSS_MIB="$LAST_RSS_MIB"
ANALYZE_MBS="$(awk -v b="$ANALYZE_BYTES" -v s="$ANALYZE_SEC" 'BEGIN { printf "%.1f", (b / 1048576.0) / s }')"
ANALYZE_LPS="$(awk -v n="$LINES" -v s="$ANALYZE_SEC" 'BEGIN { printf "%.0f", n / s }')"

# 2. Query DSL with default 64 MiB index budget (auto-degrades on large inputs)
Q_EXPR='status >= 500 | group by path | top 10 by requests'
run_timed "$TMP_DIR/query_64m.json" "$TMP_DIR/query_64m.time" \
  "$BIN" query "$Q_EXPR" --json "$QUERY_LOG"
jq -e '.matched > 0' "$TMP_DIR/query_64m.json" >/dev/null
Q64_SEC="$LAST_SEC"
Q64_RSS_MIB="$LAST_RSS_MIB"
Q64_MBS="$(awk -v b="$QUERY_BYTES" -v s="$Q64_SEC" 'BEGIN { printf "%.1f", (b / 1048576.0) / s }')"

# 3. Query DSL with --max-index-bytes 0 (forced full scan, verified identical output)
run_timed "$TMP_DIR/query_scan.json" "$TMP_DIR/query_scan.time" \
  "$BIN" query "$Q_EXPR" --max-index-bytes 0 --json "$QUERY_LOG"
diff -u "$TMP_DIR/query_64m.json" "$TMP_DIR/query_scan.json"
Q0_SEC="$LAST_SEC"
Q0_RSS_MIB="$LAST_RSS_MIB"
Q0_MBS="$(awk -v b="$QUERY_BYTES" -v s="$Q0_SEC" 'BEGIN { printf "%.1f", (b / 1048576.0) / s }')"

echo
echo "| Workload | Lines | Size (MiB) | Wall Time (s) | Throughput (MiB/s) | Rate (lines/s) | Peak RSS (MiB) |"
echo "| --- | --- | --- | --- | --- | --- | --- |"
echo "| Streaming analyze (\`--json\`) | ${LINES} | ${ANALYZE_MB} | ${ANALYZE_SEC} | ${ANALYZE_MBS} | ${ANALYZE_LPS} | ${ANALYZE_RSS_MIB} |"
echo "| Query DSL (\`--max-index-bytes 64MiB\`) | ${QUERY_LINES} | ${QUERY_MB} | ${Q64_SEC} | ${Q64_MBS} | - | ${Q64_RSS_MIB} |"
echo "| Query DSL (\`--max-index-bytes 0\`, scan) | ${QUERY_LINES} | ${QUERY_MB} | ${Q0_SEC} | ${Q0_MBS} | - | ${Q0_RSS_MIB} |"

if [ "${GITHUB_ACTIONS:-}" = "true" ]; then
  echo "::notice title=Performance Benchmark::analyze_lines=${LINES} analyze_mb=${ANALYZE_MB} analyze_sec=${ANALYZE_SEC} analyze_mbs=${ANALYZE_MBS} analyze_lps=${ANALYZE_LPS} analyze_rss_mib=${ANALYZE_RSS_MIB} | query_lines=${QUERY_LINES} query_mb=${QUERY_MB} query_64m_sec=${Q64_SEC} query_64m_mbs=${Q64_MBS} query_64m_rss_mib=${Q64_RSS_MIB} query_scan_sec=${Q0_SEC} query_scan_mbs=${Q0_MBS} query_scan_rss_mib=${Q0_RSS_MIB}"
fi
