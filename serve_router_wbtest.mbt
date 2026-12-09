///|
/// Byte-for-byte copy of `examples/access.log` (CRLF line endings preserved),
/// so the numbers asserted by the CI `--html` / `--tui` steps are also
/// pinned by a target-agnostic unit test.
let example_access_log : String = [
  "192.168.1.10 - - [07/Dec/2026:10:00:01 +0800] \"GET /index.html HTTP/1.1\" 200 2326\r",
  "192.168.1.10 - - [07/Dec/2026:10:00:05 +0800] \"GET /style.css HTTP/1.1\" 200 1843\r",
  "10.0.0.1 - frank [07/Dec/2026:10:01:12 +0800] \"POST /login HTTP/1.1\" 302 512\r",
  "172.16.0.5 - - [07/Dec/2026:10:02:30 +0800] \"GET /index.html HTTP/1.1\" 200 2326\r",
  "192.168.1.10 - - [07/Dec/2026:10:03:44 +0800] \"GET /api/users HTTP/1.1\" 200 4096\r",
  "10.0.0.1 - frank [07/Dec/2026:10:04:02 +0800] \"GET /dashboard HTTP/1.1\" 200 8192\r",
  "203.0.113.7 - - [07/Dec/2026:10:05:19 +0800] \"GET /missing HTTP/1.1\" 404 -\r",
  "203.0.113.7 - - [07/Dec/2026:10:05:20 +0800] \"GET /admin HTTP/1.1\" 403 256\r",
  "172.16.0.5 - - [07/Dec/2026:10:06:41 +0800] \"GET /index.html HTTP/1.1\" 304 0\r",
  "192.168.1.10 - - [07/Dec/2026:10:07:03 +0800] \"GET /api/users HTTP/1.1\" 500 128\r",
  "10.0.0.9 - - [07/Dec/2026:10:08:15 +0800] \"GET /about HTTP/1.1\" 200 1536 \"https://example.com/\" \"Mozilla/5.0\"\r",
  "this line is malformed on purpose\r",
].join("\n")

///|
let example_before_log : String = [
  "192.0.2.10 - - [07/Dec/2026:10:00:01 +0800] \"GET /api/orders HTTP/1.1\" 200 512\r",
  "192.0.2.10 - - [07/Dec/2026:10:00:02 +0800] \"GET /api/orders HTTP/1.1\" 200 512\r",
  "192.0.2.10 - - [07/Dec/2026:10:00:03 +0800] \"GET /health HTTP/1.1\" 503 64\r",
  "192.0.2.10 - - [07/Dec/2026:10:00:04 +0800] \"GET /health HTTP/1.1\" 200 64\r",
].join("\n")

///|
let example_after_log : String = [
  "192.0.2.10 - - [07/Dec/2026:11:00:01 +0800] \"GET /api/orders HTTP/1.1\" 502 64\r",
  "192.0.2.10 - - [07/Dec/2026:11:00:02 +0800] \"GET /api/orders HTTP/1.1\" 200 512\r",
  "192.0.2.10 - - [07/Dec/2026:11:00:03 +0800] \"GET /health HTTP/1.1\" 503 64\r",
  "192.0.2.10 - - [07/Dec/2026:11:00:04 +0800] \"GET /health HTTP/1.1\" 200 64\r",
  "192.0.2.10 - - [07/Dec/2026:11:00:05 +0800] \"GET /health HTTP/1.1\" 503 64\r",
  "192.0.2.10 - - [07/Dec/2026:11:00:06 +0800] \"GET /health HTTP/1.1\" 200 64\r",
].join("\n")

///|
fn example_serve_state() -> ServeState {
  ServeState::new(
    example_access_log,
    None,
    title="LogLens - examples/access.log",
  )
}

///|
test "url_route_path strips query strings and fragments" {
  inspect(url_route_path("/"), content="/")
  inspect(url_route_path("/api/query?q=status"), content="/api/query")
  inspect(url_route_path("/index.html#top"), content="/index.html")
  inspect(url_route_path("/a?b#c"), content="/a")
  inspect(url_route_path(""), content="")
  inspect(url_route_path("?q=1"), content="")
}

