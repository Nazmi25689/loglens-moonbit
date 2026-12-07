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
  inspect(stats.unique_ips, content="2")
  inspect(stats.unique_paths, content="3")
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
  // /about, /index.html, /missing have counts 1, 2, 1: the two
  // single-hit paths must appear in alphabetical order.
  inspect(stats.top_paths[1].0, content="/about")
  inspect(stats.top_paths[2].0, content="/missing")
}
