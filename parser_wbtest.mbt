///|
test "parse a standard line" {
  let entry = parse_line(
    (
      #|192.168.1.10 - - [07/Dec/2026:10:00:01 +0800] "GET /index.html HTTP/1.1" 200 2326
    ),
  )
  match entry {
    Some(e) => {
      inspect(e.ip, content="192.168.1.10")
      inspect(e.http_method, content="GET")
      inspect(e.path, content="/index.html")
      inspect(e.protocol, content="HTTP/1.1")
      inspect(e.status, content="200")
      inspect(e.bytes, content="2326")
      inspect(e.hour.unwrap_or(-1), content="10")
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
      inspect(e.path, content="/login")
    }
    None => panic()
  }
}

///|
test "dash byte count means zero" {
  match
    parse_line(
      "10.0.0.2 - - [07/Dec/2026:10:02:00 +0800] \"GET /missing HTTP/1.1\" 404 -",
    ) {
    Some(e) => inspect(e.bytes, content="0")
    None => panic()
  }
}

///|
test "CRLF line ending is stripped" {
  match
    parse_line(
      "10.0.0.2 - - [07/Dec/2026:10:02:00 +0800] \"GET /a HTTP/1.1\" 200 12\r",
    ) {
    Some(e) => {
      inspect(e.path, content="/a")
      inspect(e.bytes, content="12")
    }
    None => panic()
  }
}

///|
test "malformed lines are classified, blanks are not" {
  inspect(classify_line("") is Blank, content="true")
  inspect(classify_line("\r") is Blank, content="true")
  inspect(
    classify_line("not a log line") is Malformed(MissingQuote),
    content="true",
  )
  inspect(
    classify_line(
      "10.0.0.1 - - [07/Dec/2026:10:03:00 +0800] \"GET / HTTP/1.1\" abc 12",
    )
    is Malformed(BadStatus),
    content="true",
  )
  inspect(
    classify_line(
      "10.0.0.1 - - [07/Dec/2026:10:03:00 +0800] \"GET / HTTP/1.1\" 200 abc",
    )
    is Malformed(BadBytes),
    content="true",
  )
  inspect(
    classify_line(
      "10.0.0.1 - - [07/Dec/2026:10:03:00 +0800] \"GET / HTTP/1.1\" 200",
    )
    is Malformed(ShortSuffix),
    content="true",
  )
  inspect(
    classify_line("10.0.0.1 - - [07/Dec/2026:10:03:00 +0800] \"GET\" 200 12")
    is Malformed(ShortRequest),
    content="true",
  )
  inspect(
    classify_line("\"GET / HTTP/1.1\" 200 12") is Malformed(EmptyPrefix),
    content="true",
  )
  inspect(parse_line("") is None, content="true")
}

///|
test "byte counts above 2 GiB parse as Int64" {
  match
    parse_line(
      "10.0.0.1 - - [07/Dec/2026:10:00:00 +0800] \"GET /big HTTP/1.1\" 200 3000000000",
    ) {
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

///|
test "hour is extracted from the timestamp" {
  match
    parse_line(
      "10.0.0.1 - - [07/Dec/2026:23:59:58 +0800] \"GET / HTTP/1.1\" 200 12",
    ) {
    Some(e) => inspect(e.hour.unwrap_or(-1), content="23")
    None => panic()
  }
  // Missing or invalid timestamps keep the line, with no hour.
  match parse_line("10.0.0.1 - - \"GET / HTTP/1.1\" 200 12") {
    Some(e) => inspect(e.hour is None, content="true")
    None => panic()
  }
  match
    parse_line(
      "10.0.0.1 - - [07/Dec/2026:25:00:00 +0800] \"GET / HTTP/1.1\" 200 12",
    ) {
    Some(e) => inspect(e.hour is None, content="true")
    None => panic()
  }
}

///|
test "ipv6 host, combined fields and spaced path" {
  match
    parse_line(
      "2001:db8::1 - - [07/Dec/2026:09:00:00 +0800] \"GET /my file.html HTTP/1.1\" 200 42 \"-\" \"curl/8.0\"",
    ) {
    Some(e) => {
      inspect(e.ip, content="2001:db8::1")
      inspect(e.path, content="/my file.html")
      inspect(e.protocol, content="HTTP/1.1")
      inspect(e.hour.unwrap_or(-1), content="9")
    }
    None => panic()
  }
  // Out-of-range status codes are malformed.
  inspect(
    parse_line(
      "10.0.0.1 - - [07/Dec/2026:10:00:00 +0800] \"GET / HTTP/1.1\" 999 12",
    )
    is None,
    content="true",
  )
}

///|
test "issue labels are stable" {
  inspect(issue_label(MissingQuote), content="missing-quote")
  inspect(issue_label(EmptyPrefix), content="empty-prefix")
  inspect(issue_label(ShortRequest), content="short-request")
  inspect(issue_label(ShortSuffix), content="short-suffix")
  inspect(issue_label(BadStatus), content="bad-status")
  inspect(issue_label(BadBytes), content="bad-bytes")
}

///|
test "whitespace-only lines are blank, not data" {
  inspect(classify_line("") is Blank, content="true")
  inspect(classify_line("  ") is Blank, content="true")
  inspect(classify_line("\t") is Blank, content="true")
  inspect(classify_line("\r") is Blank, content="true")
  inspect(classify_line(" \r") is Blank, content="true")
  // Only whitespace is blank; anything else still has to parse.
  inspect(classify_line("  x  ") is Malformed(MissingQuote), content="true")
}
