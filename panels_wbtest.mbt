///|
/// Two Combined lines with referer + agent, one with the `-` placeholder, one
/// plain CLF line without the trailing fields.
const PANELS_LOG : String =
  #|10.0.0.1 - - [07/Dec/2026:10:00:00 +0800] "GET /a HTTP/1.1" 200 10 "https://ex.com/p" "curl/8.0"
  #|10.0.0.1 - - [07/Dec/2026:10:00:01 +0800] "GET /a HTTP/1.1" 200 10 "https://ex.com/p" "curl/8.0"
  #|10.0.0.2 - - [07/Dec/2026:10:00:02 +0800] "POST /b HTTP/1.1" 500 10 "-" "Mozilla/5.0"
  #|10.0.0.3 - - [07/Dec/2026:10:00:03 +0800] "POST /b HTTP/1.1" 200 10

///|
test "combined trailing fields become referer and agent" {
  match
    parse_line(
      "10.0.0.1 - - [07/Dec/2026:10:00:00 +0800] \"GET /a HTTP/1.1\" 200 10 \"https://ex.com/p\" \"curl/8.0\"",
    ) {
    Some(entry) => {
      assert_eq(entry.referrer, Some("https://ex.com/p"))
      assert_eq(entry.agent, Some("curl/8.0"))
    }
    None => fail("expected a parsed entry")
  }
  // A dash is the "not recorded" placeholder, not a value.
  match
    parse_line(
      "10.0.0.2 - - [07/Dec/2026:10:00:02 +0800] \"POST /b HTTP/1.1\" 500 10 \"-\" \"Mozilla/5.0\"",
    ) {
    Some(entry) => {
      assert_eq(entry.referrer, None)
      assert_eq(entry.agent, Some("Mozilla/5.0"))
    }
    None => fail("expected a parsed entry")
  }
  // Plain CLF has no trailing fields at all.
  match
    parse_line(
      "10.0.0.3 - - [07/Dec/2026:10:00:03 +0800] \"POST /b HTTP/1.1\" 200 10",
    ) {
    Some(entry) => {
      assert_eq(entry.referrer, None)
      assert_eq(entry.agent, None)
    }
    None => fail("expected a parsed entry")
  }
}

///|
test "method, referer and agent panels aggregate independently" {
  let stats = analyze_with(PANELS_LOG, Clf, 10)
  assert_eq(stats.total, 4)
  assert_eq(stats.malformed, 0)
  // Ties fall back to key order: GET before POST.
  assert_eq(stats.method_counts, [("GET", 2), ("POST", 2)])
  // The dash-only referer is dropped, so the panel has one row, not two.
  assert_eq(stats.referrer_counts, [("https://ex.com/p", 2)])
  assert_eq(stats.agent_counts, [("curl/8.0", 2), ("Mozilla/5.0", 1)])
}

///|
test "panels honour the top-N limit" {
  let stats = analyze_with(PANELS_LOG, Clf, 1)
  assert_eq(stats.method_counts.length(), 1)
  assert_eq(stats.method_counts[0].0, "GET")
  assert_eq(stats.agent_counts.length(), 1)
  assert_eq(stats.agent_counts[0].0, "curl/8.0")
}

///|
test "streaming aggregation agrees with batched analysis on the panels" {
  let batch = analyze_with(PANELS_LOG, Clf, 10)
  let agg = Aggregator::new(Clf, 10)
  for line in PANELS_LOG.split("\n") {
    agg.ingest_line(line.to_owned())
  }
  let streamed = agg.finish()
  assert_eq(streamed.method_counts, batch.method_counts)
  assert_eq(streamed.referrer_counts, batch.referrer_counts)
  assert_eq(streamed.agent_counts, batch.agent_counts)
}

///|
test "panels reach every output form" {
  let stats = analyze_with(PANELS_LOG, Clf, 10)
  let text = text_report(stats)
  inspect(text.contains("methods:"), content="true")
  inspect(text.contains("top referers:"), content="true")
  inspect(text.contains("top user agents:"), content="true")
  inspect(text.contains("curl/8.0"), content="true")

  let json = json_report(stats)
  inspect(
    json.contains("\"method_counts\":[{\"key\":\"GET\",\"count\":2}"),
    content="true",
  )
  inspect(
    json.contains(
      "\"referrer_counts\":[{\"key\":\"https://ex.com/p\",\"count\":2}]",
    ),
    content="true",
  )
  inspect(
    json.contains("\"agent_counts\":[{\"key\":\"curl/8.0\",\"count\":2}"),
    content="true",
  )

  let page = html_report(stats, "panels.log")
  inspect(page.contains("Methods"), content="true")
  inspect(page.contains("Top Referers"), content="true")
  inspect(page.contains("Top User Agents"), content="true")
  inspect(page.contains("curl/8.0"), content="true")
}

///|
test "a plain CLF report has no empty referer or agent sections" {
  let stats = analyze_with(
    (
      #|10.0.0.1 - - [07/Dec/2026:10:00:00 +0800] "GET /a HTTP/1.1" 200 10
    ),
    Clf,
    10,
  )
  let text = text_report(stats)
  inspect(text.contains("top referers:"), content="false")
  inspect(text.contains("top user agents:"), content="false")
  // The method panel still has data: CLF always carries a method.
  inspect(text.contains("methods:"), content="true")
}
