///|
let sample_caddy_log : String =
  #|{"level":"info","ts":"2026-12-07T10:00:01+08:00","logger":"http.log.access","request":{"remote_ip":"192.168.1.10","remote_port":"51001","client_ip":"192.168.1.10","proto":"HTTP/2.0","method":"GET","host":"example.com","uri":"/index.html"},"size":2326,"status":200}
  #|{"level":"info","ts":"2026-12-07T10:01:12+08:00","logger":"http.log.access","request":{"remote_ip":"10.0.0.1","remote_port":"51002","proto":"HTTP/2.0","method":"POST","host":"example.com","uri":"/api/orders"},"size":512,"status":500}
  #|{"level":"info","ts":"2026-12-07T10:02:05+08:00","logger":"http.log.access","request":{"client_ip":"203.0.113.7","proto":"HTTP/1.1","method":"GET","uri":"/missing"},"size":0,"status":404}
  #|{"level":"info","ts":"2026-12-07T11:03:00+08:00","logger":"http.log.access","request":{"remote_ip":"172.16.0.5","proto":"HTTP/2.0","method":"GET","uri":"/style.css?v=2"},"size":1024,"status":200}
  #|{"level":"error","ts":"2026-12-07T11:04:00+08:00","logger":"http.log.access","status":200}
  #|

///|
let sample_traefik_log : String =
  #|{"ClientAddr":"192.168.1.10:41001","ClientHost":"192.168.1.10","DownstreamContentSize":2326,"DownstreamStatus":200,"RequestMethod":"GET","RequestPath":"/index.html","RequestProtocol":"HTTP/1.1","StartLocal":"2026-12-07T10:00:01+08:00"}
  #|{"ClientAddr":"10.0.0.1:41002","ClientHost":"10.0.0.1","DownstreamContentSize":512,"DownstreamStatus":502,"RequestMethod":"POST","RequestPath":"/api/orders","RequestProtocol":"HTTP/1.1","StartLocal":"2026-12-07T10:01:12+08:00"}
  #|{"ClientAddr":"203.0.113.7:41003","DownstreamContentSize":0,"DownstreamStatus":404,"RequestMethod":"GET","RequestPath":"/missing","RequestProtocol":"HTTP/1.1","StartLocal":"2026-12-07T10:02:05+08:00"}
  #|{"ClientAddr":"[2001:db8::1]:41004","DownstreamContentSize":1024,"DownstreamStatus":200,"RequestMethod":"GET","RequestPath":"/app.js","RequestProtocol":"HTTP/2.0","StartLocal":"2026-12-07T11:03:00+08:00"}
  #|{"ClientHost":"10.0.0.9","DownstreamStatus":999,"RequestPath":"/bad"}
  #|

///|
test "detect_format and format_of_label distinguish all five dialects" {
  assert_eq(format_label(detect_format(sample_caddy_log)), "caddy")
  assert_eq(format_label(detect_format(sample_traefik_log)), "traefik")
  assert_eq(format_of_label("caddy") is Some(_), true)
  assert_eq(format_of_label("traefik") is Some(_), true)
  assert_eq(format_label(Caddy), "caddy")
  assert_eq(format_label(Traefik), "traefik")
}

///|
test "classify_caddy_line parses numeric epoch ts, port-stripped IP, and malformed lines" {
  // 1733565600 = 2024-12-07T10:00:00Z -> UTC hour 10
  let epoch_line =
    #|{"ts":1733565600.25,"request":{"remote_addr":"198.51.100.4:60000","method":"DELETE","uri":"/v1/item","proto":"HTTP/2.0"},"status":204,"size":0}
  match classify_caddy_line(epoch_line) {
    Parsed(entry) =>
      assert_eq(entry, {
        ip: "198.51.100.4",
        http_method: "DELETE",
        path: "/v1/item",
        protocol: "HTTP/2.0",
        status: 204,
        bytes: 0L,
        hour: Some(10),
        referrer: None,
        agent: None,
      })
    _ => fail("expected Parsed entry")
  }
  assert_eq(classify_caddy_line("   ") is Blank, true)
  match classify_caddy_line("not json") {
    Malformed(issue) => assert_eq(issue_label(issue), "json-syntax")
    _ => fail("expected JsonSyntax")
  }
  match
    classify_caddy_line(
      "{\"request\":{\"remote_ip\":\"1.2.3.4\"},\"status\":700}",
    ) {
    Malformed(issue) => assert_eq(issue_label(issue), "json-bad-status")
    _ => fail("expected JsonBadStatus")
  }
  match
    classify_caddy_line(
      "{\"request\":{\"remote_ip\":\"1.2.3.4\"},\"status\":200,\"size\":\"bad\"}",
    ) {
    Malformed(issue) => assert_eq(issue_label(issue), "json-bad-bytes")
    _ => fail("expected JsonBadBytes")
  }
}