///|
test "url_decode_component decodes plus, percent escapes, and multi-byte UTF-8" {
  inspect(url_decode_component("status+%3E%3D+500"), content="status >= 500")
  inspect(
    url_decode_component("path%20~%20%22%2Fapi%2F*%22"),
    content="path ~ \"/api/*\"",
  )
  inspect(url_decode_component("%E4%BD%A0%E5%A5%BD"), content="你好")
  inspect(url_decode_component("%e4%bd%a0"), content="你")
  inspect(url_decode_component("plain"), content="plain")
  inspect(url_decode_component(""), content="")
}

///|
test "url_decode_component keeps malformed escapes literally and never fails" {
  inspect(url_decode_component("100%"), content="100%")
  inspect(url_decode_component("%4"), content="%4")
  inspect(url_decode_component("%zz"), content="%zz")
  inspect(url_decode_component("%2%41"), content="%2A")
  // A lone continuation byte is invalid UTF-8 and becomes U+FFFD.
  inspect(url_decode_component("a%80b"), content="a\u{FFFD}b")
  // Literal non-ASCII characters survive the round trip.
  inspect(url_decode_component("é+ü"), content="é ü")
}

///|
test "url_query_param finds keys, decodes values, and handles edge cases" {
  assert_eq(
    url_query_param("/api/query?q=status+%3E%3D+500", "q"),
    Some("status >= 500"),
  )
  assert_eq(
    url_query_param("/api/query?x=1&q=hour+%3D%3D+10&y=2", "q"),
    Some("hour == 10"),
  )
  assert_eq(url_query_param("/api/query?q=a&q=b", "q"), Some("a"))
  assert_eq(url_query_param("/api/query?q", "q"), Some(""))
  assert_eq(url_query_param("/api/query?q=", "q"), Some(""))
  assert_eq(url_query_param("/api/query?qq=1", "q"), None)
  assert_eq(url_query_param("/api/query", "q"), None)
  assert_eq(url_query_param("/api/query?&&q=x#frag", "q"), Some("x"))
  assert_eq(
    url_query_param("/api/query?%71=encoded-key", "q"),
    Some("encoded-key"),
  )
}

///|
test "route_request serves the live dashboard at / and /index.html" {
  let state = example_serve_state()
  let root = route_request(state, "/")
  assert_eq(root.code, 200)
  assert_eq(root.reason, "OK")
  assert_eq(root.content_type, "text/html; charset=utf-8")
  assert_eq(root.body.has_prefix("<!DOCTYPE html>"), true)
  assert_eq(
    root.body.contains("<title>LogLens - examples/access.log</title>"),
    true,
  )
  assert_eq(
    root.body.contains("<span class=\"pill\">Live Server API</span>"),
    true,
  )
  assert_eq(root.body.contains("id=\"q-run\""), true)
  let index = route_request(state, "/index.html?cache=1")
  assert_eq(index, root)
}

///|
test "route_request /api/stats returns the --json report document" {
  let state = example_serve_state()
  let reply = route_request(state, "/api/stats")
  assert_eq(reply.code, 200)
  assert_eq(reply.content_type, "application/json; charset=utf-8")
  assert_eq(reply.body, json_report(analyze(example_access_log, 15)))
  let parsed = @json.parse(reply.body) catch {
    err => fail("invalid /api/stats JSON: \{err}")
  }
  match parsed {
    Json::Object(obj) => {
      assert_eq(obj.get("total"), Some(Json::number(11.0, repr="11")))
      assert_eq(obj.get("malformed"), Some(Json::number(1.0, repr="1")))
      assert_eq(obj.get("not_found"), Some(Json::number(1.0, repr="1")))
    }
    _ => fail("expected object")
  }
}

///|
test "route_request /health reports index entry and malformed counts" {
  let reply = route_request(example_serve_state(), "/health")
  assert_eq(reply, {
    code: 200,
    reason: "OK",
    content_type: "application/json; charset=utf-8",
    body: "{\"status\":\"ok\",\"entries\":11,\"malformed\":1}",
  })
}

///|
test "route_request /api/query evaluates a URL-encoded DSL expression" {
  let state = example_serve_state()
  let reply = route_request(
    state, "/api/query?q=status+%3E%3D+200+and+path+~+%22%2Fapi%2F*%22+%7C+group+by+path+%7C+top+5+by+requests",
  )
  assert_eq(reply.code, 200)
  assert_eq(reply.content_type, "application/json; charset=utf-8")
  let expected = match
    run_query(
      example_access_log, "status >= 200 and path ~ \"/api/*\" | group by path | top 5 by requests",
    ) {
    Ok(t) => json_query_table(t)
    Err(e) => fail(format_query_error(e))
  }
  assert_eq(reply.body, expected)
  assert_eq(reply.body.contains("\"matched\":2"), true)
  assert_eq(reply.body.contains("\"path\":\"/api/users\""), true)
}

