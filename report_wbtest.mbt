///|
test "percent stays correct at the 2.1M-request boundary" {
  inspect(percent(1, 3), content="33.3%")
  inspect(percent(0, 0), content="0.0%")
  // 2,147,484 * 1000 overflows Int32; the Int64 form must still say 100%.
  inspect(percent(2_147_484, 2_147_484), content="100.0%")
  inspect(percent(2_200_000, 2_200_000), content="100.0%")
  inspect(percent(1, 4), content="25.0%")
}

///|
test "text report contains every section" {
  let report = text_report(analyze(SAMPLE, 10))
  inspect(report.contains("loglens report"), content="true")
  inspect(report.contains("malformed:       1"), content="true")
  inspect(report.contains("not found (404): 1"), content="true")
  inspect(report.contains("static requests: 0"), content="true")
  inspect(report.contains("1 (25.0%)"), content="true")
  inspect(report.contains("hourly (hour requests errors):"), content="true")
  inspect(report.contains("10:00  4  1"), content="true")
  inspect(report.contains("status distribution:"), content="true")
  inspect(report.contains("/index.html"), content="true")
  inspect(report.contains("missing-quote"), content="true")
  // No trailing newline: the report is meant to be embedded as-is.
  inspect(report.has_suffix("\n"), content="false")
}

///|
test "json report carries the stable keys" {
  let report = json_report(analyze(SAMPLE, 10))
  inspect(report.contains("\"total\":4"), content="true")
  inspect(report.contains("\"malformed\":1"), content="true")
  inspect(report.contains("\"not_found\":1"), content="true")
  inspect(report.contains("\"static_requests\":0"), content="true")
  inspect(report.contains("\"total_bytes\":2500"), content="true")
  inspect(report.contains("\"avg_bytes_per_request\":625"), content="true")
  inspect(report.contains("\"key\":\"200\",\"count\":3"), content="true")
  inspect(
    report.contains(
      "\"malformed_reasons\":[{\"key\":\"missing-quote\",\"count\":1}]",
    ),
    content="true",
  )
}

///|
test "control characters in a request path stay escaped" {
  // A request line may carry any byte; 0x01 used to be emitted raw, which
  // made the whole --json document invalid for jq.
  let log = "10.0.0.1 - - [07/Dec/2026:10:00:00 +0800] \"GET /a\u{1}b HTTP/1.1\" 200 10"
  let report = json_report(analyze(log, 0))
  inspect(report.contains("\\u0001"), content="true")
}

///|
test "json report escapes quotes and backslashes in paths" {
  let log = "10.0.0.1 - - [07/Dec/2026:10:00:00 +0800] \"GET /a\\b HTTP/1.1\" 200 10"
  let report = json_report(analyze(log, 0))
  inspect(report.contains("/a\\\\b"), content="true")
}
