#!/usr/bin/env bash
#
# 30-second offline demo showcasing loglens core capabilities.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT_DIR"

echo "=== [1/7] Building release native binary ==="
moon build --release --target native >/dev/null
BIN="$(find _build/native/release -type f -name 'main.exe' -path '*cmd/main*' | head -n 1)"
echo "Built: $BIN ($("$BIN" --version))"

echo
echo "=== [2/7] Text report (CLF / Combined) ==="
"$BIN" --top 5 examples/access.log

echo
echo "=== [3/7] Auto-detected dialects & transparent gzip ==="
echo "--- gzip (.gz) vs plain total ---"
"$BIN" --json examples/access.log.gz | head -c 160
echo "..."
echo "--- AWS ALB ---"
"$BIN" --top 3 examples/alb.log
echo "--- nginx-error (multiline) ---"
"$BIN" --format nginx-error --top 3 examples/error.log

echo
echo "=== [4/7] Query DSL (NFA regex + group + top + full-scan fallback check) ==="
"$BIN" query 'status >= 200 and path ~ "/api/*" | group by path | top 5 by requests' examples/access.log

echo
echo "=== [5/7] Deployment 5xx comparison ==="
"$BIN" compare --top 5 examples/before.log examples/after.log

echo
echo "=== [6/7] Box-drawn ANSI TUI & self-contained HTML5+SVG dashboard ==="
"$BIN" --tui examples/access.log
"$BIN" --html --out demo-report.html examples/access.log
ls -lh demo-report.html

echo
echo "=== [7/7] 20-sample golden conformance verification ==="
bash bench/verify_goaccess.sh

echo
echo "Demo complete! Open demo-report.html or run:"
echo "  $BIN serve --port 8080 examples/access.log"