///|
test "route_request /api/query reports missing, blank, and invalid queries as 400 JSON" {
  let state = example_serve_state()
  assert_eq(route_request(state, "/api/query"), {
    code: 400,
    reason: "Bad Request",
    content_type: "application/json; charset=utf-8",
    body: "{\"error\":\"missing query parameter q\"}",
  })
  assert_eq(
    route_request(state, "/api/query?q=+++").body,
    "{\"error\":\"empty query parameter q\"}",
  )
  let bad = route_request(state, "/api/query?q=status+%3D+500")
  assert_eq(bad.code, 400)
  assert_eq(bad.body.has_prefix("{\"error\":\"line 1:8:"), true)
  // The error body must always be valid JSON, even with quotes in the message.
  let parsed = @json.parse(bad.body) catch {
    err => fail("invalid error JSON: \{err}")
  }
  match parsed {
    Json::Object(obj) => assert_eq(obj.contains("error"), true)
    _ => fail("expected object")
  }
  let quoted = route_request(state, "/api/query?q=path+~+%22%5B%22")
  assert_eq(quoted.code, 400)
  let _ = @json.parse(quoted.body) catch {
    err => fail("regex error JSON invalid: \{err}")
  }
}

///|
test "route_request returns 404 for unknown routes without leaking the path" {
  let state = example_serve_state()
  let expected : HttpReply = {
    code: 404,
    reason: "Not Found",
    content_type: "text/plain; charset=utf-8",
    body: "not found\n",
  }
  assert_eq(route_request(state, "/nope"), expected)
  assert_eq(route_request(state, "/api/stats/extra"), expected)
  assert_eq(route_request(state, "/<script>"), expected)
  assert_eq(route_request(state, ""), expected)
}

///|
test "ServeState auto-detects JSON dialects instead of misreading them as CLF" {
  let caddy =
    #|{"ts":"2026-12-07T10:00:01+08:00","logger":"http.log.access","request":{"remote_ip":"10.0.0.1","method":"GET","uri":"/a"},"status":200,"size":10}
    #|{"ts":"2026-12-07T10:00:02+08:00","logger":"http.log.access","request":{"remote_ip":"10.0.0.2","method":"GET","uri":"/b"},"status":500,"size":20}
  let state = ServeState::new(caddy, None)
  assert_eq(
    route_request(state, "/health").body,
    "{\"status\":\"ok\",\"entries\":2,\"malformed\":0}",
  )
  let stats = route_request(state, "/api/stats").body
  assert_eq(stats.contains("\"total\":2"), true)
  assert_eq(stats.contains("\"malformed\":0"), true)
  let q = route_request(
    state, "/api/query?q=status+%3E%3D+500+%7C+group+by+host",
  )
  assert_eq(q.code, 200)
  assert_eq(q.body.contains("\"host\":\"10.0.0.2\""), true)
}

///|
test "ServeState honors an explicit format and an empty log" {
  let state = ServeState::new("", Some(Clf), title="Empty")
  assert_eq(
    route_request(state, "/health").body,
    "{\"status\":\"ok\",\"entries\":0,\"malformed\":0}",
  )
  let html = route_request(state, "/").body
  assert_eq(html.contains("<title>Empty</title>"), true)
  assert_eq(html.contains("No request paths"), true)
  let q = route_request(state, "/api/query?q=status+%3E%3D+0")
  assert_eq(q.code, 200)
  assert_eq(q.body.contains("\"matched\":0"), true)
}

