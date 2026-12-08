///|
const SAMPLE : String =
  #|192.168.1.10 - - [07/Dec/2026:10:00:01 +0800] "GET /index.html HTTP/1.1" 200 1000
  #|192.168.1.10 - - [07/Dec/2026:10:00:02 +0800] "GET /index.html HTTP/1.1" 200 1000
  #|10.0.0.1 - - [07/Dec/2026:10:00:03 +0800] "GET /about HTTP/1.1" 200 500
  #|10.0.0.1 - - [07/Dec/2026:10:00:04 +0800] "GET /missing HTTP/1.1" 404 -
  #|garbage line

///|
test "analyze counts totals, errors and malformed lines" {
  let stats = analyze(SAMPLE, 10)
  inspect(stats.total, content="4")
  inspect(stats.malformed, content="1")
  inspect(stats.total_bytes, content="2500")
  inspect(stats.error_count, content="1")
  inspect(stats.not_found, content="1")
  inspect(stats.unique_ips, content="2")
  inspect(stats.unique_paths, content="3")
  inspect(stats.static_requests, content="0")
}

///|
test "top paths are sorted by count" {
  let stats = analyze(SAMPLE, 2)
  inspect(stats.top_paths.length(), content="2")
  inspect(stats.top_paths[0].0, content="/index.html")
  inspect(stats.top_paths[0].1, content="2")
}

///|
test "status distribution covers every status" {
  let stats = analyze(SAMPLE, 10)
  inspect(stats.status_counts.length(), content="2")
  inspect(stats.status_counts[0].0, content="200")
  inspect(stats.status_counts[0].1, content="3")
}

///|
test "equal counts fall back to key order" {
  let stats = analyze(SAMPLE, 10)
  // /about, /index.html, /missing have counts 1, 2, 1: the two single-hit
  // paths must appear in alphabetical order.
  inspect(stats.top_paths[1].0, content="/about")
  inspect(stats.top_paths[2].0, content="/missing")
}

///|
test "static requests are classified by extension, query string ignored" {
  let log =
    #|10.0.0.1 - - [07/Dec/2026:10:00:00 +0800] "GET /app.css HTTP/1.1" 200 10
    #|10.0.0.1 - - [07/Dec/2026:10:00:01 +0800] "GET /logo.png?v=2 HTTP/1.1" 200 10
    #|10.0.0.1 - - [07/Dec/2026:10:00:02 +0800] "GET /api/users HTTP/1.1" 200 10
    #|10.0.0.1 - - [07/Dec/2026:10:00:03 +0800] "GET /docs/ HTTP/1.1" 200 10
  let stats = analyze(log, 0)
  inspect(stats.static_requests, content="2")
  inspect(is_static_path("/app.css"), content="true")
  inspect(is_static_path("/logo.png?v=2"), content="true")
  inspect(is_static_path("/api/users"), content="false")
  inspect(is_static_path("/docs/"), content="false")
  inspect(is_static_path("/no-extension"), content="false")
}

///|
test "malformed lines are broken down by reason" {
  let log =
    #|garbage
    #|10.0.0.1 - - [07/Dec/2026:10:00:00 +0800] "GET / HTTP/1.1" 200
    #|10.0.0.1 - - [07/Dec/2026:10:00:00 +0800] "GET / HTTP/1.1" 999 12
    #|10.0.0.1 - - [07/Dec/2026:10:00:00 +0800] "GET / HTTP/1.1" 200 abc
  let stats = analyze(log, 0)
  inspect(stats.malformed, content="4")
  inspect(stats.total, content="0")
  inspect(stats.issues.length(), content="4")
  // Sorted by count descending, then label ascending; every reason has 1.
  inspect(stats.issues[0].0, content="bad-bytes")
  inspect(stats.issues[1].0, content="bad-status")
  inspect(stats.issues[2].0, content="missing-quote")
  inspect(stats.issues[3].0, content="short-suffix")
}

///|
test "total traffic above 2 GiB does not overflow" {
  let log =
    #|10.0.0.1 - - [07/Dec/2026:10:00:00 +0800] "GET /a HTTP/1.1" 200 1500000000
    #|10.0.0.1 - - [07/Dec/2026:10:00:01 +0800] "GET /b HTTP/1.1" 200 1500000000
  let stats = analyze(log, 10)
  inspect(stats.total_bytes, content="3000000000")
  inspect(
    json_report(stats).contains("\"avg_bytes_per_request\":1500000000"),
    content="true",
  )
}

///|
test "hourly counts requests and errors per hour" {
  let log =
    #|10.0.0.1 - - [07/Dec/2026:09:15:00 +0800] "GET /a HTTP/1.1" 200 10
    #|10.0.0.1 - - [07/Dec/2026:10:15:00 +0800] "GET /a HTTP/1.1" 404 10
    #|10.0.0.1 - - [07/Dec/2026:10:45:00 +0800] "GET /b HTTP/1.1" 500 10
    #|10.0.0.1 - - "GET /c HTTP/1.1" 200 10
  let stats = analyze(log, 10)
  inspect(stats.total, content="4")
  inspect(stats.hourly.length(), content="2")
  inspect(stats.hourly[0].0, content="9")
  inspect(stats.hourly[0].1, content="1")
  inspect(stats.hourly[0].2, content="0")
  inspect(stats.hourly[1].0, content="10")
  inspect(stats.hourly[1].1, content="2")
  inspect(stats.hourly[1].2, content="2")
}

///|
test "conformance view matches the committed golden" {
  let stats = analyze(SAMPLE, 0)
  let expected =
    #|total 4
    #|malformed 1
    #|bytes 2500
    #|unique_visitors 2
    #|requested_files 3
    #|not_found 1
    #|static_requests 0
    #|status 200 3
    #|status 404 1
    #|requested /about 1
    #|requested /index.html 2
    #|requested /missing 1
    #|host 10.0.0.1 2
    #|host 192.168.1.10 2
    #|hour 10 4 1
  assert_eq(conformance_view(stats), expected)
}
