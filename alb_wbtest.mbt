///|
/// A realistic ALB record: absolute request target, client with port, quoted
/// user agent, and the trailing fields AWS added later.
const ALB_LINE : String =
  #|http 2026-12-07T10:00:00.000000Z app/my-alb/50dc6c495c0c9188 192.168.131.39:2817 10.0.0.1:80 0.000 0.001 0.000 200 200 34 366 "GET https://example.com:443/api/orders?id=7 HTTP/1.1" "curl/7.46.0" ECDHE-RSA-AES128-GCM-SHA256 TLSv1.2 arn:aws:elasticloadbalancing:eu-west-1:1:targetgroup/tg/1 "Root=1-58337262" "example.com" "arn:aws:acm:eu-west-1:1:certificate/1" 0 2026-12-07T10:00:00.000000Z "forward" "-" "-" "10.0.0.1:80" "200" "-" "-" TID_123456789

///|
test "alb line keeps client, status, bytes, path and agent" {
  match classify_alb_line(ALB_LINE) {
    Parsed(entry) => {
      assert_eq(entry.ip, "192.168.131.39")
      assert_eq(entry.http_method, "GET")
      // The absolute target is reduced to path + query so grouping survives
      // load balancer host names.
      assert_eq(entry.path, "/api/orders?id=7")
      assert_eq(entry.protocol, "HTTP/1.1")
      assert_eq(entry.status, 200)
      // sent_bytes, the client-visible size, is what the report counts.
      assert_eq(entry.bytes, 366L)
      assert_eq(entry.hour, Some(10))
      assert_eq(entry.agent, Some("curl/7.46.0"))
      assert_eq(entry.referrer, None)
    }
    _ => fail("expected a parsed ALB record")
  }
}

///|
test "alb ipv6 client and dash placeholder" {
  let line =
    #|h2 2026-12-07T23:30:00.000000Z app/my-alb/1 [2001:db8::9]:443 10.0.0.1:80 0.001 0.002 0.000 503 - - 0 "POST /v1/items HTTP/2.0" "-" - - arn:1 "Root=1" "example.com" "arn:2" 0 2026-12-07T23:30:00.000000Z "forward" "-" "AuthInvalid" "10.0.0.1:80" "-" "-" "-" TID_9
  match classify_alb_line(line) {
    Parsed(entry) => {
      assert_eq(entry.ip, "2001:db8::9")
      assert_eq(entry.http_method, "POST")
      assert_eq(entry.path, "/v1/items")
      assert_eq(entry.status, 503)
      assert_eq(entry.bytes, 0L)
      assert_eq(entry.hour, Some(23))
      assert_eq(entry.agent, None)
    }
    _ => fail("expected a parsed ALB record")
  }
}

///|
test "alb malformed records name the reason" {
  assert_eq(classify_alb_line("   ") is Blank, true)
  match classify_alb_line("http 2026-12-07T10:00:00Z app/alb 1.2.3.4:1") {
    Malformed(issue) => assert_eq(issue_label(issue), "alb-short-record")
    _ => fail("expected alb-short-record")
  }
  let missing_client =
    #|http 2026-12-07T10:00:00.000000Z app/my-alb/1 - 10.0.0.1:80 0 0 0 200 200 34 366 "GET /a HTTP/1.1" "curl/7.46.0" - - arn:1 "Root=1" "example.com" "arn:2" 0 2026-12-07T10:00:00.000000Z "forward" "-" "-" "10.0.0.1:80" "200" "-" "-" TID_1
  match classify_alb_line(missing_client) {
    Malformed(issue) => assert_eq(issue_label(issue), "alb-missing-client")
    _ => fail("expected alb-missing-client")
  }
  let bad_status =
    #|http 2026-12-07T10:00:00.000000Z app/my-alb/1 1.2.3.4:1 10.0.0.1:80 0 0 0 999 200 34 366 "GET /a HTTP/1.1" "curl/7.46.0" - - arn:1 "Root=1" "example.com" "arn:2" 0 2026-12-07T10:00:00.000000Z "forward" "-" "-" "10.0.0.1:80" "200" "-" "-" TID_1
  match classify_alb_line(bad_status) {
    Malformed(issue) => assert_eq(issue_label(issue), "bad-status")
    _ => fail("expected bad-status")
  }
}

///|
test "alb is auto-detected and aggregates like any other dialect" {
  assert_eq(detect_format(ALB_LINE) is Alb, true)
  // A CLF line still wins for CLF content.
  assert_eq(
    detect_format(
      "10.0.0.1 - - [07/Dec/2026:10:00:00 +0800] \"GET /a HTTP/1.1\" 200 10",
    )
    is Clf,
    true,
  )
  let stats = analyze_with(ALB_LINE, Alb, 10)
  assert_eq(stats.total, 1)
  assert_eq(stats.malformed, 0)
  assert_eq(stats.total_bytes, 366L)
  assert_eq(stats.method_counts, [("GET", 1)])
  assert_eq(stats.agent_counts, [("curl/7.46.0", 1)])
  assert_eq(stats.top_paths, [("/api/orders?id=7", 1)])
}
