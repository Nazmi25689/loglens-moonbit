///|
const BEFORE : String =
  #|127.0.0.1 - - [07/Dec/2026:10:00:00 +0800] "GET /api HTTP/1.1" 200 10
  #|127.0.0.1 - - [07/Dec/2026:10:00:01 +0800] "GET /stable HTTP/1.1" 503 10
  #|127.0.0.1 - - [07/Dec/2026:10:00:02 +0800] "GET /stable HTTP/1.1" 200 10

///|
const AFTER : String =
  #|127.0.0.1 - - [07/Dec/2026:11:00:00 +0800] "GET /api HTTP/1.1" 599 10
  #|127.0.0.1 - - [07/Dec/2026:11:00:01 +0800] "GET /api HTTP/1.1" 404 10
  #|127.0.0.1 - - [07/Dec/2026:11:00:02 +0800] "GET /stable HTTP/1.1" 503 10
  #|127.0.0.1 - - [07/Dec/2026:11:00:03 +0800] "GET /stable HTTP/1.1" 200 10
  #|127.0.0.1 - - [07/Dec/2026:11:00:04 +0800] "GET /stable HTTP/1.1" 500 10
  #|127.0.0.1 - - [07/Dec/2026:11:00:05 +0800] "GET /stable HTTP/1.1" 200 10
  #|127.0.0.1 - - [07/Dec/2026:11:00:06 +0800] "GET /new HTTP/1.1" 500 10
  #|malformed

///|
test "compare ranks by 5xx rate change and marks one-sided paths" {
  let comparison = compare_logs(BEFORE, AFTER, 0)
  let rows = comparison.rows
  inspect(rows.length(), content="3")
  // /api: 0/1 -> 1/2, +5000 bps.
  inspect(rows[0].path, content="/api")
  inspect(rows[0].before_requests, content="1")
  inspect(rows[0].after_requests, content="2")
  inspect(rows[0].after_errors, content="1")
  inspect(rows[0].change_bps.unwrap_or(-1), content="5000")
  // /stable: 1/2 -> 2/4, rate unchanged.
  inspect(rows[1].path, content="/stable")
  inspect(rows[1].change_bps.unwrap_or(-1), content="0")
  // /new exists only after the deploy: no rate change to report.
  inspect(rows[2].path, content="/new")
  inspect(rows[2].change_bps is None, content="true")
  inspect(comparison.before_malformed, content="0")
  inspect(comparison.after_malformed, content="1")
  // --top N caps the rows.
  inspect(compare_logs(BEFORE, AFTER, 1).rows.length(), content="1")
}

///|
/// The exact documents in `examples/before.log` and `examples/after.log`.
const EXAMPLE_BEFORE : String =
  #|192.0.2.10 - - [07/Dec/2026:10:00:01 +0800] "GET /api/orders HTTP/1.1" 200 512
  #|192.0.2.10 - - [07/Dec/2026:10:00:02 +0800] "GET /api/orders HTTP/1.1" 200 512
  #|192.0.2.10 - - [07/Dec/2026:10:00:03 +0800] "GET /health HTTP/1.1" 503 64
  #|192.0.2.10 - - [07/Dec/2026:10:00:04 +0800] "GET /health HTTP/1.1" 200 64

///|
const EXAMPLE_AFTER : String =
  #|192.0.2.10 - - [07/Dec/2026:11:00:01 +0800] "GET /api/orders HTTP/1.1" 502 64
  #|192.0.2.10 - - [07/Dec/2026:11:00:02 +0800] "GET /api/orders HTTP/1.1" 200 512
  #|192.0.2.10 - - [07/Dec/2026:11:00:03 +0800] "GET /health HTTP/1.1" 503 64
  #|192.0.2.10 - - [07/Dec/2026:11:00:04 +0800] "GET /health HTTP/1.1" 200 64
  #|192.0.2.10 - - [07/Dec/2026:11:00:05 +0800] "GET /health HTTP/1.1" 503 64
  #|192.0.2.10 - - [07/Dec/2026:11:00:06 +0800] "GET /health HTTP/1.1" 200 64

///|
test "the comparison example produces the document the CLI job asserts" {
  let doc = json_comparison(compare_logs(EXAMPLE_BEFORE, EXAMPLE_AFTER, 10))
  let expected =
    #|[{"path":"/api/orders","before_requests":2,"before_errors":0,"after_requests":2,"after_errors":1,"change_bps":5000},{"path":"/health","before_requests":2,"before_errors":1,"after_requests":4,"after_errors":2,"change_bps":0},{"summary":true,"before_malformed":0,"after_malformed":0}]
  assert_eq(doc, expected)
}

///|
test "compare groups query variants and reports malformed lines" {
  let before =
    #|127.0.0.1 - - [07/Dec/2026:10:00:00 +0800] "GET /api?id=1 HTTP/1.1" 200 10
    #|broken before
  let after =
    #|127.0.0.1 - - [07/Dec/2026:11:00:00 +0800] "GET /api?id=2 HTTP/1.1" 500 10
    #|127.0.0.1 - - [07/Dec/2026:11:00:01 +0800] "GET /api?id=3 HTTP/1.1" 200 10
    #|broken after 1
    #|broken after 2
  let comparison = compare_logs(before, after, 0)
  inspect(comparison.rows.length(), content="1")
  inspect(comparison.rows[0].path, content="/api")
  inspect(comparison.rows[0].after_requests, content="2")
  inspect(comparison.before_malformed, content="1")
  inspect(comparison.after_malformed, content="2")
  inspect(
    text_comparison(comparison).contains("malformed lines: before=1 after=2"),
    content="true",
  )
  inspect(
    json_comparison(comparison).contains("\"summary\":true"),
    content="true",
  )
  inspect(
    json_comparison(comparison).contains("\"change_bps\":5000"),
    content="true",
  )
}
