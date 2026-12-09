///|
fn assert_stats_eq(actual : Stats, expected : Stats) -> Unit raise {
  assert_eq(actual.total, expected.total)
  assert_eq(actual.malformed, expected.malformed)
  assert_eq(actual.total_bytes, expected.total_bytes)
  assert_eq(actual.error_count, expected.error_count)
  assert_eq(actual.not_found, expected.not_found)
  assert_eq(actual.static_requests, expected.static_requests)
  assert_eq(actual.unique_ips, expected.unique_ips)
  assert_eq(actual.unique_paths, expected.unique_paths)
  assert_eq(actual.status_counts, expected.status_counts)
  assert_eq(actual.top_paths, expected.top_paths)
  assert_eq(actual.top_ips, expected.top_ips)
  assert_eq(actual.hourly, expected.hourly)
  assert_eq(actual.issues, expected.issues)
}

///|
fn feed_in_chunks(
  agg : Aggregator,
  content : String,
  chunk_size : Int32,
) -> Unit {
  let len = content.length()
  let mut pos : Int32 = 0
  while pos < len {
    let next = pos + chunk_size
    let end = if next < len { next } else { len }
    agg.feed_chunk(content[pos:end].to_owned())
    pos = end
  }
}

///|
test "7-byte chunked CLF feeding matches whole-content feeding field for field" {
  let log = "192.168.1.10 - - [07/Dec/2026:09:15:00 +0800] \"GET /app.css?v=3 HTTP/1.1\" 200 1200\r\n" +
    "\r\n" +
    "10.0.0.2 - - [07/Dec/2026:10:00:01 +0800] \"GET /missing HTTP/1.1\" 404 -\r\n" +
    "10.0.0.2 - - [07/Dec/2026:10:05:00 +0800] \"POST /api/pay HTTP/1.1\" 500 250\n" +
    "garbage without quotes\n" +
    "10.0.0.3 - - [07/Dec/2026:10:06:00 +0800] \"GET / HTTP/1.1\" 999 10\n" +
    "10.0.0.3 - - [07/Dec/2026:11:00:00 +0800] \"GET /ok HTTP/1.1\" 200 abc\n"
  let whole = Aggregator::new(Clf, 0)
  whole.feed_chunk(log)
  let expected = whole.finish()
  let chunked = Aggregator::new(Clf, 0)
  feed_in_chunks(chunked, log, 7)
  let actual = chunked.finish()
  assert_stats_eq(actual, expected)
  assert_eq(actual.total, 3)
  assert_eq(actual.malformed, 3)
  assert_eq(actual.total_bytes, 1450L)
  assert_eq(actual.error_count, 2)
  assert_eq(actual.not_found, 1)
  assert_eq(actual.static_requests, 1)
  assert_eq(actual.hourly, [(9, 1, 0), (10, 2, 2)])
  assert_eq(actual.issues, [
    ("bad-bytes", 1),
    ("bad-status", 1),
    ("missing-quote", 1),
  ])
}

///|
test "7-byte chunked JSON-lines feeding matches whole-content feeding field for field" {
  let log =
    #|{"host":"10.0.0.1","status":200,"bytes":100,"request_uri":"/index.html","time_iso8601":"2026-12-07T08:00:01+08:00"}
    #|
    #|{"remote_addr":"192.0.2.9","status":404,"request_uri":"/missing","time":"2026-12-07T09:00:03+08:00"}
    #|{"client_ip":"192.0.2.9","status":502,"body_bytes_sent":"-","uri":"/logo.png?v=1","timestamp":"2026-12-07T09:30:00+08:00"}
    #|not json at all
    #|{"host":"10.0.0.1"}
    #|{"host":"10.0.0.1","status":700}
    #|{"host":"10.0.0.1","status":200,"bytes":"oops"}
  let whole = Aggregator::new(Json, 0)
  whole.feed_chunk(log)
  let expected = whole.finish()
  let chunked = Aggregator::new(Json, 0)
  feed_in_chunks(chunked, log, 7)
  let actual = chunked.finish()
  assert_stats_eq(actual, expected)
  assert_eq(actual.total, 3)
  assert_eq(actual.malformed, 4)
  assert_eq(actual.static_requests, 1)
  assert_eq(actual.hourly, [(8, 1, 0), (9, 2, 2)])
  assert_eq(actual.issues, [
    ("json-bad-bytes", 1),
    ("json-bad-status", 1),
    ("json-missing-field", 1),
    ("json-syntax", 1),
  ])
}

