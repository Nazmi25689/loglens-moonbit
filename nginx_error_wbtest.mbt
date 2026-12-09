///|
test "nginx error single-line parsing covers all 8 levels, 64-bit tid, and request paths" {
  let levels = [
    ("debug", 200),
    ("info", 200),
    ("notice", 200),
    ("warn", 400),
    ("error", 500),
    ("crit", 503),
    ("alert", 503),
    ("emerg", 503),
  ]
  for pair in levels {
    let level = pair.0
    let expected_status = pair.1
    let line = "2026/12/07 14:22:09 [\{level}] 4321#281474976710656: *99 upstream timed out, client: 203.0.113.4, server: app.example, request: \"POST /api/my file.json?v=1 HTTP/2.0\", host: \"app.example\""
    match classify_nginx_error_line(line) {
      Parsed(entry) => {
        assert_eq(entry.ip, "203.0.113.4")
        assert_eq(entry.http_method, "POST")
        assert_eq(entry.path, "/api/my file.json?v=1")
        assert_eq(entry.protocol, "HTTP/2.0")
        assert_eq(entry.status, expected_status)
        assert_eq(entry.bytes, 0L)
        assert_eq(entry.hour, Some(14))
      }
      _ => fail("expected Parsed for level \{level}")
    }
  }
  // System line without *cid, client, or request defaults ip and path to "-".
  match
    classify_nginx_error_line(
      "2026/12/07 00:05:00 [notice] 1#0: start worker process 2",
    ) {
    Parsed(entry) => {
      assert_eq(entry.ip, "-")
      assert_eq(entry.http_method, "")
      assert_eq(entry.path, "-")
      assert_eq(entry.protocol, "")
      assert_eq(entry.status, 200)
      assert_eq(entry.hour, Some(0))
    }
    _ => fail("expected Parsed for system line")
  }
}

///|
test "nginx error classifies all 7 malformed categories" {
  let cases = [
    ("not a timestamp line", "nginx-bad-timestamp"),
    ("2026/99/07 10:00:00 [error] 1#0: impossible month", "nginx-bad-timestamp"),
    ("2026/12/07 10:00:00 error 1#0: missing brackets", "nginx-missing-level"),
    ("2026/12/07 10:00:00 [panic] 1#0: unknown level", "nginx-bad-level"),
    ("2026/12/07 10:00:00 [error] 1-0: bad pid tid", "nginx-bad-pid-tid"),
    ("2026/12/07 10:00:00 [error] 1#0:   ", "nginx-empty-message"),
    (
      "2026/12/07 10:00:00 [error] 1#0: *7 failed, request: \"ONLYMETHOD\"", "nginx-bad-request",
    ),
    (
      "2026/12/07 10:00:00 [error] 1#0: *7 failed, client: , server: example.com",
      "nginx-bad-client",
    ),
  ]
  let mut combined = ""
  for pair in cases {
    let raw = pair.0
    let expected_label = pair.1
    match classify_nginx_error_line(raw) {
      Malformed(issue) => assert_eq(issue_label(issue), expected_label)
      _ => fail("expected Malformed(\{expected_label}) for \{raw}")
    }
    combined = combined + raw + "\n"
  }
  let stats = analyze_with(combined, NginxError, 0)
  assert_eq(stats.total, 0)
  assert_eq(stats.malformed, 8)
  assert_eq(stats.issues, [
    ("nginx-bad-timestamp", 2),
    ("nginx-bad-client", 1),
    ("nginx-bad-level", 1),
    ("nginx-bad-pid-tid", 1),
    ("nginx-bad-request", 1),
    ("nginx-empty-message", 1),
    ("nginx-missing-level", 1),
  ])
}