///|
test "CLI --html contract on examples/access.log matches CI assertions" {
  let html = html_dashboard(
    analyze(example_access_log, 10),
    title="LogLens - examples/access.log",
  )
  assert_eq(html.has_prefix("<!DOCTYPE html>"), true)
  assert_eq(html.contains("<title>LogLens - examples/access.log</title>"), true)
  assert_eq(html.contains("<svg"), true)
  assert_eq(html.contains("id=\"loglens-data\""), true)
  assert_eq(
    html.contains(
      "Valid Requests</div><div class=\"kpi-val\">11</div><div class=\"kpi-sub\">Malformed: 1</div>",
    ),
    true,
  )
  assert_eq(
    html.contains(
      "4xx / 5xx Errors</div><div class=\"kpi-val\">3</div><div class=\"kpi-sub\">Rate: 27.2%</div>",
    ),
    true,
  )
  assert_eq(
    html.contains("404 Not Found</div><div class=\"kpi-val\">1</div>"),
    true,
  )
  assert_eq(
    html.contains(
      "Static Requests</div><div class=\"kpi-val\">1</div><div class=\"kpi-sub\">Share: 9.0%</div>",
    ),
    true,
  )
  assert_eq(html.contains("<title>Hour 10: 11 reqs, 3 errors</title>"), true)
  assert_eq(
    html.contains(
      "<td><code>/index.html</code></td><td class=\"num\">3</td><td class=\"num muted\">27.2%</td>",
    ),
    true,
  )
}

///|
test "CLI --tui contract on examples/access.log matches CI assertions" {
  let tui = ansi_tui_dashboard(analyze(example_access_log, 10))
  let lines : Array[String] = tui
    .split("\n")
    .map(fn(v) { v.to_owned() })
    .collect()
  assert_eq(lines[0].has_prefix("┌"), true)
  assert_eq(lines[lines.length() - 1].has_prefix("└"), true)
  for line in lines {
    assert_eq(line.length(), 80)
  }
  assert_eq(
    tui.contains("LogLens TUI Dashboard  |  valid=11  malformed=1"),
    true,
  )
  assert_eq(tui.contains("errors=3 (27.2%)  404=1  static=1"), true)
  assert_eq(tui.contains("10:00"), true)
  assert_eq(tui.contains("11 (3 err)"), true)
  assert_eq(tui.contains("missing-quote: 1"), true)
}

///|
test "CLI compare --html and --tui contracts on examples match CI assertions" {
  let cmp = compare_logs(example_before_log, example_after_log, 10)
  let html = html_comparison(
    cmp,
    title="LogLens Compare - examples/before.log vs examples/after.log",
  )
  assert_eq(html.contains("<code>/api/orders</code>"), true)
  assert_eq(html.contains("<td class=\"num pos\">+5000 bps</td>"), true)
  assert_eq(html.contains("<td class=\"num muted\">0 bps</td>"), true)
  assert_eq(html.contains("Regressions: 1 / Improved: 0"), true)
  let tui = ansi_tui_comparison(cmp)
  assert_eq(tui.contains("/api/orders"), true)
  assert_eq(tui.contains("0/2->1/2 +5000 bps"), true)
  assert_eq(tui.contains("1/2->2/4 0 bps"), true)
  assert_eq(tui.has_prefix("┌"), true)
}

///|
test "CLI query --html contract on examples/access.log matches CI assertions" {
  let table = match
    run_query(
      example_access_log, "status >= 200 and path ~ \"/api/*\" | group by path | top 5 by requests",
    ) {
    Ok(t) => t
    Err(e) => fail(format_query_error(e))
  }
  let html = html_query_table(
    table,
    title="LogLens Query - examples/access.log",
  )
  assert_eq(html.contains("<th>path</th>"), true)
  assert_eq(html.contains("<td><code>/api/users</code></td>"), true)
  assert_eq(
    html.contains(
      "Matched Entries</div><div class=\"kpi-val\">2</div><div class=\"kpi-sub\">Total scanned: 11</div>",
    ),
    true,
  )
}

///|
test "the served page and the saved page are the same document" {
  let log = "10.0.0.1 - - [07/Dec/2026:10:00:00 +0800] \"GET /only-path HTTP/1.1\" 200 10"
  let stats = analyze_with(log, Clf, 10)
  let saved = html_report(stats, "a.log")
  let state = ServeState::new(log, Some(Clf), title="loglens - a.log")
  let served = route_request(state, "/")
  assert_eq(served.code, 200)
  // Same data and same stylesheet on both paths.
  inspect(served.body.contains("/only-path"), content="true")
  inspect(saved.contains("/only-path"), content="true")
  inspect(served.body.contains("prefers-color-scheme:light"), content="true")
  inspect(saved.contains("prefers-color-scheme:light"), content="true")
  // Only the served page has an API to talk to, so only it ships the explorer.
  inspect(served.body.contains("Query DSL Explorer"), content="true")
  inspect(served.body.contains("/api/query"), content="true")
  inspect(saved.contains("Query DSL Explorer"), content="false")
  inspect(saved.contains("/api/query"), content="false")
}
