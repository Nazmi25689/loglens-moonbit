#!/usr/bin/env bash
#
# Two jobs:
#   1. lock our own numbers: every corpus file against bench/golden/*.txt
#   2. differential against goaccess, when it is installed
#
# Every sample is visited even after a failure, and the exit code is summarised
# at the end: a differential that stops at the first disagreement hides the
# other nineteen, which is exactly the information needed to fix the mapping.
#
# MODE=scalars|panels|all limits the differential to one half of the view, so a
# red CI step names which half disagrees.

set -uo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

MODE="${MODE:-all}"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

FAILURES=0
FAILED_NAMES=""
DIFF_CHECKED=0
DIFF_SKIPPED=0

record_failure() {
  FAILURES=$((FAILURES + 1))
  FAILED_NAMES="$FAILED_NAMES ${1}"
  echo "FAIL: ${1}"
}

skip_reason_for_goaccess() {
  case "${1}:${MODE}" in
    11_malformed_mix:*)
      echo "D13 (strict HTTP status 100-599 and numeric bytes)"
      return 0
      ;;
    12_blank_lines:scalars|12_blank_lines:all)
      echo "D14 (whitespace-only lines treated as Blank, not failed_requests)"
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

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

SAMPLES=0
for corpus in bench/corpus/*.log; do
  name="$(basename "$corpus" .log)"
  golden="bench/golden/${name}.txt"
  ours="${TMP_DIR}/${name}.ours.txt"
  SAMPLES=$((SAMPLES + 1))

  if ! moon run cmd/main --target native -- --conformance "$corpus" >"$ours" 2>"${TMP_DIR}/${name}.err"; then
    record_failure "${name}: loglens exited non-zero"
    sed -n '1,5p' "${TMP_DIR}/${name}.err"
    continue
  fi

  if ! diff -u "$golden" "$ours"; then
    record_failure "${name}: golden view differs"
  fi

  if ! command -v goaccess >/dev/null 2>&1; then
    continue
  fi

  ga_json="${TMP_DIR}/${name}.goaccess.json"
  ga_txt="${TMP_DIR}/${name}.goaccess.txt"

  if ! goaccess "$corpus" \
    --log-format="$(detect_format "$corpus")" \
    --date-format='%d/%b/%Y' \
    --time-format='%H:%M:%S' \
    --output="$ga_json" >/dev/null 2>&1; then
    record_failure "${name}: goaccess exited non-zero"
    continue
  fi

  if ! jq -r -f bench/jq/conformance.jq "$ga_json" >"$ga_txt"; then
    record_failure "${name}: jq mapping failed"
    continue
  fi

  normalize "$ours" | select_section >"${TMP_DIR}/${name}.ours.sec"
  normalize "$ga_txt" | select_section >"${TMP_DIR}/${name}.ga.sec"

  if reason="$(skip_reason_for_goaccess "$name")"; then
    DIFF_SKIPPED=$((DIFF_SKIPPED + 1))
    echo "SKIP: ${name}: documented divergence ${reason}"
    continue
  fi

  DIFF_CHECKED=$((DIFF_CHECKED + 1))
  if ! diff -u "${TMP_DIR}/${name}.ga.sec" "${TMP_DIR}/${name}.ours.sec"; then
    record_failure "${name}: differential (${MODE})"
  fi
done

echo
if [ "$FAILURES" -ne 0 ]; then
  echo "${FAILURES} check(s) failed across:${FAILED_NAMES}"
  echo "(samples visited: ${SAMPLES}, mode: ${MODE})"
  if [ "${GITHUB_ACTIONS:-}" = "true" ]; then
    echo "::notice title=GoAccess differential (${MODE})::${FAILURES} failed:${FAILED_NAMES}"
  fi
  exit 1
fi
if command -v goaccess >/dev/null 2>&1; then
  echo "Verified ${SAMPLES} golden samples; goaccess differential clean (${DIFF_CHECKED} checked, ${DIFF_SKIPPED} documented divergences skipped, mode: ${MODE})."
else
  echo "Verified ${SAMPLES} golden samples cleanly (mode: ${MODE})."
fi
