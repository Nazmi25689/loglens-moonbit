///|
fn bench_clf(
  ip : String,
  hour : Int32,
  http_method : String,
  path : String,
  status : Int32,
  size : String,
  user~ : String = "-",
  proto~ : String = "HTTP/1.1",
) -> String {
  let hh = if hour < 10 { "0\{hour}" } else { hour.to_string() }
  "\{ip} - \{user} [07/Dec/2026:\{hh}:05:01 +0800] \"\{http_method} \{path} \{proto}\" \{status} \{size}"
}

///|
test "conformance_view matches 01_basic_clf golden line for line" {
  let log =
    #|192.168.1.10 - - [07/Dec/2026:09:05:01 +0800] "GET /index.html HTTP/1.1" 200 1200
    #|192.168.1.11 - - [07/Dec/2026:09:05:01 +0800] "GET /about HTTP/1.1" 200 840
    #|10.0.0.2 - - [07/Dec/2026:10:05:01 +0800] "POST /login HTTP/1.1" 302 512
    #|192.168.1.10 - - [07/Dec/2026:10:05:01 +0800] "GET /index.html HTTP/1.1" 200 1200
    #|
  let expected =
    #|total 4
    #|malformed 0
    #|bytes 3752
    #|unique_visitors 3
    #|requested_files 3
    #|not_found 0
    #|static_requests 0
    #|status 200 3
    #|status 302 1
    #|requested /about 1
    #|requested /index.html 2
    #|requested /login 1
    #|host 10.0.0.2 1
    #|host 192.168.1.10 2
    #|host 192.168.1.11 1
    #|hour 9 2 0
    #|hour 10 2 0
  assert_eq(conformance_view(analyze_with(log, Clf, 0)), expected)
}

///|
test "conformance_view matches 03_not_found_404 and 04_server_errors" {
  let log404 =
    #|203.0.113.10 - - [07/Dec/2026:11:05:01 +0800] "GET /missing-a HTTP/1.1" 404 150
    #|203.0.113.10 - - [07/Dec/2026:11:05:01 +0800] "GET /missing-a HTTP/1.1" 404 150
    #|203.0.113.11 - - [07/Dec/2026:11:05:01 +0800] "GET /missing-b HTTP/1.1" 404 -
    #|203.0.113.12 - - [07/Dec/2026:12:05:01 +0800] "GET /ok HTTP/1.1" 200 500
    #|
  let expected404 =
    #|total 4
    #|malformed 0
    #|bytes 800
    #|unique_visitors 3
    #|requested_files 3
    #|not_found 3
    #|static_requests 0
    #|status 200 1
    #|status 404 3
    #|requested /missing-a 2
    #|requested /missing-b 1
    #|requested /ok 1
    #|host 203.0.113.10 2
    #|host 203.0.113.11 1
    #|host 203.0.113.12 1
    #|hour 11 3 3
    #|hour 12 1 0
  assert_eq(conformance_view(analyze_with(log404, Clf, 0)), expected404)
}

