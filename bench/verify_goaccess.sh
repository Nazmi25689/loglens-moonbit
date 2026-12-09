#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

# Always verify all 20 corpus files against committed golden conformance outputs.
COUNT=0
for corpus in bench/corpus/*.log; do
  name="$(basename "$corpus" .log)"
  golden="bench/golden/${name}.txt"
  ours="${TMP_DIR}/${name}.ours.txt"

  moon run cmd/main --target native -- --conformance "$corpus" > "$ours"
  diff -u "$golden" "$ours"
  COUNT=$((COUNT + 1))

  if command -v goaccess >/dev/null 2>&1; then
    ga_json="${TMP_DIR}/${name}.goaccess.json"
    ga_txt="${TMP_DIR}/${name}.goaccess.txt"
    ours_shared="${TMP_DIR}/${name}.ours.shared.txt"
    ga_shared="${TMP_DIR}/${name}.ga.shared.txt"

    goaccess "$corpus" \
      --log-format=COMBINED \
      --date-format='%d/%b/%Y' \
      --time-format='%H:%M:%S' \
      --output="$ga_json"

    jq -r -f bench/jq/conformance.jq "$ga_json" > "$ga_txt"

    # Compare shared metrics directly; exclude documented divergences D1
    # (unique_visitors), D2 (static_requests), and D11 (per-hour errors4xx+
    # column omitted by goaccess visit_time).
    awk '
      $1 == "unique_visitors" || $1 == "static_requests" { next }
      $1 == "hour" { print $1, $2, $3; next }
      { print }
    ' "$ours" > "$ours_shared"

    awk '
      $1 == "unique_visitors" || $1 == "static_requests" { next }
      $1 == "hour" { print $1, $2, $3; next }
      { print }
    ' "$ga_txt" > "$ga_shared"

    diff -u "$ga_shared" "$ours_shared"
  fi
done

echo "Verified ${COUNT} conformance benchmark samples cleanly."
