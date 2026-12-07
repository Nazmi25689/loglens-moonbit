///|
test "text report contains key sections" {
  let report = text_report(analyze(SAMPLE, 10))
  inspect(report.contains("requests:      4"), content="true")
  inspect(report.contains("status distribution:"), content="true")
  inspect(report.contains("/index.html"), content="true")
}

///|
test "json report contains totals and rows" {
  let report = json_report(analyze(SAMPLE, 10))
  inspect(report.contains("\"total\":4"), content="true")
  inspect(report.contains("\"key\":\"200\",\"count\":3"), content="true")
  inspect(report.contains("\"total_bytes\":2500"), content="true")
}