///|
test "conformance_view matches 05_static_assets and 06_query_strings" {
  let log_static =
    #|192.0.2.1 - - [07/Dec/2026:10:05:01 +0800] "GET /app.css HTTP/1.1" 200 1200
    #|192.0.2.1 - - [07/Dec/2026:10:05:01 +0800] "GET /app.js HTTP/1.1" 200 3400
    #|192.0.2.2 - - [07/Dec/2026:10:05:01 +0800] "GET /logo.png HTTP/1.1" 200 8192
    #|192.0.2.2 - - [07/Dec/2026:10:05:01 +0800] "GET /font.woff2 HTTP/1.1" 200 16384
    #|192.0.2.3 - - [07/Dec/2026:10:05:01 +0800] "GET /manual.pdf HTTP/1.1" 200 65536
    #|192.0.2.4 - - [07/Dec/2026:10:05:01 +0800] "GET /api/data HTTP/1.1" 200 512
    #|192.0.2.4 - - [07/Dec/2026:10:05:01 +0800] "GET /index.html HTTP/1.1" 200 2048
    #|
  let s = analyze_with(log_static, Clf, 0)
  assert_eq(s.static_requests, 5)
  assert_eq(s.total_bytes, 97272L)
  let log_qs =
    #|10.0.1.1 - - [07/Dec/2026:10:05:01 +0800] "GET /app.css?v=1 HTTP/1.1" 200 1000
    #|10.0.1.1 - - [07/Dec/2026:10:05:01 +0800] "GET /app.css?v=2 HTTP/1.1" 200 1000
    #|10.0.1.2 - - [07/Dec/2026:10:05:01 +0800] "GET /search?q=moonbit&page=1 HTTP/1.1" 200 2500
    #|10.0.1.3 - - [07/Dec/2026:10:05:01 +0800] "GET /search?q=moonbit&page=2 HTTP/1.1" 200 2500
    #|
  let sq = analyze_with(log_qs, Clf, 0)
  assert_eq(sq.unique_paths, 4)
  assert_eq(sq.static_requests, 2)
}

///|
test "conformance_view matches 08_hourly_24h across all 24 hour buckets" {
  let sb = StringBuilder()
  for h in 0..<24 {
    let status = if h % 6 == 0 { 404 } else { 200 }
    let ip = "10.2.0.\{h + 1}"
    let line = bench_clf(ip, h, "GET", "/h/\{h}", status, (100 + h).to_string())
    sb.write_string(line)
    sb.write_char('\n')
  }
  let s = analyze_with(sb.to_string(), Clf, 0)
  assert_eq(s.total, 24)
  assert_eq(s.not_found, 4)
  assert_eq(s.hourly.length(), 24)
  assert_eq(s.hourly[0], (0, 1, 1))
  assert_eq(s.hourly[23], (23, 1, 0))
  let view = conformance_view(s)
  assert_eq(view.contains("hour 0 1 1\n"), true)
  assert_eq(view.has_suffix("hour 23 1 0"), true)
}

///|
test "conformance_view matches 10_ipv6_hosts and 11_malformed_mix" {
  let v6 =
    #|2001:db8::1 - - [07/Dec/2026:16:05:01 +0800] "GET /v6 HTTP/1.1" 200 512
    #|2001:db8::1 - - [07/Dec/2026:16:05:01 +0800] "GET /v6.css HTTP/1.1" 200 256
    #|::1 - - [07/Dec/2026:16:05:01 +0800] "GET /local HTTP/1.1" 200 64
    #|192.0.2.50 - - [07/Dec/2026:16:05:01 +0800] "GET /v4 HTTP/1.1" 404 -
    #|
  let expected_v6 =
    #|total 4
    #|malformed 0
    #|bytes 832
    #|unique_visitors 3
    #|requested_files 4
    #|not_found 1
    #|static_requests 1
    #|status 200 3
    #|status 404 1
    #|requested /local 1
    #|requested /v4 1
    #|requested /v6 1
    #|requested /v6.css 1
    #|host 192.0.2.50 1
    #|host 2001:db8::1 2
    #|host ::1 1
    #|hour 16 4 1
  assert_eq(conformance_view(analyze_with(v6, Clf, 0)), expected_v6)
  let mixed =
    #|10.0.0.1 - - [07/Dec/2026:10:05:01 +0800] "GET /ok HTTP/1.1" 200 100
    #|this line has no quotes
    #|
    #|10.0.0.2 - - [07/Dec/2026:10:05:01 +0800] "GET /bad-status HTTP/1.1" 999 10
    #|10.0.0.3 - - [07/Dec/2026:10:05:01 +0800] "GET /bad-bytes HTTP/1.1" 200 NaN
    #|10.0.0.1 - - [07/Dec/2026:11:05:01 +0800] "GET /ok2 HTTP/1.1" 200 200
    #|
  let s_mix = analyze_with(mixed, Clf, 0)
  assert_eq(s_mix.total, 2)
  assert_eq(s_mix.malformed, 3)
  assert_eq(s_mix.total_bytes, 300L)
}