///|
test "nginx error folds multiline FastCGI and Lua tracebacks without inflating malformed" {
  let log =
    #|orphan continuation before any header
    #|2026/12/07 10:15:30 [error] 1001#0: *88 FastCGI sent in stderr: "PHP message: Fatal
    #|Stack trace:
    #|#0 {main}" while reading upstream, client: 10.0.0.5, request: "POST /api/orders HTTP/1.1"
    #|
    #|2026/12/07 10:42:05 [crit] 1001#0: *109 lua runtime error
    #|stack traceback:
    #|	/etc/nginx/lua/auth.lua:19, client: 172.16.0.8, request: "GET /admin HTTP/1.1"
  let stats = analyze_with(log, NginxError, 0)
  assert_eq(stats.total, 2)
  assert_eq(stats.malformed, 1)
  assert_eq(stats.issues, [("nginx-bad-timestamp", 1)])
  assert_eq(stats.error_count, 2)
  assert_eq(stats.status_counts, [("500", 1), ("503", 1)])
  assert_eq(stats.top_paths, [("/admin", 1), ("/api/orders", 1)])
  assert_eq(stats.top_ips, [("10.0.0.5", 1), ("172.16.0.8", 1)])
  assert_eq(stats.hourly, [(10, 2, 2)])
}

///|
test "7-byte chunked nginx error streaming matches batch and example error.log totals" {
  let sample =
    #|2026/12/07 09:15:02 [notice] 1001#0: using inherited sockets from "6;"
    #|2026/12/07 10:02:11 [warn] 1001#0: *42 an upstream response is buffered to a temporary file /var/cache/nginx/proxy_temp/1/00/0000000001 while reading upstream, client: 192.168.1.10, server: example.com, request: "GET /assets/app.css?v=1 HTTP/1.1", upstream: "http://127.0.0.1:8080/assets/app.css?v=1"
    #|2026/12/07 10:15:30 [error] 1001#0: *88 FastCGI sent in stderr: "PHP message: PHP Fatal error: Uncaught RuntimeException: boom in /var/www/index.php:12
    #|Stack trace:
    #|#0 {main}" while reading response header from upstream, client: 10.0.0.5, server: example.com, request: "POST /api/orders HTTP/1.1", host: "example.com"
    #|2026/12/07 10:42:05 [crit] 1001#281474976710656: *109 lua entry thread aborted: runtime error: /etc/nginx/lua/auth.lua:19: attempt to index nil
    #|stack traceback:
    #|coroutine 0:
    #|	/etc/nginx/lua/auth.lua:19: in function </etc/nginx/lua/auth.lua:1>, client: 172.16.0.8, server: example.com, request: "GET /admin HTTP/1.1", host: "example.com"
    #|2026/12/07 11:10:00 [emerg] 1001#0: *120 open() "/var/run/nginx.pid" failed (13: Permission denied)
    #|
    #|2026/12/07 11:45:00 [unknown] 1234#0: bad level on purpose
  let expected = analyze_with(sample, NginxError, 0)
  let auto_agg = Aggregator::new_auto(0)
  feed_in_chunks(auto_agg, "\n\r\n" + sample, 7)
  let actual = auto_agg.finish()
  assert_eq(format_label(auto_agg.detected_format()), "nginx-error")
  assert_stats_eq(actual, expected)
  assert_eq(actual.total, 5)
  assert_eq(actual.malformed, 1)
  assert_eq(actual.total_bytes, 0L)
  assert_eq(actual.error_count, 4)
  assert_eq(actual.not_found, 0)
  assert_eq(actual.static_requests, 1)
  assert_eq(actual.hourly, [(9, 1, 0), (10, 3, 3), (11, 1, 1)])
  assert_eq(actual.issues, [("nginx-bad-level", 1)])
}

///|
test "detect_format and format_of_label recognize nginx-error without breaking CLF or JSON" {
  assert_eq(format_label(NginxError), "nginx-error")
  assert_eq(format_of_label("nginx-error") is Some(NginxError), true)
  assert_eq(format_of_label("nginx_error") is Some(NginxError), true)
  let leading_blanks = "\n  \n2026/12/07 10:00:00 [error] 1#0: boom\n"
  assert_eq(detect_format(leading_blanks) is NginxError, true)
  assert_eq(
    detect_format(
      "192.168.1.1 - - [07/Dec/2026:10:00:00 +0800] \"GET / HTTP/1.1\" 200 10",
    )
    is Clf,
    true,
  )
  assert_eq(
    detect_format("{\"host\":\"1.2.3.4\",\"status\":200}") is Json,
    true,
  )
}