///|
test "classify_traefik_line strips IPv4 and IPv6 ports and handles OriginStatus fallback" {
  let ipv6_line =
    #|{"ClientAddr":"[2001:db8::9]:8443","OriginStatus":201,"OriginContentSize":64,"RequestMethod":"PUT","RequestPath":"/kv","RequestProtocol":"HTTP/2.0","StartUTC":"2026-12-07T23:10:00Z"}
  match classify_traefik_line(ipv6_line) {
    Parsed(entry) =>
      assert_eq(entry, {
        ip: "2001:db8::9",
        http_method: "PUT",
        path: "/kv",
        protocol: "HTTP/2.0",
        status: 201,
        bytes: 64L,
        hour: Some(23),
        referrer: None,
        agent: None,
      })
    _ => fail("expected Parsed entry")
  }
  match classify_traefik_line("{\"DownstreamStatus\":200}") {
    Malformed(issue) => assert_eq(issue_label(issue), "json-missing-field")
    _ => fail("expected JsonMissingField")
  }
}

///|
test "streaming Aggregator auto-detects Caddy and Traefik across 7-byte chunks" {
  let c_agg = Aggregator::new_auto(10)
  let mut pos = 0
  while pos < sample_caddy_log.length() {
    let next = if pos + 7 < sample_caddy_log.length() {
      pos + 7
    } else {
      sample_caddy_log.length()
    }
    c_agg.feed_chunk(sample_caddy_log[pos:next].to_owned())
    pos = next
  }
  let c_stats = c_agg.finish()
  assert_eq(format_label(c_agg.detected_format()), "caddy")
  assert_eq(
    conformance_view(c_stats),
    conformance_view(analyze_with(sample_caddy_log, Caddy, 0)),
  )
  assert_eq(c_stats.total, 4)
  assert_eq(c_stats.malformed, 1)
  assert_eq(c_stats.not_found, 1)
  assert_eq(c_stats.static_requests, 1)
  assert_eq(c_stats.total_bytes, 3862L)
  let t_agg = Aggregator::new_auto(10)
  t_agg.feed_chunk(sample_traefik_log)
  let t_stats = t_agg.finish()
  assert_eq(format_label(t_agg.detected_format()), "traefik")
  assert_eq(t_stats.total, 4)
  assert_eq(t_stats.malformed, 1)
  assert_eq(t_stats.not_found, 1)
  assert_eq(t_stats.static_requests, 1)
  assert_eq(t_stats.error_count, 2)
}

///|
test "run_query works seamlessly on auto-detected Caddy and Traefik logs" {
  let c_res = match
    run_query(sample_caddy_log, "status >= 400 | group by method, path") {
    Ok(t) => t
    Err(e) => fail(format_query_error(e))
  }
  assert_eq(c_res.rows, [
    ["GET", "/missing", "1", "0", "1", "10000", "0", "1"],
    ["POST", "/api/orders", "1", "512", "1", "10000", "512", "0"],
  ])
  let t_res = match
    run_query(sample_traefik_log, "protocol == \"HTTP/2.0\" | group by host") {
    Ok(t) => t
    Err(e) => fail(format_query_error(e))
  }
  assert_eq(t_res.rows, [["2001:db8::1", "1", "1024", "0", "0", "1024", "0"]])
}