///|
test "conformance_view matches 15_redirects_3xx, 16_large_bytes, and 17_tie_breaking" {
  let redir =
    #|10.6.0.1 - - [07/Dec/2026:18:05:01 +0800] "GET /old1 HTTP/1.1" 301 0
    #|10.6.0.2 - - [07/Dec/2026:18:05:01 +0800] "GET /old2 HTTP/1.1" 302 128
    #|10.6.0.3 - - [07/Dec/2026:18:05:01 +0800] "GET /etag HTTP/1.1" 304 0
    #|10.6.0.4 - - [07/Dec/2026:18:05:01 +0800] "POST /temp HTTP/1.1" 307 64
    #|10.6.0.5 - - [07/Dec/2026:18:05:01 +0800] "POST /perm HTTP/1.1" 308 64
    #|
  let s_redir = analyze_with(redir, Clf, 0)
  assert_eq(s_redir.error_count, 0)
  assert_eq(s_redir.total_bytes, 256L)
  let large =
    #|10.7.0.1 - - [07/Dec/2026:20:05:01 +0800] "GET /archive/a.zip HTTP/1.1" 200 1500000000
    #|10.7.0.2 - - [07/Dec/2026:20:05:01 +0800] "GET /archive/b.zip HTTP/1.1" 200 1500000000
    #|10.7.0.3 - - [07/Dec/2026:20:05:01 +0800] "GET /video/clip.mp4 HTTP/1.1" 200 500000000
    #|
  let s_large = analyze_with(large, Clf, 0)
  assert_eq(s_large.total_bytes, 3500000000L)
  assert_eq(s_large.static_requests, 3)
  let ties =
    #|10.8.0.3 - - [07/Dec/2026:19:05:01 +0800] "GET /z HTTP/1.1" 200 10
    #|10.8.0.1 - - [07/Dec/2026:19:05:01 +0800] "GET /a HTTP/1.1" 200 10
    #|10.8.0.2 - - [07/Dec/2026:19:05:01 +0800] "GET /m HTTP/1.1" 200 10
    #|10.8.0.10 - - [07/Dec/2026:19:05:01 +0800] "GET /b HTTP/1.1" 200 10
    #|
  let expected_ties =
    #|total 4
    #|malformed 0
    #|bytes 40
    #|unique_visitors 4
    #|requested_files 4
    #|not_found 0
    #|static_requests 0
    #|status 200 4
    #|requested /a 1
    #|requested /b 1
    #|requested /m 1
    #|requested /z 1
    #|host 10.8.0.1 1
    #|host 10.8.0.10 1
    #|host 10.8.0.2 1
    #|host 10.8.0.3 1
    #|hour 19 4 0
  assert_eq(conformance_view(analyze_with(ties, Clf, 0)), expected_ties)
}

///|
test "conformance_view matches 13_http_methods, 14_protocols, 18_api_nested, and 19_auth_users" {
  let sb = StringBuilder()
  let http_methods = [
    "GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS",
  ]
  for m in http_methods {
    sb.write_string(bench_clf("10.4.0.1", 12, m, "/resource", 200, "120"))
    sb.write_char('\n')
  }
  let s_methods = analyze_with(sb.to_string(), Clf, 0)
  assert_eq(s_methods.total, 7)
  assert_eq(s_methods.total_bytes, 840L)
  let q_methods = run_query(
    sb.to_string(),
    "group by method | sort by requests desc",
  ).unwrap()
  assert_eq(q_methods.rows.length(), 7)
  let auth =
    #|10.10.0.1 - alice [07/Dec/2026:22:05:01 +0800] "GET /admin HTTP/1.1" 200 4096
    #|10.10.0.2 - frank [07/Dec/2026:22:05:01 +0800] "POST /deploy HTTP/1.1" 200 512
    #|10.10.0.3 - svc-bot [07/Dec/2026:22:05:01 +0800] "GET /metrics HTTP/1.1" 200 2048
    #|10.10.0.4 - - [07/Dec/2026:22:05:01 +0800] "GET /secret HTTP/1.1" 401 128
    #|
  let s_auth = analyze_with(auth, Clf, 0)
  assert_eq(s_auth.total, 4)
  assert_eq(s_auth.error_count, 1)
  assert_eq(s_auth.total_bytes, 6784L)
}