///|
test "1-byte chunked feeding handles CRLF split and missing trailing newline" {
  let log = "10.0.0.1 - - [07/Dec/2026:10:00:00 +0800] \"GET /a HTTP/1.1\" 200 10\r\n" +
    "10.0.0.2 - - [07/Dec/2026:11:00:00 +0800] \"GET /b HTTP/1.1\" 404 20"
  let expected = analyze_with(log, Clf, 0)
  let agg = Aggregator::new(Clf, 0)
  feed_in_chunks(agg, log, 1)
  let actual = agg.finish()
  assert_stats_eq(actual, expected)
  assert_eq(actual.total, 2)
  assert_eq(actual.not_found, 1)
  assert_eq(actual.total_bytes, 30L)
}

///|
test "auto-detect streaming handles leading blank lines and split first line" {
  let json_log = "\n  \r\n" +
    "{\"host\":\"10.0.0.1\",\"status\":200,\"bytes\":42,\"path\":\"/ok\",\"time\":\"2026-12-07T10:00:00Z\"}\n" +
    "{\"host\":\"10.0.0.2\",\"status\":500,\"bytes\":8,\"path\":\"/err\",\"time\":\"2026-12-07T10:05:00Z\"}"
  let json_agg = Aggregator::new_auto(0)
  feed_in_chunks(json_agg, json_log, 7)
  let json_actual = json_agg.finish()
  assert_eq(format_label(json_agg.detected_format()), "json")
  assert_stats_eq(json_actual, analyze_with(json_log, Json, 0))
  let clf_log = "\n\n10.0.0.1 - - [07/Dec/2026:10:00:00 +0800] \"GET / HTTP/1.1\" 200 5\n"
  let clf_agg = Aggregator::new_auto(0)
  feed_in_chunks(clf_agg, clf_log, 7)
  let clf_actual = clf_agg.finish()
  assert_eq(format_label(clf_agg.detected_format()), "clf")
  assert_stats_eq(clf_actual, analyze_with(clf_log, Clf, 0))
}

///|
test "feed_line, empty input, and repeated finish behave deterministically" {
  let empty = Aggregator::new(Clf, 10).finish()
  assert_eq(empty.total, 0)
  assert_eq(empty.malformed, 0)
  assert_eq(empty.total_bytes, 0L)
  assert_eq(empty.hourly, [])
  assert_eq(empty.issues, [])
  let agg = Aggregator::new(Clf, 10)
  agg.feed_line(
    "10.0.0.1 - - [07/Dec/2026:10:00:00 +0800] \"GET /a HTTP/1.1\" 200 100",
  )
  // Partial chunk followed by feed_line flushes the buffered partial line cleanly.
  agg.feed_chunk("10.0.0.1 - - [07/Dec/2026:10:01:00 +0800] ")
  agg.feed_chunk("\"GET /b HTTP/1.1\" 404 50")
  agg.feed_line(
    "10.0.0.2 - - [07/Dec/2026:11:00:00 +0800] \"GET /c HTTP/1.1\" 200 25",
  )
  let first = agg.finish()
  let second = agg.finish()
  assert_stats_eq(first, second)
  assert_eq(first.total, 3)
  assert_eq(first.total_bytes, 175L)
  assert_eq(first.not_found, 1)
}

