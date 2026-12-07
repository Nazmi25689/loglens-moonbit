///|
test "compare ranks changes by 5xx rate and marks one-sided paths" {
  let before =
    #|127.0.0.1 - - [07/Dec/2026:10:00:00 +0800] "GET /api HTTP/1.1" 200 10
    #|127.0.0.1 - - [07/Dec/2026:10:00:01 +0800] "GET /stable HTTP/1.1" 503 10
    #|127.0.0.1 - - [07/Dec/2026:10:00:02 +0800] "GET /stable HTTP/1.1" 200 10
  let after =
    #|127.0.0.1 - - [07/Dec/2026:11:00:00 +0800] "GET /api HTTP/1.1" 599 10
    #|127.0.0.1 - - [07/Dec/2026:11:00:01 +0800] "GET /api HTTP/1.1" 404 10
    #|127.0.0.1 - - [07/Dec/2026:11:00:02 +0800] "GET /stable HTTP/1.1" 503 10
    #|127.0.0.1 - - [07/Dec/2026:11:00:03 +0800] "GET /stable HTTP/1.1" 200 10
    #|127.0.0.1 - - [07/Dec/2026:11:00:04 +0800] "GET /stable HTTP/1.1" 500 10
    #|127.0.0.1 - - [07/Dec/2026:11:00:05 +0800] "GET /stable HTTP/1.1" 200 10
    #|127.0.0.1 - - [07/Dec/2026:11:00:06 +0800] "GET /new HTTP/1.1" 500 10
    #|malformed
  let rows = compare_logs(before, after, 0)
  inspect(rows.length(), content="3")
  inspect(rows[0].path, content="/api")
  inspect(rows[0].after_requests, content="2")
  inspect(rows[0].after_errors, content="1")
  inspect(rows[0].change_bps.unwrap_or(-1), content="5000")
  inspect(rows[1].path, content="/stable")
  inspect(rows[1].change_bps.unwrap_or(-1), content="0")
  inspect(rows[2].path, content="/new")
  inspect(rows[2].change_bps is None, content="true")
  inspect(compare_logs(before, after, 1).length(), content="1")
}