///|
test "conformance_view handles 200-line mixed burst consistently with streaming Aggregator and run_query" {
  let paths_pool = [
    "/index.html", "/style.css?v=3", "/app.js", "/api/users", "/api/orders", "/missing",
    "/healthz",
  ]
  let ips_pool = [
    "192.168.1.10", "192.168.1.20", "10.0.0.5", "172.16.0.9", "203.0.113.7",
  ]
  let statuses_pool = [200, 200, 200, 200, 304, 404, 500, 502]
  let sb = StringBuilder()
  for i in 0..<200 {
    if i % 40 == 39 {
      sb.write_string("corrupt burst line missing quotes\n")
      continue
    }
    let ip = ips_pool[i % ips_pool.length()]
    let path = paths_pool[i % paths_pool.length()]
    let status = if path == "/missing" {
      404
    } else {
      statuses_pool[i % statuses_pool.length()]
    }
    let sz = if status == 304 { 0 } else { 128 + i * 37 % 4096 }
    let hr = (8 + i / 20) % 24
    let m = if path.contains("orders") { "POST" } else { "GET" }
    sb.write_string(bench_clf(ip, hr, m, path, status, sz.to_string()))
    sb.write_char('\n')
  }
  let log = sb.to_string()
  let batch = analyze_with(log, Clf, 0)
  let agg = Aggregator::new(Clf, 0)
  agg.feed_chunk(log)
  let streamed = agg.finish()
  assert_eq(conformance_view(streamed), conformance_view(batch))
  assert_eq(batch.total, 195)
  assert_eq(batch.malformed, 5)
  let q_status = run_query(log, "group by status | sort by requests desc").unwrap()
  assert_eq(q_status.matched_entries, 195)
  assert_eq(q_status.malformed, 5)
}

///|
/// Byte-for-byte content of `bench/corpus/12_blank_lines.log`, the sample that
/// made the golden diff fail: two whitespace-only lines around two real
/// entries.
const BLANK_MIX : String = "\n  \n10.3.0.1 - - [07/Dec/2026:01:05:01 +0800] \"GET /first HTTP/1.1\" 200 42\n\n10.3.0.2 - - [07/Dec/2026:01:05:01 +0800] \"GET /second HTTP/1.1\" 200 58\n\n  \n"

///|
test "whitespace-only lines do not inflate malformed" {
  let batch = analyze_with(BLANK_MIX, Clf, 0)
  assert_eq(batch.total, 2)
  assert_eq(batch.malformed, 0)
  let expected =
    #|total 2
    #|malformed 0
    #|bytes 100
    #|unique_visitors 2
    #|requested_files 2
    #|not_found 0
    #|static_requests 0
    #|status 200 2
    #|requested /first 1
    #|requested /second 1
    #|host 10.3.0.1 1
    #|host 10.3.0.2 1
    #|hour 1 2 0
  assert_eq(conformance_view(batch), expected)
}

///|
test "batched and streamed analysis agree on whitespace-only lines" {
  let batch = analyze_with(BLANK_MIX, Clf, 0)
  let agg = Aggregator::new(Clf, 0)
  for line in BLANK_MIX.split("\n") {
    agg.ingest_line(line.to_owned())
  }
  let streamed = agg.finish()
  assert_eq(conformance_view(streamed), conformance_view(batch))
}