///|
test "streaming matches batch output byte for byte on example CLF and JSON logs" {
  let clf_sample =
    #|192.168.1.10 - - [07/Dec/2026:10:00:01 +0800] "GET /index.html HTTP/1.1" 200 2326
    #|192.168.1.10 - - [07/Dec/2026:10:00:05 +0800] "GET /style.css HTTP/1.1" 200 1843
    #|10.0.0.1 - frank [07/Dec/2026:10:01:12 +0800] "POST /login HTTP/1.1" 302 512
    #|172.16.0.5 - - [07/Dec/2026:10:02:30 +0800] "GET /index.html HTTP/1.1" 200 2326
    #|192.168.1.10 - - [07/Dec/2026:10:03:44 +0800] "GET /api/users HTTP/1.1" 200 4096
    #|10.0.0.1 - frank [07/Dec/2026:10:04:02 +0800] "GET /dashboard HTTP/1.1" 200 8192
    #|203.0.113.7 - - [07/Dec/2026:10:05:19 +0800] "GET /missing HTTP/1.1" 404 -
    #|203.0.113.7 - - [07/Dec/2026:10:05:20 +0800] "GET /admin HTTP/1.1" 403 256
    #|172.16.0.5 - - [07/Dec/2026:10:06:41 +0800] "GET /index.html HTTP/1.1" 304 0
    #|192.168.1.10 - - [07/Dec/2026:10:07:03 +0800] "GET /api/users HTTP/1.1" 500 128
    #|10.0.0.9 - - [07/Dec/2026:10:08:15 +0800] "GET /about HTTP/1.1" 200 1536 "https://example.com/" "Mozilla/5.0"
    #|this line is malformed on purpose
  let clf_batch = analyze_with(clf_sample, Clf, 0)
  let clf_stream_agg = Aggregator::new_auto(0)
  feed_in_chunks(clf_stream_agg, clf_sample, 7)
  let clf_stream = clf_stream_agg.finish()
  assert_eq(conformance_view(clf_stream), conformance_view(clf_batch))
  assert_eq(text_report(clf_stream), text_report(clf_batch))
  assert_eq(json_report(clf_stream), json_report(clf_batch))
  let json_sample =
    #|{"host":"10.0.0.1","status":200,"bytes":100,"request_uri":"/index.html","time_iso8601":"2026-12-07T10:00:01+08:00"}
    #|{"host":"10.0.0.1","status":500,"bytes":250,"request_uri":"/api/orders","time_iso8601":"2026-12-07T10:00:02+08:00"}
    #|{"host":"192.0.2.9","status":404,"request_uri":"/missing","time_iso8601":"2026-12-07T10:00:03+08:00"}
    #|{"host":"192.0.2.9","status":200,"body_bytes_sent":"-","request_uri":"/style.css?v=2","time_iso8601":"2026-12-07T11:00:00+08:00"}
    #|this line is not a json object
  let json_batch = analyze_with(json_sample, Json, 10)
  let json_stream_agg = Aggregator::new_auto(10)
  feed_in_chunks(json_stream_agg, json_sample, 7)
  let json_stream = json_stream_agg.finish()
  assert_eq(conformance_view(json_stream), conformance_view(json_batch))
  assert_eq(text_report(json_stream), text_report(json_batch))
  assert_eq(json_report(json_stream), json_report(json_batch))
}

///|
test "top_n truncation and tie-breaking match between streaming and batch" {
  let log =
    #|10.0.0.1 - - [07/Dec/2026:10:00:00 +0800] "GET /b HTTP/1.1" 200 10
    #|10.0.0.2 - - [07/Dec/2026:10:00:01 +0800] "GET /a HTTP/1.1" 200 10
    #|10.0.0.1 - - [07/Dec/2026:10:00:02 +0800] "GET /c HTTP/1.1" 200 10
    #|10.0.0.3 - - [07/Dec/2026:10:00:03 +0800] "GET /c HTTP/1.1" 200 10
  let batch_top2 = analyze_with(log, Clf, 2)
  let stream_top2_agg = Aggregator::new(Clf, 2)
  feed_in_chunks(stream_top2_agg, log, 7)
  let stream_top2 = stream_top2_agg.finish()
  assert_stats_eq(stream_top2, batch_top2)
  assert_eq(stream_top2.top_paths, [("/c", 2), ("/a", 1)])
  assert_eq(stream_top2.top_ips, [("10.0.0.1", 2), ("10.0.0.2", 1)])
  let batch_all = analyze_with(log, Clf, 0)
  let stream_all_agg = Aggregator::new(Clf, 0)
  feed_in_chunks(stream_all_agg, log, 7)
  assert_stats_eq(stream_all_agg.finish(), batch_all)
}
