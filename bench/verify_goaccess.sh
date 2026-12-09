#!/usr/bin/env bash
set -euo pipefail

# Two jobs:
#   1. lock our own numbers: 20 corpus files against bench/golden/*.txt
#   2. differential against goaccess, when it is installed
#
# The differential excludes the documented divergences (D1 unique_visitors,
# D2 static_requests, D11 per-hour errors) and can be limited to one section by
# MODE=scalars|panels, so a red CI step names which half disagrees.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

MODE="${MODE:-all}"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

# goaccess needs to be told whether the sample carries referer/user-agent
# fields: COMBINED on a plain CLF line makes every line a parse failure.
detect_format() {
  if head -n 1 "$1" | grep -Eq '"[^"]*"[[:space:]]*"[^"]*"[[:space:]]*$'; then
    echo "COMBINED"
  else
    echo "COMMON"
  fi
}

normalize() {
  # Drop the documented divergences, and for the hour panel keep only the
  # columns both tools report (hour, requests).
  awk '
    $1 == "unique_visitors" || $1 == "static_requests" { next }
    $1 == "hour" { print $1, $2, $3; next }
    { print }
  ' "$1"
}

select_section() {
  case "$MODE" in
    scalars)
      awk '$1 != "status" && $1 != "requested" && $1 != "host" && $1 != "hour"'
      ;;
    panels)
      awk '$1 == "status" || $1 == "requested" || $1 == "host" || $1 == "hour"'
      ;;
    *)
      cat
      ;;
  esac
}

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

    goaccess "$corpus" \
      --log-format="$(detect_format "$corpus")" \
      --date-format='%d/%b/%Y' \
      --time-format='%H:%M:%S' \
      --output="$ga_json" >/dev/null 2>&1

    jq -r -f bench/jq/conformance.jq "$ga_json" > "$ga_txt"

    normalize "$ours" | select_section > "${TMP_DIR}/ours.sec"
    normalize "$ga_txt" | select_section > "${TMP_DIR}/ga.sec"

    diff -u "${TMP_DIR}/ga.sec" "${TMP_DIR}/ours.sec"
  fi
done

echo "Verified ${COUNT} conformance benchmark samples (mode: ${MODE})."
