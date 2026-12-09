///|
test "html_escape neutralises markup and attribute breakouts" {
  inspect(html_escape("a & b"), content="a &amp; b")
  inspect(html_escape("<b>"), content="&lt;b&gt;")
  inspect(html_escape("\"q\""), content="&quot;q&quot;")
  inspect(html_escape("it's"), content="it&#39;s")
  inspect(html_escape("a\u{1}b"), content="ab")
}

///|
test "a hostile request path cannot inject a script" {
  let log = "10.0.0.1 - - [07/Dec/2026:10:00:00 +0800] \"GET /<script>alert(1)</script> HTTP/1.1\" 200 10"
  let page = html_report(analyze(log, 0), "hostile.log")
  inspect(page.contains("<script>"), content="false")
  inspect(page.contains("&lt;script&gt;"), content="true")
}

///|
test "human_bytes keeps one decimal and switches units" {
  inspect(human_bytes(0L), content="0 B")
  inspect(human_bytes(1023L), content="1023 B")
  inspect(human_bytes(1024L), content="1.0 KiB")
  inspect(human_bytes(1536L), content="1.5 KiB")
  inspect(human_bytes(1048576L), content="1.0 MiB")
  inspect(human_bytes(3000000000L), content="2.7 GiB")
}

///|
test "html report carries the dashboard sections and the real numbers" {
  let page = html_report(analyze(SAMPLE, 10), "examples/access.log")
  inspect(page.has_prefix("<!doctype html>"), content="true")
  inspect(page.has_suffix("</html>\n"), content="true")
  // KPI cards read from Stats, not from the text report.
  inspect(page.contains("<div class=\"value\">4</div>"), content="true")
  inspect(page.contains("<div class=\"value\">1</div>"), content="true")
  inspect(
    page.contains("source: <span class=\"key\">examples/access.log</span>"),
    content="true",
  )
  // Hourly chart always renders 24 tick labels, present hours or not.
  let mut ticks = 0
  let mut rest = page
  while rest.find("class=\"tick\"") is Some(i) {
    ticks += 1
    rest = rest[i + 11:].to_owned()
  }
  assert_eq(ticks, 24)
  inspect(page.contains("status codes"), content="true")
  inspect(page.contains("top paths"), content="true")
  inspect(page.contains("malformed by reason"), content="true")
  inspect(page.contains("<td class=\"key\">/index.html</td>"), content="true")
}

///|
test "html report has no external references" {
  let page = html_report(analyze(SAMPLE, 10), "a.log")
  inspect(page.contains("http://"), content="false")
  inspect(page.contains("https://"), content="false")
  inspect(page.contains("<script"), content="false")
  inspect(page.contains("src="), content="false")
}

///|
test "static report follows the OS theme and reflows on narrow screens" {
  let page = html_report(analyze(SAMPLE, 10), "access.log")
  inspect(page.contains("prefers-color-scheme:light"), content="true")
  inspect(page.contains("max-width:720px"), content="true")
}
