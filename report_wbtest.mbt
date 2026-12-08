///|
test "text report contains key sections" {
  let report = text_report(analyze(SAMPLE, 10))
  inspect(report.contains("requests:      4"), content="true")
  inspect(report.contains("status distribution:"), content="true")
  inspect(report.contains("hourly (hour requests errors):"), content="true")
  inspect(report.contains("10:00  4  1"), content="true")
  inspect(report.contains("/index.html"), content="true")
}

///|
test "json report contains totals and rows" {
  let report = json_report(analyze(SAMPLE, 10))
  inspect(report.contains("\"total\":4"), content="true")
  inspect(report.contains("\"key\":\"200\",\"count\":3"), content="true")
  inspect(report.contains("\"total_bytes\":2500"), content="true")
}

///|
test "json report exact output" {
  inspect(
    json_report(analyze(SAMPLE, 10)),
    content="{\"total\":4,\"malformed\":1,\"unique_ips\":2,\"unique_paths\":3,\"error_count\":1,\"total_bytes\":2500,\"avg_bytes_per_request\":625,\"hourly\":[{\"hour\":10,\"requests\":4,\"errors\":1}],\"status_counts\":[{\"key\":\"200\",\"count\":3},{\"key\":\"404\",\"count\":1}],\"top_paths\":[{\"key\":\"/index.html\",\"count\":2},{\"key\":\"/about\",\"count\":1},{\"key\":\"/missing\",\"count\":1}],\"top_ips\":[{\"key\":\"10.0.0.1\",\"count\":2},{\"key\":\"192.168.1.10\",\"count\":2}]}",
  )
}
