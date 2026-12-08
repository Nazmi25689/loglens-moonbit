///|
test "parse a standard line" {
  let entry = parse_line(
    "192.168.1.10 - - [07/Dec/2026:10:00:01 +0800] \"GET /index.html HTTP/1.1\" 200 2326",
  )
  match entry {
    Some(e) => {
      inspect(e.ip, content="192.168.1.10")
      inspect(e.http_method, content="GET")
      inspect(e.path, content="/index.html")
      inspect(e.protocol, content="HTTP/1.1")
      inspect(e.status, content="200")
      inspect(e.bytes, content="2326")
    }
    None => panic()
  }
}

///|
test "tolerate combined format trailing fields" {
  let entry = parse_line(
    "10.0.0.1 - frank [07/Dec/2026:10:01:00 +0800] \"POST /login HTTP/2\" 302 512 \"https://example.com/\" \"Mozilla/5.0\"",
  )
  match entry {
    Some(e) => {
      inspect(e.status, content="302")
      inspect(e.bytes, content="512")
    }
    None => panic()
  }
}

///|
test "dash byte count means zero" {
  let entry = parse_line(
    "10.0.0.2 - - [07/Dec/2026:10:02:00 +0800] \"GET /missing HTTP/1.1\" 404 -",
  )
  match entry {
    Some(e) => inspect(e.bytes, content="0")
    None => panic()
  }
}

///|
test "reject malformed lines" {
  inspect(parse_line("not a log line") is None, content="true")
  inspect(parse_line("") is None, content="true")
  inspect(
    parse_line(
      "10.0.0.3 - - [07/Dec/2026:10:03:00 +0800] \"GET / HTTP/1.1\" abc 12",
    )
    is None,
    content="true",
  )
}

///|
test "byte counts above 2 GiB parse as Int64" {
  let entry = parse_line(
    "10.0.0.1 - - [07/Dec/2026:10:00:00 +0800] \"GET /big HTTP/1.1\" 200 3000000000",
  )
  match entry {
    Some(e) => inspect(e.bytes, content="3000000000")
    None => panic()
  }
  inspect(
    parse_non_negative_int64("9223372036854775807") is Some(_),
    content="true",
  )
  inspect(
    parse_non_negative_int64("9223372036854775808") is None,
    content="true",
  )
  inspect(parse_non_negative_int("2147483648") is None, content="true")
  inspect(
    parse_line(
      "10.0.0.1 - - [07/Dec/2026:10:00:00 +0800] \"GET /big HTTP/1.1\" 200 99999999999999999999",
    )
    is None,
    content="true",
  )
}
